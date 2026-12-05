# Implementation plan

1. Foundation. Package and bundle, accessory application lifecycle, permissions, session transitions and unit tests.
2. Capture. Nonactivating panel, event tap, microphone capture, waveform, interruption handling and cancellation.
3. Speech. Incremental on-device recognition, asset setup, finalization, timeout and error handling.
4. Review and insertion. Grow the panel in place, preserve destination focus and clipboard, provide recovery, verify in terminal clients.
5. Polish and release checks. Settings, appearance and motion, build instructions, device and display matrix, performance measurements.

The app now connects the menu and configurable shortcut to capture, resizable live transcription preview, and review. Shift-Return and the insertion arrow copy the finalized text, then attempt insertion into the field focused when the action was requested. Scribe rechecks the field and selection before inserting. Stop opens review and copies the finalized transcript. Escape cancels the current session and collapses the overlay. Terminal testing and remaining settings are open.

The development build is signed ad hoc unless `SIGNING_IDENTITY` is set. macOS can reject a saved privacy grant after a rebuild changes the app's signature. For the current development build, remove the stale Scribe entry and add the current `.build/Scribe.app` in Input Monitoring and Accessibility.

See [TESTING.md](TESTING.md) for verification outcomes.
