import AppKit

@MainActor
enum TranscriptClipboard {
    static func copy(_ text: String, to pasteboard: NSPasteboard = .general) -> Int? {
        let item = NSPasteboardItem()
        guard Transcript.containsText(text), item.setString(text, forType: .string) else { return nil }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item]) ? pasteboard.changeCount : nil
    }
}
