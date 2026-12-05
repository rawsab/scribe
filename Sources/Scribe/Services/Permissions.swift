import AppKit
import ApplicationServices
import AVFoundation
import Speech

@MainActor
enum Permissions {
    static var microphone: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var inputMonitoring: Bool { CGPreflightListenEventAccess() }
    static var eventPosting: Bool { CGPreflightPostEventAccess() }
    static var legacySpeech: Bool {
        if #available(macOS 26, *) { return true }
        return SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    static func requestMicrophone() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    static func requestLegacySpeech() async -> Bool {
        if #available(macOS 26, *) { return true }
        if SFSpeechRecognizer.authorizationStatus() != .notDetermined { return legacySpeech }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacy("Accessibility")
    }

    static func requestInputMonitoring() {
        _ = CGRequestListenEventAccess()
        openPrivacy("ListenEvent")
    }

    static func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
