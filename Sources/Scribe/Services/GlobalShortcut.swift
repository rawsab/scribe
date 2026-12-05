import ApplicationServices
import Carbon.HIToolbox
import Foundation

enum ActivationModifier: String, CaseIterable, Identifiable {
    case control, option, shift, disabled
    var id: Self { self }
    var title: String { self == .disabled ? "Menu bar only" : "Double-tap \(rawValue.capitalized)" }
    var flag: CGEventFlags {
        switch self {
        case .control: .maskControl
        case .option: .maskAlternate
        case .shift: .maskShift
        case .disabled: []
        }
    }
    var keyCodes: Set<Int64> {
        switch self {
        case .control: [59, 62]
        case .option: [58, 61]
        case .shift: [56, 60]
        case .disabled: []
        }
    }
}

struct ModifierTapDetector {
    var interval: TimeInterval = 0.45
    private var pressedAt: TimeInterval?
    private var firstRelease: TimeInterval?
    private var heldModifiers: Set<Int64> = []

    mutating func observeModifier(code: Int64, flags: CGEventFlags, at time: TimeInterval,
                                  activation: ActivationModifier) -> Bool {
        guard activation.keyCodes.contains(code) else {
            interrupt()
            return false
        }
        if !flags.contains(activation.flag) {
            let wasSingleTap = heldModifiers == [code]
            heldModifiers.removeAll()
            return wasSingleTap && up(at: time)
        }
        if heldModifiers.contains(code) {
            heldModifiers.remove(code)
            interrupt()
        } else {
            heldModifiers.insert(code)
            down(at: time, alone: heldModifiers.count == 1 && flags == activation.flag)
        }
        return false
    }

    mutating func down(at time: TimeInterval, alone: Bool) {
        guard alone, pressedAt == nil else { interrupt(); return }
        if let firstRelease, time < firstRelease || time - firstRelease > interval {
            self.firstRelease = nil
        }
        pressedAt = time
    }

    mutating func up(at time: TimeInterval) -> Bool {
        guard let pressedAt, time >= pressedAt, time - pressedAt <= 0.35 else {
            interrupt()
            return false
        }
        self.pressedAt = nil
        if firstRelease != nil {
            self.firstRelease = nil
            return true
        }
        firstRelease = time
        return false
    }

    mutating func interrupt() {
        pressedAt = nil
        firstRelease = nil
    }
}

enum DictationKey: Equatable { case insert, cancel }

struct DictationKeyGate {
    private var held: Set<Int64> = []

    mutating func filter(code: Int64, down: Bool, repeated: Bool, modifiers: CGEventFlags,
                         state: DictationState) -> (swallow: Bool, action: DictationKey?) {
        if !down { return (held.remove(code) != nil, nil) }
        if held.contains(code) { return (true, nil) }
        guard !repeated, state != .idle else { return (false, nil) }
        if code == 53, modifiers.isEmpty {
            held.insert(code)
            return (true, .cancel)
        }
        if (code == 36 || code == 76), state != .error, modifiers.subtracting(.maskSecondaryFn) == .maskShift {
            held.insert(code)
            let canInsert = state == .recording || state == .reviewing
            return (true, canInsert ? .insert : nil)
        }
        return (false, nil)
    }

    mutating func reset() { held.removeAll() }
}

@MainActor
final class GlobalShortcut {
    var activation = ActivationModifier.control { didSet { resetActivation() } }
    var state: () -> DictationState = { .idle }
    var activate: () -> Void = {}
    var action: (DictationKey) -> Void = { _ in }
    var isInstalled: Bool { listener?.isEnabled ?? false }

