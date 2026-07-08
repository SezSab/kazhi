# Kazhi

**System-wide real-time dictation for macOS, powered by [Soniox](https://soniox.com) `stt-rt-v5`.**

Press a global hotkey in *any* app → speak → your words stream into the active window as you talk. A floating overlay shows the live transcript.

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
- **Multilingual interface** — English, Bulgarian, Turkish, German, Russian, Spanish (follows the system language, switchable in Settings)
- **Full Soniox v5 controls** — 60+ transcription languages, language hints (with strict mode), automatic language identification, endpoint detection (max delay / sensitivity / latency level), custom vocabulary & context for domain terms, and real-time translation
- **Menu bar app** — no Dock icon, dictation history (local only), launch at login, API key stored in the macOS Keychain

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

## Architecture

```
Hotkey (KeyboardShortcuts) → DictationController (state machine)
  → AudioCapture   AVAudioEngine → 16 kHz mono PCM s16le
  → SonioxClient   WebSocket wss://stt-rt.soniox.com — final tokens append,
                   non-final tokens replace, empty frame ends the stream
  → TextInserter   CGEvent unicode typing (flags cleared — held hotkey
                   modifiers must not turn text into shortcuts) or ⌘V paste
  → OverlayPanel   non-activating NSPanel + SwiftUI
```

Debug log: `~/Library/Application Support/Kazhi/debug.log`. External triggers for scripting/testing: distributed notifications `bg.nux.kazhi.toggle` and `bg.nux.kazhi.typetest`.

## License

MIT © Sezer Sabah
