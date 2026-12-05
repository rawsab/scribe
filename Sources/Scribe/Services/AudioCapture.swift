import AVFoundation
import Synchronization

// The capture queue owns each buffer until it yields it. A single consumer
// then owns it and the producer never mutates it again.
struct AudioChunk: @unchecked Sendable {
    let pcm: AVAudioPCMBuffer
}

enum AudioInputError: LocalizedError {
    case unavailable, interrupted, backlog

    var errorDescription: String? {
        switch self {
        case .unavailable: "The selected microphone is unavailable."
        case .interrupted: "Microphone capture was interrupted."
        case .backlog: "Speech recognition couldn’t keep up with the microphone."
        }
    }
}

final class AudioCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let stream: AsyncThrowingStream<AudioChunk, Error>
    let level = AudioLevel()
    private let continuation: AsyncThrowingStream<AudioChunk, Error>.Continuation
    private let session = AVCaptureSession()
    private static let deviceQueue = DispatchQueue(label: "scribe.microphone.device", qos: .userInitiated)
    private let outputQueue = DispatchQueue(label: "scribe.microphone.samples", qos: .userInitiated)
    private let stopping = Atomic<Bool>(false)
    private var processor = AudioLevelProcessor()
    private var observers: [NSObjectProtocol] = []

    override init() {
        (stream, continuation) = AsyncThrowingStream.makeStream(bufferingPolicy: .bufferingOldest(512))
        super.init()
    }

    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
                                         mediaType: .audio, position: .unspecified).devices
    }

    func start(deviceID: String) {
        Self.deviceQueue.async { [self] in
            guard !stopping.load(ordering: .acquiring) else { return }
            do {
                let device = deviceID.isEmpty ? AVCaptureDevice.default(for: .audio) :
                    Self.devices().first { $0.uniqueID == deviceID }
                guard let device else { throw AudioInputError.unavailable }
                let input = try AVCaptureDeviceInput(device: device)
                let output = AVCaptureAudioDataOutput()
                output.audioSettings = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMBitDepthKey: 32,
                    AVLinearPCMIsFloatKey: true,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ]
                guard session.canAddInput(input), session.canAddOutput(output) else {
                    throw AudioInputError.unavailable
                }
                session.addInput(input)
                session.addOutput(output)
                output.setSampleBufferDelegate(self, queue: outputQueue)
                let center = NotificationCenter.default
                for (name, object) in [(AVCaptureSession.runtimeErrorNotification, session as AnyObject),
                                       (AVCaptureSession.wasInterruptedNotification, session as AnyObject),
                                       (AVCaptureDevice.wasDisconnectedNotification, device as AnyObject)] {
                    observers.append(center.addObserver(forName: name, object: object, queue: nil) {
                        [weak self] _ in self?.stop(error: AudioInputError.interrupted)
                    })
                }
                guard !stopping.load(ordering: .acquiring) else { return }
                session.startRunning()
                if !session.isRunning { stop(error: AudioInputError.unavailable) }
            } catch {
                stop(error: AudioInputError.unavailable)
            }
        }
    }

    func stop(error: Error? = nil) {
        guard !stopping.exchange(true, ordering: .acquiringAndReleasing) else { return }
        // Reject new samples immediately. Drain an in-flight callback before
        // closing the stream so its final sample can reach the recognizer.
        outputQueue.async { [continuation] in continuation.finish(throwing: error) }
        Self.deviceQueue.async { [self] in
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers.removeAll()
            if session.isRunning { session.stopRunning() }
            for output in session.outputs {
                (output as? AVCaptureAudioDataOutput)?.setSampleBufferDelegate(nil, queue: nil)
                session.removeOutput(output)
            }
            for input in session.inputs { session.removeInput(input) }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !stopping.load(ordering: .acquiring) else { return }
        let frames = CMSampleBufferGetNumSamples(sample)
        guard frames > 0, let description = CMSampleBufferGetFormatDescription(sample) else { return }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return }
        pcm.frameLength = AVAudioFrameCount(frames)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                           into: pcm.mutableAudioBufferList) == noErr
        else { return }
        if let samples = pcm.floatChannelData {
            let channels = Int(format.channelCount)
            var squares: Float = 0
            for channel in 0..<channels {
                let base = format.isInterleaved ? samples[0].advanced(by: channel) : samples[channel]
                let stride = format.isInterleaved ? channels : 1
                for frame in 0..<frames {
                    let value = base[frame * stride]
                    squares += value * value
                }
            }
            let rms = sqrt(squares / Float(channels * frames))
            let envelope = processor.update(rms: rms, duration: Float(frames) / Float(format.sampleRate))
            level.publish(envelope, heardSpeech: processor.heardSpeech)
        }
        if case .dropped = continuation.yield(AudioChunk(pcm: pcm)) {
            stop(error: AudioInputError.backlog)
        }
    }
}
