import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum DictationInsertionError: LocalizedError {
    case accessibilityRequired, noOriginalInput, destinationChanged, unsupportedInput, pastePermissionRequired,
         clipboardUnavailable, writeFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityRequired: "Enable Accessibility for this build to paste into other apps."
        case .noOriginalInput: "Scribe couldn’t verify the selected field. Click an editable field and retry."
        case .destinationChanged: "The field or cursor moved while finishing. Click where you want the text and retry."
        case .unsupportedInput: "This field doesn’t support automatic insertion for this transcript."
        case .pastePermissionRequired: "macOS blocked automatic paste. Check Scribe’s Accessibility permission."
        case .clipboardUnavailable: "Scribe couldn’t verify the clipboard for automatic paste."
        case .writeFailed: "Scribe couldn’t complete the insertion request. Check the field before retrying."
        }
    }
}

@MainActor
struct InputDestination {
    private let application: NSRunningApplication
    private let element: AXUIElement
    private let selection: CFRange
    private let originalValue: String

    static func capture() -> Result<Self, DictationInsertionError> {
        guard Permissions.accessibility else { return .failure(.accessibilityRequired) }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let application = NSWorkspace.shared.frontmostApplication, !application.isTerminated,
              application.processIdentifier != ownPID,
              let element = focusedInput(in: application),
              let selection = selectedRange(of: element),
              let value = fieldValue(of: element),
              selection.location <= value.utf16.count,
              selection.length <= value.utf16.count - selection.location else { return .failure(.noOriginalInput) }
        return .success(Self(application: application, element: element, selection: selection, originalValue: value))
    }

    func insert(_ transcript: String, clipboardCount: Int?) async throws {
        guard Permissions.accessibility else { throw DictationInsertionError.accessibilityRequired }
        // AppKit can return keyboard focus asynchronously after the review panel orders out.
        for _ in 0..<4 {
            try Task.checkCancellation()
            if isOriginalInputFocused {
                try write(transcript, clipboardCount: clipboardCount)
                return
            }
            try await Task.sleep(for: .milliseconds(45))
        }
        throw DictationInsertionError.destinationChanged
    }

    private var isOriginalInputFocused: Bool {
        guard !application.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier,
              let focused = Self.focusedInput(in: application), CFEqual(focused, element),
              let range = Self.selectedRange(of: focused),
              range.location == selection.location, range.length == selection.length else { return false }
        return Self.fieldValue(of: focused) == originalValue
    }

    private func write(_ transcript: String, clipboardCount: Int?) throws {
        if transcript.rangeOfCharacter(from: .newlines) != nil,
           Self.stringAttribute(kAXRoleAttribute, of: element) != kAXTextAreaRole {
            throw DictationInsertionError.unsupportedInput
        }
        let range = NSRange(location: selection.location, length: selection.length)
        if (originalValue as NSString).substring(with: range) == transcript { return }
        let attribute = kAXSelectedTextAttribute as CFString
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, attribute, &settable) == .success, settable.boolValue {
            switch AXUIElementSetAttributeValue(element, attribute, transcript as CFString) {
            case .success:
                return
            case .attributeUnsupported, .notImplemented:
                break
            default:
                throw DictationInsertionError.writeFailed
            }
        }
        try paste(transcript, clipboardCount: clipboardCount)
    }

    private func paste(_ text: String, clipboardCount: Int?) throws {
        // Pasting control characters or multiline text can submit input in terminals.
        let unsafeCharacters = CharacterSet.newlines.union(.controlCharacters)
        guard Permissions.eventPosting else { throw DictationInsertionError.pastePermissionRequired }
        guard text.rangeOfCharacter(from: unsafeCharacters) == nil,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            throw DictationInsertionError.unsupportedInput
        }
        let clipboard = NSPasteboard.general
        try Task.checkCancellation()
        guard isOriginalInputFocused else { throw DictationInsertionError.destinationChanged }
        guard let clipboardCount, clipboard.changeCount == clipboardCount,
              clipboard.string(forType: .string) == text, clipboard.changeCount == clipboardCount else {
            throw DictationInsertionError.clipboardUnavailable
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        // A posted paste has no completion receipt. A field's Accessibility
        // value can lag or differ after the app adjusts spacing or formatting.
        down.postToPid(application.processIdentifier)
        up.postToPid(application.processIdentifier)
    }

    private static func focusedInput(in app: NSRunningApplication) -> AXUIElement? {
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.15)
        if let input = editableFocus(in: application) { return input }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        guard let input = editableFocus(in: system) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(input, &pid) == .success, pid == app.processIdentifier else { return nil }
        return input
    }

    private static func editableFocus(in container: AXUIElement) -> AXUIElement? {
        guard let value = attribute(kAXFocusedUIElementAttribute, of: container),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let input = unsafeDowncast(value, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(input, 0.15)
        guard let role = stringAttribute(kAXRoleAttribute, of: input),
              [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
              stringAttribute(kAXSubroleAttribute, of: input) != kAXSecureTextFieldSubrole else { return nil }
        return input
    }

    private static func fieldValue(of element: AXUIElement) -> String? {
        let value = attribute(kAXValueAttribute, of: element)
        return value as? String ?? (value as? NSAttributedString)?.string
    }

    private static func selectedRange(of element: AXUIElement) -> CFRange? {
        guard let value = attribute(kAXSelectedTextRangeAttribute, of: element),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let rangeValue = unsafeDowncast(value, to: AXValue.self)
        var range = CFRange()
        guard AXValueGetValue(rangeValue, .cfRange, &range), range.location >= 0, range.length >= 0 else {
            return nil
        }
        return range
    }

    private static func stringAttribute(_ name: String, of element: AXUIElement) -> String? {
        attribute(name, of: element) as? String
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
}
