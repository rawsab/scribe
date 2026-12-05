# Verification

## 2026-12-04

- `swift test` passed all six tests on Apple Silicon with macOS 15.8 and the macOS 26.2 SDK. The suite covers session transitions, stale results, empty transcripts, and shortcut event handling.
- `./scripts/build-app.sh` built the arm64 app and passed strict code signature verification.
- After the macOS 15 transcript fix, all 11 tests passed and the signed app rebuilt. New cases cover phrase resets after pauses, empty final callbacks, cumulative results, and intentional repetition.
- For the overlay update, all 11 tests passed and the signed app rebuilt. A native AppKit test window exercised the recording-to-processing-to-review transition, verified editor focus and a stable review frame, and checked programmatic movement and bottom-center reset with sample text.
- For live preview, all 12 tests passed and the signed app rebuilt. A native AppKit test window expanded and collapsed the preview, received sample updates without resizing or taking focus, and switched to a focused review editor during the opening animation.
- For the clipboard workflow and Control listener update, all 18 tests passed and the signed app rebuilt. Tests covered both Control key codes, double-tap timing, stutter cleanup, state transitions, and multiline text written to an isolated pasteboard. A native AppKit test window verified that increasing and decreasing preview height preserves its bottom anchor and that an interim text correction leaves the window frame stable.
- The affected Scribe process had no registered event taps. macOS privacy logs showed that the Input Monitoring entry matched an older build's signing requirement.
- For insertion into the field selected at completion, all 19 tests passed and the signed app rebuilt. A native review window verified that Return and Shift-Return call the insertion action and Option-Return adds a newline.
- When Shift-Return and the arrow were retried, the live process had a passive Control listener and no active keyboard filter. macOS logs showed that the Accessibility entry still matched an older signing requirement.
- For Shift-Return-only completion, clipboard-first insertion, and Escape dismissal, all 20 tests passed and the signed app rebuilt. A native test window verified session hotkey registration and dispatch, the Escape collapse and fade, and reopening while dismissal was still animating.
- After adding the waveform end fade and removing exact-text readback as a post-paste failure condition, all 20 tests passed and the signed app rebuilt.
- After refining the Escape animation, all 20 tests passed and the signed app rebuilt. A native test window verified that the panel frame stays fixed during the exit, dismissal completes, and an immediate reopen clears the exit state.
