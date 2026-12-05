# System-Wide Voice Dictation for macOS

**Version:** 1.0\
**Status:** MVP Specification\
**Platform:** macOS, Apple Silicon\
**Working name:** Scribe

## 1. Product overviesw

A lightweight, native macOS application that enables users to record, transcribe, review, and insert spoken text into virtually any application using a global keyboard shortcut.

The application is inspired by ChatGPT's desktop voice transcription interface, particularly its minimal floating UI, responsive audio waveform, and frictionless recording experience.

While designed primarily for developers using terminal-based AI coding tools such as Claude Code and Codex, the application should work across the operating system without requiring application-specific integrations.

## 2. Problem statement

Desktop AI applications provide convenient voice transcription interfaces that allow users to communicate complex ideas without typing. However, terminal-based AI coding tools and many other applications lack an equally polished, accessible dictation experience.

Existing operating system dictation tools and third-party alternatives may introduce unnecessary friction, visual clutter, limited editing capabilities, or subscription costs.

The goal is to provide a fast, unobtrusive alternative that feels like a native extension of the operating system.

## 3. Product goals

- Enable voice input from virtually any macOS application.
- Make initiating and completing dictation nearly effortless.
- Recreate the fluid, responsive experience of ChatGPT's transcription interface.
- Provide immediate visual feedback through a real-time audio waveform.
- Allow users to choose between immediate insertion and reviewing their transcription.
- Minimize latency, CPU usage, and memory consumption.
- Prioritize privacy through on-device transcription.
- Avoid interfering with existing application workflows.

## 4. Target users

### Primary users

Developers who frequently interact with AI coding assistants, particularly:

- Claude Code
- Codex CLI
- Cursor
- VS Code
- Terminal and iTerm2
- Ghostty and other terminal emulators

### Secondary users

Anyone who prefers speaking over typing when composing messages, emails, documents, notes, or AI prompts.

## 5. Core user experience

### 5.1 Activation

The application runs silently in the background as a macOS menu bar utility.

When the user double-taps the Control key:

1. Identify and retain the currently active application and available focused-element information.
2. Present a compact floating recording overlay.
3. Immediately begin microphone capture.
4. Begin rendering the live audio waveform.

The user should not need to click a recording button after activating the shortcut.

The overlay should initially appear at the bottom centre of the active display without taking keyboard focus away unnecessarily from the original application.

### 5.2 Recording interface

The recording overlay contains:

- Cancel button on the left.
- Horizontally animated audio waveform in the centre.
- Stop button.
- Primary insert button on the right.

The waveform must represent actual microphone input rather than a decorative animation.

During silence, the waveform should become nearly flat. While speaking, its amplitude should respond naturally to the user's voice.

The interface must remain compact and should not obstruct a significant portion of the active application.

### 5.3 Direct insertion

While recording, the user can press Enter or click the primary insert button.

The application must:

1. Stop audio capture.
2. Finalize transcription.
3. Dismiss the floating interface.
4. Restore focus to the original application and text input where possible.
5. Insert the transcribed text at the original cursor location.

The application must not automatically submit the inserted text, execute commands, or simulate an additional Enter keypress in the destination application.

### 5.4 Review and edit

When the user clicks the stop button:

1. Stop recording.
2. Finalize transcription.
3. Expand the existing floating overlay into an editable text interface.
4. Populate the editor with the transcription.
5. Focus the text editor.

The user can then:

- Modify or correct the transcription.
- Press Enter to insert the edited text.
- Press Shift + Enter to create a new line.
- Press Escape to discard the transcription.
- Click the insert or cancel buttons.

The transition between recording and editing should happen within the same overlay rather than opening a separate window.

### 5.5 Cancellation

Pressing Escape or clicking the cancel button dismisses the overlay, stops any active recording or transcription, and discards the current session.

No text should be inserted.

### 5.6 Processing

If transcription is not immediately available when recording stops, display a compact processing state.

The processing state should:

- Clearly indicate that transcription is underway.
- Remain visually consistent with the recording overlay.
- Allow cancellation.
- Transition automatically to insertion or review, depending on the user's original action.

## 6. Keyboard controls

| Shortcut | Action |
|---|---|
| Double-tap Control | Activate dictation |
| Enter while recording | Stop, transcribe, and insert |
| Stop button | Stop, transcribe, and review |
| Enter while reviewing | Insert edited text |
| Shift + Enter | Insert a new line in the editor |
| Escape | Cancel current session |

Double-tap timing should be configurable, with an initial default of approximately 300 milliseconds.

