# Scribe

On-device voice dictation for macOS, built for prompting Codex CLI and other terminal tools.

**Super simple to use:** double-tap Control, talk, then press Shift-Enter to paste your words wherever you're typing.

| ![Scribe recording over a Codex CLI session](docs/images/waveform.png) | ![Scribe showing a live transcript preview](docs/images/live-transcript.png) |
| :---: | :---: |
| Plain dictation | Dictation with live preview |

## Features

- Small floating overlay with a live waveform
- Optional live transcript: click the waveform to show it
- Paste right away, or stop to review and edit first
- Custom vocabulary for names and jargon
- Uses Apple's native speech recognition, on your Mac (English only)
- Native macOS app with no dependencies

## Requirements

- Apple Silicon Mac running macOS 15 or later
- Swift 6.2 (Xcode 26) to build

## Install

```bash
git clone https://github.com/rawsab/scribe.git
cd scribe
./scripts/build-app.sh
open .build/Scribe.app
```

Scribe lives in the menu bar. It needs Microphone, Speech Recognition, Accessibility and Input Monitoring access. If the first dictation asks for the speech model, choose **Set Up Speech Recognition…** from the menu.

The build is ad-hoc signed by default, so macOS may ask for permissions again after a rebuild. Set `SIGNING_IDENTITY` to a signing certificate to avoid that.

## Usage

| Action | Shortcut |
| --- | --- |
| Start dictating | Double-tap Control |
| Finish and paste | Shift-Enter |
| Stop and review | ■ button |
| New line while reviewing | Enter or Option-Enter |
| Cancel | Esc |

The transcript is also copied to your clipboard. You can switch the activation key to Option or Shift, or use the menu bar only.

## Development

```bash
swift test
```
