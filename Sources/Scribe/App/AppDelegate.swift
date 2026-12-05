import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let vocabulary = CustomVocabularyStore()
    private lazy var dictation = DictationController(vocabulary: vocabulary)
    private var vocabularyWindow: NSWindow?
    private let shortcut = GlobalShortcut()
    private var item: NSStatusItem!
    private var startItem: NSMenuItem!
    private var setupItem: NSMenuItem!
    private var microphoneItem: NSMenuItem!
    private var accessibilityItem: NSMenuItem!
    private var inputMonitoringItem: NSMenuItem!
    private var activationObserver: NSObjectProtocol?
    private var shortcutItems: [NSMenuItem] = []
    private static let shortcutKey = "activationModifier"

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Scribe")

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        startItem = add("Start Dictation", #selector(startDictation), to: menu)
        let shortcutItem = NSMenuItem(title: "Activation Shortcut", action: nil, keyEquivalent: "")
        let shortcutMenu = NSMenu()
        shortcutMenu.autoenablesItems = false
        shortcutItems = ActivationModifier.allCases.map { modifier in
            let item = add(modifier.title, #selector(selectShortcut(_:)), to: shortcutMenu)
            item.representedObject = modifier.rawValue
            return item
        }
        shortcutItem.submenu = shortcutMenu
        menu.addItem(shortcutItem)
        _ = add("Custom Vocabulary…", #selector(showVocabulary), to: menu)
        setupItem = add("Set Up Speech Recognition…", #selector(setupSpeech), to: menu)
        _ = add("Reset Overlay Position", #selector(resetOverlayPosition), to: menu)
        menu.addItem(.separator())
        microphoneItem = add("Microphone…", #selector(microphoneSettings), to: menu)
        accessibilityItem = add("Accessibility…", #selector(accessibilitySettings), to: menu)
        inputMonitoringItem = add("Input Monitoring…", #selector(inputSettings), to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Scribe", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu

        shortcut.activation = UserDefaults.standard.string(forKey: Self.shortcutKey)
            .flatMap(ActivationModifier.init(rawValue:)) ?? .control
        updateShortcutMenu()
        shortcut.state = { [weak self] in self?.dictation.shortcutsState ?? .idle }
        shortcut.activate = { [weak self] in
            Task { @MainActor [weak self] in self?.dictation.start() }
        }
        shortcut.action = { [weak self] key in
            guard let id = self?.dictation.session.id else { return }
            Task { @MainActor [weak self] in self?.dictation.handle(key, for: id) }
        }
        dictation.sessionStateChanged = { [weak self] state in self?.shortcut.updateSessionKeys(state) }
        refreshShortcut()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshShortcut()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        dictation.cancel()
        shortcut.uninstall()
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshShortcut()
        startItem.isEnabled = dictation.canStart
        if dictation.isPreparingSpeech { setupItem.title = "Preparing Speech Recognition…" }
        else if dictation.speechIsReady { setupItem.title = "Speech Recognition Ready" }
        else { setupItem.title = "Set Up Speech Recognition…" }
        setupItem.isEnabled = !dictation.speechIsReady && dictation.canSetUpSpeech
        microphoneItem.title = Permissions.microphone ? "Microphone Allowed" : "Allow Microphone…"
        accessibilityItem.title = Permissions.accessibility ? "Accessibility Allowed" : "Allow Accessibility…"
        if shortcut.isInstalled { inputMonitoringItem.title = "Keyboard Listener Active" }
        else if Permissions.inputMonitoring { inputMonitoringItem.title = "Keyboard Listener Unavailable…" }
        else { inputMonitoringItem.title = "Allow Input Monitoring…" }
    }

    private func refreshShortcut() {
        let canFilter = Permissions.accessibility
        if Permissions.inputMonitoring || canFilter { shortcut.install(allowKeyFiltering: canFilter) }
        else { shortcut.uninstall() }
        shortcut.updateSessionKeys(dictation.session.state)
    }

    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func startDictation() { dictation.start() }
    @objc private func setupSpeech() { dictation.prepareSpeech() }
    @objc private func resetOverlayPosition() { dictation.resetOverlayPosition() }

    @objc private func showVocabulary() {
        if vocabularyWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 340),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Custom Vocabulary"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: CustomVocabularyView(store: vocabulary))
            window.center()
            vocabularyWindow = window
        }
        NSApp.activate()
        vocabularyWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func selectShortcut(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String,
              let modifier = ActivationModifier(rawValue: value) else { return }
        shortcut.activation = modifier
        UserDefaults.standard.set(modifier.rawValue, forKey: Self.shortcutKey)
        updateShortcutMenu()
        refreshShortcut()
    }

    private func updateShortcutMenu() {
        for item in shortcutItems {
            item.state = item.representedObject as? String == shortcut.activation.rawValue ? .on : .off
        }
    }

    @objc private func microphoneSettings() {
        Task {
            if !(await Permissions.requestMicrophone()) { Permissions.openPrivacy("Microphone") }
        }
    }

    @objc private func accessibilitySettings() { Permissions.requestAccessibility() }
    @objc private func inputSettings() { Permissions.requestInputMonitoring() }
}