Normal Control-key combinations must continue to function without interference.

The application must intercept Enter and Escape only when relevant to an active dictation session.

## 7. Visual design requirements

### Design direction

The interface should feel:

- Native to macOS.
- Minimal and unobtrusive.
- Modern and premium.
- Responsive and fluid.
- Visually consistent with ChatGPT's voice transcription experience.

### Recording overlay

- Compact horizontal pill-shaped container.
- Translucent or softly blurred background.
- Subtle border and shadow.
- Rounded, compact icon buttons.
- Monochromatic waveform.
- High-contrast primary insert button.
- No unnecessary labels, headings, or branding.

### Waveform

- Approximately 30–45 vertical rounded bars.
- Driven by real microphone amplitude.
- Smooth transitions between amplitude values.
- Low baseline height during silence.
- Natural variation between neighbouring bars.
- Stable width without layout shifts.
- Responsive animation without excessive CPU usage.

### Review interface

- Smoothly expands from the recording overlay.
- Multiline editable text.
- Automatically adjusts height up to a reasonable maximum.
- Scrollable for long transcriptions.
- Clear insert and cancel controls.
- Minimal visual chrome.

### Appearance

Support both light and dark macOS appearances, with a system-default setting.

All animations should respect the macOS Reduce Motion accessibility preference.

## 8. Functional requirements

### Audio capture

- Record from the system's selected microphone.
- Support built-in and external microphones.
- Provide live amplitude measurements.
- Handle microphone disconnection and recording interruptions.
- Release audio resources when inactive.
- Never record outside an explicitly initiated session.

### Speech recognition

- Prefer on-device transcription.
- Support natural conversational English.
- Preserve punctuation and paragraph structure where possible.
- Accurately transcribe common software engineering terminology.
- Preserve the user's intended meaning.
- Avoid hallucinated text during silence.
- Do not perform unsolicited AI rewriting or summarization.

The transcription engine should be abstracted behind a common interface so alternative engines can be introduced later.

### Text insertion

- Work across standard macOS text fields, browsers, editors, and terminal emulators wherever supported.
- Retain the original target application before displaying the overlay.
- Restore target focus before insertion.
- Prefer reliable paste-based insertion.
- Preserve the user's existing clipboard contents where feasible.
- Avoid accidentally submitting commands or prompts.
- If insertion fails, preserve the transcript and provide a copy fallback.
- Never paste into an unintended application when the original target cannot be restored confidently.

### Global shortcuts

- Detect a double-tap of Control.
- Distinguish standalone Control presses from modifier-key combinations.
- Avoid interfering with normal system shortcuts.
- Allow users to configure the activation shortcut.
- Prevent multiple concurrent recording sessions.

### Menu bar

Provide a small menu bar item with:

- Start dictation.
- Settings.
- Permission status.
- Quit application.

The application should not display a persistent Dock icon during ordinary use.

## 9. Settings

The MVP should provide a lightweight native settings interface containing:

- Activation shortcut.
- Double-tap sensitivity.
- Microphone selection.
- Transcription engine, if multiple engines are available.
- Appearance: system, light, or dark.
- Launch at login.
- Permission status and onboarding guidance.

Settings should persist locally between application launches.

## 10. Permissions and privacy

The application may require:

- Microphone access.
- Accessibility access.
- Input Monitoring access, depending on shortcut implementation.
- Speech Recognition permission, depending on the transcription engine.

Permission requests must include clear explanations of their purpose.

Privacy requirements:

- No recording without explicit activation.
- No cloud processing by default.
- No mandatory account creation.
- No telemetry by default.
- No permanent storage of audio recordings.
- Temporary session data should be removed after completion or cancellation.
- No logging of raw keystrokes, transcripts, or sensitive clipboard contents.

## 11. Technical architecture

### Recommended stack

| Component | Technology |
|---|---|
| Language | Swift |
| Application interface | SwiftUI |
| Floating overlay | AppKit and NSPanel |
| Audio recording | AVAudioEngine |
| Waveform rendering | SwiftUI Canvas or Core Animation |
| Global keyboard events | Core Graphics event taps |
| Speech recognition | Apple Speech framework or a local Whisper implementation |
| Text insertion | NSPasteboard, Accessibility APIs, and CGEvent |
| Settings | UserDefaults |
| Secure configuration, if needed later | Keychain |

Use native macOS frameworks wherever practical.

Avoid Electron, unnecessary web views, and external backend infrastructure.

### Application modules

