import AppKit
import SwiftUI

@MainActor
final class OverlayModel: ObservableObject {
    @Published var state = DictationState.idle
    @Published var transcript = ""
    @Published var message = ""
    @Published var canPrepareSpeech = false
    @Published var isCopied = false
    @Published var reduceMotion = false
    @Published var isExiting = false
    @Published var liveTranscript = ""
    @Published var previewExpanded = false
    @Published var previewHeight: CGFloat = 48
    var audioLevel = AudioLevel()
    var cancel: () -> Void = {}
    var review: () -> Void = {}
    var insertTranscript: () -> Void = {}
    var copyTranscript: () -> Void = {}
    var retry: () -> Void = {}
    var prepareSpeech: () -> Void = {}
    var transcriptEdited: () -> Void = {}
    var moveOverlay: (CGPoint) -> Void = { _ in }
    var finishMovingOverlay: () -> Void = {}
    var togglePreview: () -> Void = {}
    var beginPreviewResize: () -> Void = {}
    var resizePreview: (CGFloat) -> Void = { _ in }
}

@MainActor
private final class OverlayPanel: NSPanel {
    var allowsEditing = false
    override var canBecomeKey: Bool { allowsEditing }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayWindow {
    private let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: true)
    private let model: OverlayModel
    private var displayID: NSNumber?
    private static let positionKey = "overlayPosition"
    private var savedPosition = UserDefaults.standard.string(forKey: positionKey).map(NSPointFromString)
    private var displayObserver: NSObjectProtocol?
    private var visibility = 0
    private var frameAnimation: Task<Void, Never>?
    private var heightAtDragStart: CGFloat = 0
    private var isCollapsing = false
    var isEditorFocused: Bool { panel.isKeyWindow }

    init(model: OverlayModel) {
        self.model = model
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        let hostingView = NSHostingView(rootView: OverlayView(model: model))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        model.togglePreview = { [weak self] in
            guard let self, self.model.state == .recording else { return }
            let animated = !self.model.reduceMotion
            withAnimation(animated ? .easeInOut(duration: 0.24) : nil) {
                self.model.previewExpanded.toggle()
            }
            self.layout(animated: animated)
        }
        model.transcriptEdited = { [weak self] in
            self?.model.isCopied = false
            DispatchQueue.main.async {
                guard let self, self.model.state == .reviewing else { return }
                self.layout()
            }
        }
        model.beginPreviewResize = { [weak self] in
            guard let self else { return }
            self.heightAtDragStart = self.model.previewExpanded ? self.model.previewHeight : 0
        }
        model.resizePreview = { [weak self] distance in
            guard let self, self.model.state == .recording else { return }
            let height = self.heightAtDragStart + distance
            self.model.previewExpanded = height >= 24
            if self.model.previewExpanded { self.model.previewHeight = min(280, max(48, height)) }
            self.layout()
        }
        model.moveOverlay = { [weak self] origin in
            self?.frameAnimation?.cancel()
            self?.panel.setFrameOrigin(origin)
        }
        model.finishMovingOverlay = { [weak self] in
            guard let self else { return }
            let frame = self.panel.frame
            let mouse = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? self.panel.screen else {
                return
            }
            let bounds = screen.visibleFrame
            let position = CGPoint(x: min(max(frame.midX, bounds.minX), bounds.maxX - 1),
                                   y: min(max(frame.minY, bounds.minY), bounds.maxY - 1))
            self.savedPosition = position
            UserDefaults.standard.set(NSStringFromPoint(position), forKey: Self.positionKey)
            self.layout()
        }
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
    }

    func begin(on screen: NSScreen) {
        displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        update()
    }

    func resetPosition() {
        savedPosition = nil
        UserDefaults.standard.removeObject(forKey: Self.positionKey)
        layout()
    }

    func applyAppearance(_ appearance: NSAppearance?) {
        panel.appearance = appearance
    }

