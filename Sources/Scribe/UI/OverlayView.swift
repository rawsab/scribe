import AppKit
import SwiftUI

struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    @Environment(\.colorScheme) private var scheme
    private var expanded: Bool { model.previewExpanded || model.state == .reviewing || model.state == .error }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: expanded ? 22 : 28, style: .continuous)
        Group {
            switch model.state {
            case .reviewing: review
            case .error: error
            case .processingForInsertion, .processingForReview: processing
            case .recording: recording
            case .idle, .inserting: Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.state == .recording ? .bottom : .center)
        .background {
            OverlayMaterial(radius: expanded ? 22 : 28)
                .overlay { shape.fill(scheme == .dark ? .black.opacity(0.18) : .white.opacity(0.12)) }
                .allowsHitTesting(false)
        }
        .overlay { shape.strokeBorder(.primary.opacity(0.14), lineWidth: 0.75).allowsHitTesting(false) }
        .overlay(alignment: .top) {
            HStack(spacing: 3) {
                ForEach(0..<3) { _ in Circle().fill(.primary.opacity(0.32)).frame(width: 2, height: 2) }
            }
                .frame(width: 72, height: 12)
                .overlay {
                    if model.state == .recording {
                        dragRegion(click: model.togglePreview, resize: model.resizePreview)
                            .help("Drag to resize the live transcript")
                    } else {
                        dragRegion()
                    }
                }
                .accessibilityHidden(true)
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.23), radius: 8, y: 3)
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .foregroundStyle(.primary)
        .blur(radius: model.isExiting ? 3 : 0)
        .scaleEffect(model.isExiting ? 0.99 : 1)
        .offset(y: model.isExiting ? 3 : 0)
    }

    private var cancel: some View {
        OverlayIcon(symbol: "xmark", label: "Cancel", action: model.cancel)
    }

    private var insertButton: some View {
        OverlayIcon(symbol: "arrow.up", label: "Paste transcript", primary: true, action: model.insertTranscript)
    }

    private var recording: some View {
        VStack(spacing: 0) {
            if model.previewExpanded {
                LiveTranscriptView(text: model.liveTranscript, reduceMotion: model.reduceMotion)
                    .frame(height: model.previewHeight)
                    .padding(.horizontal, 15)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
                    .transition(model.reduceMotion ? .identity : .softReveal)
            }
            HStack(spacing: 10) {
                cancel
                Waveform(level: model.audioLevel, reduceMotion: model.reduceMotion)
                    .padding(.horizontal, 3)
                    .frame(maxWidth: .infinity)
                    .overlay { dragRegion(click: model.togglePreview) }
                    .help(model.previewExpanded ? "Hide live transcript" : "Show live transcript")
                    .accessibilityLabel(model.previewExpanded ? "Hide live transcript" : "Show live transcript")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.togglePreview() }
                OverlayIcon(symbol: "stop.fill", label: "Stop and review", action: model.review)
                insertButton
            }
            .padding(.horizontal, 9)
            .frame(height: 54)
        }
    }

    private var processing: some View {
        HStack(spacing: 10) {
            cancel
            HStack(spacing: 9) {
                if model.reduceMotion {
                    Image(systemName: "ellipsis").accessibilityHidden(true)
                } else {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                }
                Text("Transcribing…").font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            insertButton.disabled(true).opacity(0.35)
        }
        .padding(.horizontal, 9)
    }

    private var review: some View {
        VStack(spacing: 0) {
            TranscriptEditor(text: $model.transcript, edited: model.transcriptEdited,
                             cancel: model.cancel, insert: model.insertTranscript)
                .padding(.horizontal, 11)
                .padding(.top, 14)
            Divider().opacity(0.45)
            HStack {
                cancel
                if model.isCopied {
                    Label("Copied", systemImage: "checkmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("⌥↩ New line")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Option Return inserts a new line")
                insertButton
                    .disabled(!Transcript.containsText(model.transcript))
                    .opacity(Transcript.containsText(model.transcript) ? 1 : 0.4)
            }
            .padding(.horizontal, 9)
            .frame(height: 43)
        }
    }

    private var error: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(model.message, systemImage: "exclamationmark.circle")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 7) {
                Spacer()
                if Transcript.containsText(model.transcript) {
                    Button("Copy Text", action: model.copyTranscript).buttonStyle(OverlayTextButtonStyle(primary: true))
                    Button("Edit Text", action: model.retry)
                        .buttonStyle(OverlayTextButtonStyle())
                } else if model.canPrepareSpeech {
                    Button("Speech Setup", action: model.prepareSpeech).buttonStyle(OverlayTextButtonStyle(primary: true))
                }
                Button("Dismiss", action: model.cancel).buttonStyle(OverlayTextButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    private func dragRegion(click: (() -> Void)? = nil, resize: ((CGFloat) -> Void)? = nil) -> some View {
        OverlayDragRegion(move: model.moveOverlay, finish: model.finishMovingOverlay, click: click,
                          beginResize: model.beginPreviewResize, resize: resize)
    }
}

private struct OverlayMaterial: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.layer?.cornerRadius = radius
    }
}