    private var detector = ModifierTapDetector()
    private var keys = DictationKeyGate()
    private var listener: EventTap?
    private var filter: EventTap?
    private lazy var sessionHotKeys = SessionHotKeys { [weak self] key in
        guard let self else { return }
        let state = self.state()
        if key == .cancel && state != .idle || key == .insert && state == .recording {
            self.action(key)
        }
    }
    private let otherModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn]

    func install(allowKeyFiltering: Bool) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if allowKeyFiltering, filter?.enable() != true {
            filter?.invalidate()
            filter = EventTap(options: .defaultTap, types: [.keyDown, .keyUp], context: context) {
                _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    manager.filterDictationKeys(type, event) ? nil : Unmanaged.passUnretained(event)
                }
            }
        } else if !allowKeyFiltering {
            filter?.invalidate()
            filter = nil
            keys.reset()
        }
        guard listener?.enable() != true else { return }
        listener?.invalidate()
        listener = EventTap(options: .listenOnly,
                            types: [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown],
                            context: context) { _, type, event, context in
            if let context {
                let manager = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { manager.observeActivation(type, event) }
            }
            return Unmanaged.passUnretained(event)
        }
    }

    func uninstall() {
        sessionHotKeys.stop()
        listener?.invalidate()
        filter?.invalidate()
        listener = nil
        filter = nil
        keys.reset()
        resetActivation()
    }

    func updateSessionKeys(_ state: DictationState) {
        let needsFallback = filter?.isEnabled != true &&
            [.recording, .processingForInsertion, .processingForReview, .inserting].contains(state)
        if needsFallback { sessionHotKeys.start() }
        else { sessionHotKeys.stop() }
    }

    private func resetActivation() {
        detector = ModifierTapDetector()
    }

    private func observeActivation(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            resetActivation()
            _ = listener?.enable()
            return
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let modifiers = event.flags.intersection(otherModifiers)
        if type == .flagsChanged {
            let time = Double(event.timestamp) / 1_000_000_000
            if detector.observeModifier(code: code, flags: modifiers, at: time, activation: activation),
               state() == .idle {
                activate()
            }
            return
        }
        detector.interrupt()
    }

    private func filterDictationKeys(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            keys.reset()
            _ = filter?.enable()
            return false
        }
        guard type == .keyDown || type == .keyUp else { return false }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let modifiers = event.flags.intersection(otherModifiers)
        let result = keys.filter(code: code, down: type == .keyDown,
                                 repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                                 modifiers: modifiers, state: state())
        if let command = result.action { action(command) }
        return result.swallow
    }
}

// Carbon registers only these specific chords, without a process-wide key filter.
@MainActor
final class SessionHotKeys {
    private static let signature: OSType = 0x53435242
    private var handler: EventHandlerRef?
    private var hotKeys: [EventHotKeyRef] = []
    private let action: (DictationKey) -> Void

    init(action: @escaping (DictationKey) -> Void) {
        self.action = action
    }

    @discardableResult
    func start() -> Int {
        guard handler == nil else { return hotKeys.count }
        let target = GetApplicationEventTarget()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size,
                                    nil, &id) == noErr, id.signature == SessionHotKeys.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let hotKeys = Unmanaged<SessionHotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKeys.action(id.id == 3 ? .cancel : .insert) }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return 0 }
        let bindings = [(kVK_Return, shiftKey), (kVK_ANSI_KeypadEnter, shiftKey), (kVK_Escape, 0)]
        for (index, binding) in bindings.enumerated() {
            var hotKey: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
            if RegisterEventHotKey(UInt32(binding.0), UInt32(binding.1), id, target, 0, &hotKey) == noErr,
               let hotKey {
                hotKeys.append(hotKey)
            }
        }
        if hotKeys.isEmpty { stop() }
        return hotKeys.count
    }

    func stop() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

@MainActor
private struct EventTap {
    private let port: CFMachPort
    private let source: CFRunLoopSource

    var isEnabled: Bool { CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) }

    init?(options: CGEventTapOptions, types: [CGEventType], context: UnsafeMutableRawPointer,
          callback: CGEventTapCallBack) {
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: options, eventsOfInterest: mask, callback: callback,
                                           userInfo: context),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return nil }
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        _ = enable()
    }

    func enable() -> Bool {
        guard CFMachPortIsValid(port) else { return false }
        if !isEnabled { CGEvent.tapEnable(tap: port, enable: true) }
        return isEnabled
    }

    func invalidate() {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFMachPortInvalidate(port)
    }
}
