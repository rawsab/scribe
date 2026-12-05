import AppKit

@MainActor
final class DictationController {
    private let vocabularyStore: CustomVocabularyStore
    private let model = OverlayModel()
    private lazy var overlay = OverlayWindow(model: model)
    private(set) var session = DictationSession() {
        didSet {
            if oldValue.state != session.state { sessionStateChanged(session.state) }
        }
    }
    var sessionStateChanged: (DictationState) -> Void = { _ in }
    private var capture: AudioCapture?
    private var activation: Task<Void, Never>?
    private var recognition: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var speechSetup: Task<Void, Never>?
    private var destination: Result<InputDestination, DictationInsertionError>?
    private var insertion: Task<Void, Never>?
    private var preparedWithVocabulary: Bool?

    var canStart: Bool { session.state == .idle && activation == nil && speechSetup == nil }
    var isPreparingSpeech: Bool { speechSetup != nil }
    var canSetUpSpeech: Bool { canStart || (session.state == .error && model.canPrepareSpeech) }
    var speechIsReady: Bool { preparedWithVocabulary == usesVocabularyModel }

    private var usesVocabularyModel: Bool {
        if #available(macOS 26, *) { return !vocabularyStore.vocabulary.terms.isEmpty }
        return false
    }

    init(vocabulary: CustomVocabularyStore) {
        vocabularyStore = vocabulary
        model.cancel = { [weak self] in self?.cancel() }
        model.review = { [weak self] in self?.finish(review: true) }
        model.insertTranscript = { [weak self] in self?.requestInsertion() }
        model.copyTranscript = { [weak self] in self?.copyForRecovery() }
        model.retry = { [weak self] in self?.retry() }
        model.prepareSpeech = { [weak self] in self?.prepareSpeech() }
    }

    func start() {
        guard canStart, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        activation = Task { [weak self] in
            let microphone = await Permissions.requestMicrophone()
            let speech = microphone ? await Permissions.requestLegacySpeech() : false
            guard let self, !Task.isCancelled else { return }
            self.activation = nil
            guard self.session.advance(.activate), let id = self.session.id else { return }

            if !microphone || !speech {
                let message = microphone ? "Allow Speech Recognition in System Settings to transcribe." :
                    "Allow microphone access in System Settings to start dictating."
                self.fail(message, id: id, on: screen)
                return
            }

            let vocabulary = self.vocabularyStore.vocabulary
            let usesVocabularyModel = self.usesVocabularyModel
            let clean: @Sendable (String) -> String = { text in
                vocabulary.applyingPreferredSpellings(to: Transcript.removingStutterFragments(from: text))
            }
            let capture = AudioCapture()
            self.capture = capture
            self.model.audioLevel = capture.level
            self.model.state = self.session.state
            self.overlay.begin(on: screen)
            capture.start(deviceID: "")
            self.recognition = Task { [weak self] in
                do {
                    let text = try await SpeechRecognition.transcribe(capture.stream, hints: vocabulary.terms) {
                        [weak self] text in
                        guard let self, self.session.id == id, self.session.state == .recording else { return }
                        let cleaned = clean(text)
                        if self.model.liveTranscript != cleaned { self.model.liveTranscript = cleaned }
                    }
                    self?.didTranscribe(clean(text), id: id, heardSpeech: capture.level.heardSpeech,
                                        usesVocabularyModel: usesVocabularyModel)
                } catch is CancellationError {
                    // The controller invalidates the session before cancelling its tasks.
                    self?.fail("Speech recognition was interrupted.", id: id)
                } catch let error as DictationSpeechError {
                    self?.fail(error.localizedDescription, id: id, canPrepare: error == .assetsRequired)
                } catch let error as AudioInputError {
                    self?.fail(error.localizedDescription, id: id)
                } catch {
                    self?.failRecognition(id: id, heardSpeech: capture.level.heardSpeech)
                }
            }
        }
    }

    func handle(_ key: DictationKey, for id: UUID) {
        guard session.id == id else { return }
        switch key {
        case .insert: requestInsertion()
        case .cancel: cancel()
        }
    }

    var shortcutsState: DictationState {
        // Let the review editor handle Return and Escape while it owns keyboard focus,
        // including when an input method is composing marked text.
        if session.state == .reviewing && overlay.isEditorFocused { return .idle }
        return session.state
    }

    func prepareSpeech() {
        guard canSetUpSpeech else { return }
        let id = session.id
        let usesVocabularyModel = self.usesVocabularyModel
        if id != nil {
            model.message = "Preparing on-device speech recognition…"
            model.canPrepareSpeech = false
        }
        speechSetup = Task { [weak self] in
            let ready: Bool
            do {
                guard await Permissions.requestLegacySpeech() else {
                    throw DictationSpeechError.unavailable
                }
                try await SpeechRecognition.prepare(usesCustomVocabulary: usesVocabularyModel)
                ready = true
            } catch {
                ready = false
            }
            guard let self, !Task.isCancelled else { return }
            self.speechSetup = nil
            self.preparedWithVocabulary = ready ? usesVocabularyModel : nil
            let message = "Speech setup couldn’t finish. Check System Settings or try again."
            if let id {
                guard self.session.id == id else { return }
                if ready { self.cancel() }
                else {
                    self.model.message = message
                    self.model.canPrepareSpeech = true
                }
            } else if !ready, let screen = NSScreen.main ?? NSScreen.screens.first,
                      self.session.advance(.activate), let feedbackID = self.session.id {
                self.fail(message, id: feedbackID, canPrepare: true, on: screen)
            }
        }
    }

