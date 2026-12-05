import AppKit
import SwiftUI

private final class EditingTextView: NSTextView {
    var cancel: () -> Void = {}
    var insert: () -> Void = {}

    override var needsPanelToBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
        if event.keyCode == 53 && modifiers.isEmpty && !hasMarkedText() { cancel(); return }
        if event.keyCode == 36 || event.keyCode == 76, !hasMarkedText() {
            let keyboardModifiers = modifiers.subtracting(.function)
            if keyboardModifiers == .shift {
                if !event.isARepeat { insert() }
                return
            }
            if keyboardModifiers.isEmpty || keyboardModifiers == .option { insertNewline(nil); return }
        }
        super.keyDown(with: event)
    }

}

struct TranscriptEditor: NSViewRepresentable {
    @Binding var text: String
    var edited: () -> Void
    var cancel: () -> Void
    var insert: () -> Void
    private static let font = NSFont.systemFont(ofSize: 14)

    static func preferredHeight(for text: String, width: CGFloat) -> CGFloat {
        let size = CGSize(width: max(1, width), height: .greatestFiniteMagnitude)
        let bounds = ((text + "\u{200B}") as NSString).boundingRect(
            with: size, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
        )
        return min(216, max(64, ceil(bounds.height) + 16))
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.borderType = .noBorder
        let editor = EditingTextView(frame: .zero)
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.drawsBackground = false
        editor.font = Self.font
        editor.textColor = .labelColor
        editor.insertionPointColor = .labelColor
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainerInset = NSSize(width: 1, height: 6)
        editor.setAccessibilityLabel("Transcription")
        editor.string = text
        editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        editor.delegate = context.coordinator
        scroll.documentView = editor
        DispatchQueue.main.async { [weak editor] in
            guard let editor else { return }
            editor.window?.makeFirstResponder(editor)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? EditingTextView else { return }
        if editor.string != text && !editor.hasMarkedText() { editor.string = text }
        editor.cancel = cancel
        editor.insert = insert
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TranscriptEditor
        init(parent: TranscriptEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            guard parent.text != editor.string else { return }
            parent.text = editor.string
            parent.edited()
        }
    }
}
