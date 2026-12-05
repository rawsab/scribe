import AVFoundation
import Speech

enum DictationSpeechError: LocalizedError {
    case unavailable, assetsRequired, conversion, noSpeech, endedEarly, timedOut

    var errorDescription: String? {
        switch self {
        case .unavailable: "On-device English speech recognition is unavailable."
        case .assetsRequired: "Download the English speech model to start dictating."
        case .conversion: "The microphone audio could not be prepared for transcription."
        case .noSpeech: "No speech was detected. Start a new dictation to try again."
        case .endedEarly: "Speech recognition ended before the recording was stopped."
        case .timedOut: "Speech recognition took too long. Try a shorter dictation."
        }
    }
}

enum SpeechRecognition {
    typealias Audio = AsyncThrowingStream<AudioChunk, Error>
    typealias Preview = @MainActor @Sendable (String) -> Void
    fileprivate static let locale = Locale(identifier: "en-US")

    static func prepare(usesCustomVocabulary: Bool) async throws {
        if #available(macOS 26, *) {
            let module = try await AnalyzerRecognition.module(usesCustomVocabulary: usesCustomVocabulary)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            guard await AssetInventory.status(forModules: [module]) == .installed else {
                throw DictationSpeechError.assetsRequired
            }
        } else {
            _ = try legacyRecognizer()
        }
    }

    static func transcribe(_ audio: Audio, hints: [String], preview: @escaping Preview) async throws -> String {
        if #available(macOS 26, *) {
            return try await AnalyzerRecognition.transcribe(audio, hints: hints, preview: preview)
        }
        return try await transcribeLegacy(audio, hints: hints, preview: preview)
    }

    private static func legacyRecognizer() throws -> SFSpeechRecognizer {
        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            throw DictationSpeechError.unavailable
        }
        return recognizer
    }

    private enum LegacyUpdate: Sendable {
        case partial(String)
        case completed(LegacyTranscript.Phrase)
    }

    private static func transcribeLegacy(_ audio: Audio, hints: [String], preview: @escaping Preview) async throws -> String {
        let recognizer = try legacyRecognizer()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = hints
        let (results, continuation) = AsyncThrowingStream<LegacyUpdate, Error>.makeStream()
        let recognition = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                // The on-device recognizer can close a phrase at a pause and start a
                // fresh transcription while the recognition task itself keeps running.
                let metadata = result.speechRecognitionMetadata.flatMap { $0.speechDuration > 0 ? $0 : nil }
                if result.isFinal || metadata != nil {
                    let transcription = result.bestTranscription
                    let first = transcription.segments.first
                    let last = transcription.segments.last
                    let start = metadata?.speechStartTimestamp ?? first?.timestamp ?? 0
                    let duration = metadata?.speechDuration ?? 0
                    let end = max(start + duration, (last?.timestamp ?? 0) + (last?.duration ?? 0))
                    let range = start.isFinite && end.isFinite && start >= 0 && end > start ? start..<end : nil
                    continuation.yield(.completed(.init(text: transcription.formattedString, audioRange: range)))
                } else {
                    continuation.yield(.partial(result.bestTranscription.formattedString))
                }
                if result.isFinal {
                    continuation.finish()
                    return
                }
            }
            if let error {
                continuation.finish(throwing: error)
            }
        }
        defer {
            recognition.cancel()
            continuation.finish()
        }

        return try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask {
                for try await chunk in audio {
                    try Task.checkCancellation()
                    request.append(chunk.pcm)
                }
                try Task.checkCancellation()
                request.endAudio()
                return nil
            }
            group.addTask {
                var transcript = LegacyTranscript()
                for try await update in results {
                    try Task.checkCancellation()
                    switch update {
                    case let .completed(phrase):
                        transcript.append(phrase)
                        await preview(transcript.text)
                    case let .partial(text):
                        await preview(transcript.preview(with: text))
                    }
                }
                try Task.checkCancellation()
                return transcript.text
            }
            defer { group.cancelAll() }
            while let result = try await group.next() {
                if let result { return result }
            }
            throw DictationSpeechError.noSpeech
        }
    }
}