    func cancel() {
        activation?.cancel()
        activation = nil
        guard session.advance(.cancel) else { return }
        reset(animatedCancellation: true)
    }

    func resetOverlayPosition() { overlay.resetPosition() }

    private func finish(review: Bool) {
        guard let id = session.id,
              session.advance(review ? .finishAndReview : .finishAndInsert) else { return }
        capture?.stop()
        if !review { destination = InputDestination.capture() }
        model.previewExpanded = false
        model.liveTranscript = ""
        updateOverlay()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(12)) }
            catch { return }
            self?.fail(DictationSpeechError.timedOut.localizedDescription, id: id)
        }
    }

    private func didTranscribe(_ text: String, id: UUID, heardSpeech: Bool, usesVocabularyModel: Bool) {
        guard session.id == id else { return }
        if session.state == .recording {
            fail(DictationSpeechError.endedEarly.localizedDescription, id: id)
            return
        }
        guard heardSpeech, Transcript.containsText(text) else {
            fail(DictationSpeechError.noSpeech.localizedDescription, id: id)
            return
        }
        guard session.advance(.finalized, for: id) else { return }
        preparedWithVocabulary = usesVocabularyModel
        stopRecognition()
        model.transcript = text
        if session.state == .inserting {
            commitInsertion(id: id)
        } else {
            model.isCopied = TranscriptClipboard.copy(model.transcript) != nil
            updateOverlay()
        }
    }

    private func requestInsertion() {
        switch session.state {
        case .recording:
            finish(review: false)
        case .reviewing:
            guard Transcript.containsText(model.transcript), let id = session.id,
                  session.advance(.insert) else { return }
            destination = InputDestination.capture()
            commitInsertion(id: id)
        default:
            return
        }
    }

    private func commitInsertion(id: UUID) {
        let clipboardCount = TranscriptClipboard.copy(model.transcript)
        updateOverlay()
        insertion = Task { [weak self] in
            guard let self, self.session.id == id else { return }
            do {
                let target = try (self.destination ?? .failure(.noOriginalInput)).get()
                try await target.insert(self.model.transcript, clipboardCount: clipboardCount)
                if clipboardCount == nil {
                    self.fail("Text inserted. Scribe couldn’t copy it to the clipboard.", id: id)
                    return
                }
                if self.session.advance(.inserted, for: id) { self.reset() }
            } catch is CancellationError {
                return
            } catch {
                let message = clipboardCount == nil ? error.localizedDescription :
                    "Copied to clipboard. " + error.localizedDescription
                self.fail(message, id: id)
            }
        }
    }

    private func copyForRecovery() {
        guard session.state == .error, Transcript.containsText(model.transcript) else { return }
        if TranscriptClipboard.copy(model.transcript) != nil {
            cancel()
        } else {
            model.message = "Couldn’t copy the transcript. Try again or select the text in the editor."
        }
    }

    private func retry() {
        guard Transcript.containsText(model.transcript), session.advance(.retry) else { return }
        updateOverlay()
    }

    private func failRecognition(id: UUID, heardSpeech: Bool) {
        guard session.id == id else { return }
        let processing = session.state == .processingForInsertion || session.state == .processingForReview
        let message = processing && !heardSpeech ? DictationSpeechError.noSpeech.localizedDescription :
            "On-device transcription failed. Start a new dictation to try again."
        fail(message, id: id)
    }

    private func fail(_ message: String, id: UUID, canPrepare: Bool = false, on screen: NSScreen? = nil) {
        guard session.advance(.failed, for: id) else { return }
        stopRecognition()
        destination = nil
        insertion = nil
        model.previewExpanded = false
        model.liveTranscript = ""
        if canPrepare { preparedWithVocabulary = nil }
        model.message = message
        model.canPrepareSpeech = canPrepare
        model.state = session.state
        if let screen { overlay.begin(on: screen) }
        else { overlay.update() }
    }

    private func stopRecognition() {
        capture?.stop()
        capture = nil
        recognition?.cancel()
        recognition = nil
        timeout?.cancel()
        timeout = nil
    }

    private func reset(animatedCancellation: Bool = false) {
        stopRecognition()
        insertion?.cancel()
        insertion = nil
        destination = nil
        model.transcript = ""
        model.liveTranscript = ""
        model.message = ""
        model.canPrepareSpeech = false
        model.isCopied = false
        if animatedCancellation { overlay.collapseAndDismiss() }
        else {
            model.previewExpanded = false
            updateOverlay()
        }
    }

    private func updateOverlay() {
        model.state = session.state
        overlay.update()
    }
}