private struct OverlayDragRegion: NSViewRepresentable {
    let move: (CGPoint) -> Void
    let finish: () -> Void
    let click: (() -> Void)?
    let beginResize: () -> Void
    let resize: ((CGFloat) -> Void)?

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.move = move
        view.finish = finish
        view.click = click
        view.beginResize = beginResize
        view.resize = resize
    }

    final class DragView: NSView {
        var move: (CGPoint) -> Void = { _ in }
        var finish: () -> Void = {}
        var click: (() -> Void)?
        var beginResize: () -> Void = {}
        var resize: ((CGFloat) -> Void)?
        private var offset: CGPoint?
        private var start: CGPoint?
        private var moved = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: resize == nil ? .openHand : .resizeUpDown)
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            let mouse = NSEvent.mouseLocation
            start = mouse
            offset = CGPoint(x: mouse.x - window.frame.minX, y: mouse.y - window.frame.minY)
            moved = false
            if resize != nil { beginResize() }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let offset, let start else { return }
            let mouse = NSEvent.mouseLocation
            if let resize {
                let distance = mouse.y - start.y
                guard moved || abs(distance) > 4 else { return }
                moved = true
                resize(distance)
                return
            }
            guard moved || hypot(mouse.x - start.x, mouse.y - start.y) > 4 else { return }
            moved = true
            move(CGPoint(x: mouse.x - offset.x, y: mouse.y - offset.y))
        }

        override func mouseUp(with event: NSEvent) {
            guard offset != nil else { return }
            offset = nil
            start = nil
            if moved {
                if resize == nil { finish() }
            } else if bounds.contains(convert(event.locationInWindow, from: nil)) {
                click?()
            }
            moved = false
        }
    }
}

private struct OverlayIcon: View {
    let symbol: String
    let label: String
    var primary = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: primary ? 16 : 12, weight: primary ? .regular : .semibold))
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(OrbButtonStyle(primary: primary))
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct OrbButtonStyle: ButtonStyle {
    var primary: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(primary ? .black : Color.primary)
            .background {
                Circle().fill(primary ? .white.opacity(configuration.isPressed ? 0.72 : hovering ? 0.88 : 1) :
                    Color.primary.opacity(configuration.isPressed ? 0.20 : hovering ? 0.14 : 0.08))
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

private struct OverlayTextButtonStyle: ButtonStyle {
    var primary = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(primary ? .black : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 11)
            .frame(minHeight: 25)
            .background {
                Capsule().fill(primary ? .white.opacity(configuration.isPressed ? 0.72 : hovering ? 0.88 : 1) :
                    Color.primary.opacity(configuration.isPressed ? 0.20 : hovering ? 0.14 : 0.08))
            }
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }
}

private struct Waveform: View {
    let level: AudioLevel
    let reduceMotion: Bool
    @Environment(\.displayScale) private var scale
    @State private var values = Array(repeating: Float(0), count: 38)
    @State private var next = 0

    var body: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(values.count)
            let width = min(2.6, max(1.5, step * 0.53))
            for index in values.indices {
                let sample = CGFloat(values[(next + index) % values.count])
                let height = 2 + (size.height - 2) * sample
                let x = ((CGFloat(index) + 0.5) * step * scale).rounded() / scale
                let rect = CGRect(x: x - width / 2, y: (size.height - height) / 2, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2),
                             with: .color(.primary.opacity(0.58 + sample * 0.42)))
            }
        }
        .frame(height: 32)
        .mask {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.14), location: 0),
                .init(color: .black, location: 0.16),
                .init(color: .black, location: 0.84),
                .init(color: .black.opacity(0.14), location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        }
        .accessibilityLabel("Microphone activity")
        .task(id: reduceMotion) {
            while !Task.isCancelled {
                values[next] = level.current
                next = (next + 1) % values.count
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 64 : 31))
            }
        }
    }
}