    func update() {
        isCollapsing = false
        model.isExiting = false
        panel.ignoresMouseEvents = false
        model.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.allowsEditing = model.state == .reviewing
        guard model.state != .idle && model.state != .inserting else {
            dismiss(immediately: model.state == .inserting)
            return
        }
        visibility += 1
        layout()
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = model.reduceMotion ? 0 : 0.13
            panel.animator().alphaValue = 1
        }
        if panel.allowsEditing { panel.makeKey() }
        else if panel.isKeyWindow { panel.resignKey() }
    }

    func reclaimEditorFocus() {
        if panel.allowsEditing { panel.makeKey() }
    }

    func collapseAndDismiss() {
        frameAnimation?.cancel()
        frameAnimation = nil
        visibility += 1
        let stamp = visibility
        panel.allowsEditing = false
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow { panel.resignKey() }
        guard panel.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finishCollapse()
            return
        }
        isCollapsing = true
        let duration = 0.155
        withAnimation(.easeOut(duration: duration)) {
            model.isExiting = true
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.visibility == stamp else { return }
                self.finishCollapse()
            }
        }
    }

    private func finishCollapse() {
        panel.orderOut(nil)
        panel.alphaValue = 0
        model.state = .idle
        model.previewExpanded = false
        model.isExiting = false
        isCollapsing = false
        frameAnimation = nil
    }

    private func layout(animated: Bool = false) {
        guard !isCollapsing else { return }
        frameAnimation?.cancel()
        frameAnimation = nil
        guard model.state != .idle, model.state != .inserting,
              let screen = savedPosition.flatMap({ point in
                  NSScreen.screens.first { $0.frame.contains(point) }
              }) ?? NSScreen.screens.first(where: {
                  ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber) == displayID
              }) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let bounds = screen.visibleFrame
        let preferredWidth: CGFloat = model.state == .reviewing || model.state == .error ? 424 : 366
        let width = min(preferredWidth, bounds.width - 24)
        let height: CGFloat
        switch model.state {
        case .reviewing: height = TranscriptEditor.preferredHeight(for: model.transcript, width: width - 64) + 78
        case .error: height = 128
        case .recording where model.previewExpanded: height = model.previewHeight + 92
        default: height = 74
        }
        let position = savedPosition.flatMap { screen.frame.contains($0) ? $0 : nil } ??
            CGPoint(x: bounds.midX, y: bounds.minY + 22)
        let size = CGSize(width: width, height: min(height, bounds.height))
        let x = min(max(position.x - size.width / 2, bounds.minX), bounds.maxX - size.width)
        let y = min(max(position.y, bounds.minY), bounds.maxY - size.height)
        let frame = CGRect(x: round(x), y: round(y), width: size.width, height: size.height)
        guard panel.frame != frame else { return }
        if animated { animateFrame(to: frame) }
        else {
            panel.setFrame(frame, display: true)
        }
    }

    private func animateFrame(to target: CGRect) {
        let start = panel.frame
        let started = ContinuousClock.now
        let duration: Duration = .milliseconds(240)
        frameAnimation = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let progress = min(1, CGFloat(started.duration(to: .now) / duration))
                let eased = progress * progress * (3 - 2 * progress)
                let frame = CGRect(x: start.minX + (target.minX - start.minX) * eased,
                                   y: start.minY + (target.minY - start.minY) * eased,
                                   width: start.width + (target.width - start.width) * eased,
                                   height: start.height + (target.height - start.height) * eased)
                self.panel.setFrame(progress == 1 ? target : frame, display: true)
                if progress == 1 { return }
                do { try await Task.sleep(for: .milliseconds(12)) }
                catch { return }
            }
        }
    }

    private func dismiss(immediately: Bool) {
        frameAnimation?.cancel()
        frameAnimation = nil
        visibility += 1
        let stamp = visibility
        panel.resignKey()
        if immediately || model.reduceMotion {
            panel.orderOut(nil)
            panel.alphaValue = 0
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.11
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.visibility == stamp else { return }
                self.panel.orderOut(nil)
            }
        }
    }
}
