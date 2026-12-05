# Scribe engineering guidelines

- Target Apple Silicon and macOS 15 or later. Gate newer APIs with availability checks and verify against the installed SDK.
- Keep the application native and dependency-free. Use SwiftUI for presentation and AppKit for window and system integration.
- Keep capture and audio processing off the main thread. Keep application state, windows, and pasteboard transactions on the main actor.
- Capture only after activation. Keep PCM and transcripts in memory and never log audio, key content, transcripts, or clipboard data.
- Verify the original input before pasting. Never synthesize Return or automatically paste multiline text into a terminal with unknown paste mode.
- Run `swift test` and `./scripts/build-app.sh` before handing off. Record GUI results only when performed.