@available(macOS 26, *)
private enum AnalyzerRecognition {
    static func module(usesCustomVocabulary: Bool) async throws -> any SpeechModule {
        let locale = SpeechRecognition.locale
        if usesCustomVocabulary, let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            return DictationTranscriber(locale: supported, preset: .progressiveLongDictation)
        }
        if SpeechTranscriber.isAvailable,
           let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            return SpeechTranscriber(locale: supported, preset: .progressiveTranscription)
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            return DictationTranscriber(locale: supported, preset: .progressiveLongDictation)
        }
        throw DictationSpeechError.unavailable
    }

    static func transcribe(
        _ audio: SpeechRecognition.Audio, hints: [String], preview: @escaping SpeechRecognition.Preview
    )
        async throws -> String {
        let module = try await module(usesCustomVocabulary: !hints.isEmpty)
        return try await analyze(audio, with: module, hints: hints, preview: preview)
    }

    private static func analyze<Module: SpeechModule>(
        _ audio: SpeechRecognition.Audio, with module: Module, hints: [String],
        preview: @escaping SpeechRecognition.Preview
    )
        async throws -> String {
        guard await AssetInventory.status(forModules: [module]) == .installed else {
            throw DictationSpeechError.assetsRequired
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw DictationSpeechError.unavailable
        }

        let conversion = AnalyzerAudioConversion(format: format)
        let inputs = audio.compactMap { try conversion.input(from: $0.pcm) }
        let analyzer = SpeechAnalyzer(modules: [module])
        if module is DictationTranscriber, !hints.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings = [.general: hints]
            try await analyzer.setContext(context)
        }
        try await analyzer.prepareToAnalyze(in: format)

        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: String?.self) { group in
                group.addTask {
                    let end = try await analyzer.analyzeSequence(inputs)
                    if let end {
                        try await analyzer.finalizeAndFinish(through: end)
                    } else {
                        await analyzer.cancelAndFinishNow()
                    }
                    return nil
                }
                group.addTask {
                    var completed: [(CMTimeRange, String)] = []
                    var partial: [(CMTimeRange, String)] = []
                    for try await result in module.results {
                        guard let text = (result as? SpeechTranscriber.Result)?.text ??
                            (result as? DictationTranscriber.Result)?.text else { continue }
                        let segment = (result.range, String(text.characters))
                        partial.removeAll { $0.0 == result.range ||
                            ($0.0.start < result.range.end && result.range.start < $0.0.end) }
                        if result.isFinal { completed.append(segment) }
                        else { partial.append(segment) }
                        await preview(join(completed + partial))
                    }
                    return join(completed)
                }
                do {
                    var transcript = ""
                    while let result = try await group.next() {
                        if let result { transcript = result }
                    }
                    return transcript
                } catch {
                    group.cancelAll()
                    await analyzer.cancelAndFinishNow()
                    throw error
                }
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private static func join(_ segments: [(CMTimeRange, String)]) -> String {
        segments.sorted { $0.0.start < $1.0.start }.map(\.1).joined()
    }
}

@available(macOS 26, *)
// SpeechAnalyzer consumes its input sequence serially. The converter has no other callers.
private final class AnalyzerAudioConversion: @unchecked Sendable {
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?

    init(format: AVAudioFormat) {
        self.format = format
    }

    func input(from source: AVAudioPCMBuffer) throws -> AnalyzerInput? {
        if source.format == format { return AnalyzerInput(buffer: source) }
        if converter?.inputFormat != source.format {
            converter = AVAudioConverter(from: source.format, to: format)
        }
        let frames = ceil(Double(source.frameLength) * format.sampleRate / source.format.sampleRate)
        guard let converter,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames) + 32) else {
            throw DictationSpeechError.conversion
        }

        var supplied = false
        var error: NSError?
        let status = converter.convert(to: buffer, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return source
        }
        guard status != .error else { throw DictationSpeechError.conversion }
        return buffer.frameLength == 0 ? nil : AnalyzerInput(buffer: buffer)
    }
}