- Application lifecycle coordinator.
- Dictation session coordinator.
- Global shortcut manager.
- Audio recording service.
- Waveform data processor.
- Transcription service.
- Overlay window controller.
- Text insertion service.
- Permission manager.
- Settings manager.

### Session lifecycle

The application should implement an explicit state machine with the following states:

- Idle
- Recording
- Processing for insertion
- Processing for review
- Reviewing
- Inserting
- Error

Every active session must support safe cancellation and resource cleanup.

## 12. Performance requirements

Initial performance targets:

| Metric | Target |
|---|---|
| Shortcut-to-visible-overlay latency | Under 150 ms |
| Shortcut-to-recording latency | Under 250 ms after permissions are granted |
| Waveform refresh rate | Smooth 30–60 FPS |
| Idle CPU usage | Near zero |
| Idle memory usage | Minimized; measured during testing |
| Short-recording transcription latency | Ideally under 1–2 seconds with a warmed engine |
| Paste reliability | At least 99% across supported test scenarios |

These are engineering targets, not guaranteed performance measurements. Actual results will depend on the transcription engine, recording length, hardware, and destination application.

## 13. Error handling

Provide clear, recoverable states for:

- Missing microphone permissions.
- Missing Accessibility permissions.
- Unavailable microphone.
- Empty recording or no detected speech.
- Transcription failure.
- Transcription model not installed.
- Destination application closing during recording.
- Failure to restore focus.
- Failure to insert text.

Whenever possible, preserve successful transcriptions so the user does not lose their work.

## 14. MVP scope

The initial release must include:

- Native macOS menu bar application.
- Double-tap Control activation.
- Floating recording overlay.
- Real-time audio waveform.
- Microphone recording.
- Local speech-to-text.
- Direct insertion workflow.
- Review and edit workflow.
- Cancellation.
- Original application focus restoration.
- Permission onboarding.
- Basic settings.
- Automated tests for core session and shortcut logic.

## 15. Out of scope for MVP

- User accounts and authentication.
- Subscription billing.
- Cloud synchronization.
- Mobile or Windows applications.
- AI-powered rewriting.
- Persistent transcription history.
- Custom vocabulary management.
- Application-specific formatting profiles.
- Cursor-relative overlay positioning.
- Team collaboration.
- Voice commands and automated command execution.

## 16. Future enhancements

- Resume recording after reviewing a transcript.
- Custom vocabulary and technical terminology.
- Optional filler-word removal.
- Multiple transcription languages.
- Optional cloud transcription providers.
- Local transcription history.
- Application-specific preferences.
- Caret-relative overlay positioning.
- Configurable waveform styles.
- Context-aware transcription for programming terminology.

## 17. Acceptance criteria

The MVP is successful when a user can:

1. Launch Claude Code or Codex in a terminal.
2. Double-tap Control without switching applications manually.
3. See the recording overlay immediately.
4. Speak naturally and observe responsive waveform feedback.
5. Press Enter to transcribe and insert their speech into the terminal input.
6. Alternatively, stop recording and edit the transcript before inserting it.
7. Continue typing or submit the prompt manually.
8. Cancel a recording without modifying the destination application.
9. Repeat the workflow across other supported macOS applications.

The complete experience should feel like a native operating system feature rather than a separate application workflow.


## Additional implementation requirements

### Native speech recognition

Prioritize Apple's native Speech framework over third-party transcription engines.

Evaluate SpeechAnalyzer with DictationTranscriber and SpeechTranscriber on macOS 26 or later. Select the model that provides the best combination of accuracy, responsiveness, technical vocabulary recognition, and resource efficiency.

Do not invoke the built-in macOS Dictation interface.

Perform incremental transcription internally while recording, if supported, to minimize processing latency after the user finishes speaking.

Under no circumstances should partial transcription results be inserted into the destination application. Keep all intermediate results in memory.

Only insert the finalized transcript after the user explicitly requests insertion.

### Design references

Review all images in `docs/design/` before implementing the user interface.

Use these mockups as the primary visual reference for the floating overlay, including its:

- Dimensions and proportions.
- Background materials and translucency.
- Button shapes and spacing.
- Waveform appearance.
- Recording and processing states.
- Expandable transcript editor.
- Error recovery interface.

Recreate the interface natively using SwiftUI and AppKit. Do not embed the mockup images into the application.

Keep the overlay anchored to the bottom centre of the active display as it transitions between states.

Disable redundant actions while transcription is processing, but always allow cancellation.

Prioritize visual fidelity and interaction quality. The finished application should feel as seamless and responsive as ChatGPT's desktop voice transcription interface.
