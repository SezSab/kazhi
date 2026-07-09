# Kazhi

**System-wide real-time dictation and live captions for macOS, powered by [Soniox](https://soniox.com) `stt-rt-v5`.**

Press a global hotkey in *any* app → speak → your words stream into the active window as you talk. A floating overlay shows the live transcript. Or flip on **Live Captions** and Kazhi transcribes — and optionally translates — whatever your Mac is playing (YouTube, calls, movies) as cinema-style subtitles.

![Live captions translating Spanish audio to English in real time](docs/live-captions-translate.png)
*Live captions while watching a video: the original small on top, the translation big below — fully in real time.*

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/SezSab/kazhi/master/install.sh | bash
```

Requires macOS 14+, Xcode command line tools, and a [Soniox API key](https://console.soniox.com).

## Features

- **Global hotkey** (default ⌥Space, configurable) — works everywhere, in two modes: toggle or push-to-talk (hold to speak)
- **Live overlay** — non-activating floating panel with waveform, partial/final transcript, detected language, and a timer; never steals focus
- **Text insertion** into the frontmost app:
  - *live* (token by token, as Soniox finalizes them) or *on stop* (whole utterance)
  - via synthetic unicode keyboard events (works in terminals too) or clipboard + ⌘V with clipboard restore
- **Live captions** (default ⌃⌥Space) — captures system audio via ScreenCaptureKit (no virtual audio drivers) and renders it as elegant dark-glass subtitles: rolling text, waveform, detected language, LIVE indicator. Optional real-time translation into your language, with the original shown alongside
- **Multilingual interface** — English, Bulgarian, Turkish, German, Russian, Spanish (follows the system language, switchable in Settings)
- **Full Soniox v5 controls** — 60+ transcription languages, language hints (with strict mode), automatic language identification, endpoint detection (max delay / sensitivity / latency level), custom vocabulary & context for domain terms, and real-time translation
- **Menu bar app** — no Dock icon, dictation history (local only), launch at login, API key stored in the macOS Keychain

## Screenshots

Real-time translation with per-language rules and speaker diarization — mixed-language audio stays readable: languages you know remain original, the rest translate.

| | |
|---|---|
| ![Caption settings: hotkey, real-time translation, per-language rules, diarization](docs/settings-captions.png) | ![General settings: hotkey recorder, push-to-talk or toggle, launch at login](docs/settings-general.png) |
| *Captions: translation target, languages to keep original, diarization* | *General: hotkey, push-to-talk or toggle, behavior* |
| ![Advanced settings: Soniox model picker, custom vocabulary and context](docs/settings-advanced.png) | ![Transcription settings: language hints, endpoint detection tuning](docs/settings-transcription.png) |
| *Advanced: model picker, custom vocabulary & context, translation for dictation* | *Transcription: language hints, endpoint detection tuning* |

![Live captions with speaker diarization, English to Bulgarian](docs/live-captions.png)
*Speaker labels (S1/S2) from real-time diarization while translating English to Bulgarian.*

## Build from source

```bash
git clone https://github.com/SezSab/kazhi.git
cd kazhi
./scripts/bundle.sh          # swift build + .app bundle → build/Kazhi.app
cp -R build/Kazhi.app /Applications/
open /Applications/Kazhi.app
```

The bundle script signs with your Apple Development certificate if one exists (recommended — an ad-hoc signature changes on every rebuild, which silently invalidates the Accessibility grant), otherwise falls back to ad-hoc.

## First run

1. Enter your Soniox API key in **Settings → Advanced** (opens automatically when no key is set).
2. Grant **Microphone** access when prompted.
3. Grant **Accessibility** (System Settings → Privacy & Security → Accessibility → Kazhi), then **restart the app** — macOS accepts synthetic keyboard events only for processes started after the grant.
4. For Live Captions: grant **Screen Recording** (System Settings → Privacy & Security → Screen Recording → Kazhi) — that's where macOS keeps system-audio capture — and restart the app.

## Architecture

```
Hotkey (KeyboardShortcuts) → DictationController (state machine)
  → AudioCapture   AVAudioEngine → 16 kHz mono PCM s16le
  → SonioxClient   WebSocket wss://stt-rt.soniox.com — final tokens append,
                   non-final tokens replace, empty frame ends the stream
  → TextInserter   CGEvent unicode typing (flags cleared — held hotkey
                   modifiers must not turn text into shortcuts) or ⌘V paste
  → OverlayPanel   non-activating NSPanel + SwiftUI

Captions hotkey → CaptionController
  → SystemAudioCapture   ScreenCaptureKit audio stream → PCM16Converter
  → SonioxClient          same protocol, optional one-way translation
  → CaptionPanel          subtitle-style non-activating panel
```

Debug log: `~/Library/Application Support/Kazhi/debug.log`. External triggers for scripting/testing: distributed notifications `bg.nux.kazhi.toggle` and `bg.nux.kazhi.typetest`.

## License

MIT © Sezer Sabah
