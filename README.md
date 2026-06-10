# WhisperClick

A macOS menu bar app for instant, fully local voice dictation. Hold `⌃ ctrl + ⌥ option` anywhere, speak, release — your words are transcribed on-device with Whisper and copied to the clipboard.

No accounts. No backend. No analytics. Audio never leaves your Mac.

## How it works

1. **Hold `ctrl + option`** in any app. A small waveform overlay appears next to your cursor while you speak.
2. **Release** the shortcut. Recording stops and the audio is transcribed locally by a bundled `whisper-cli` (whisper.cpp).
3. **Paste.** The transcript is on your clipboard. With auto-paste enabled, it's inserted into the focused text field for you.

The app lives entirely in the status bar — no dock icon, no main window. Clicking the menu bar icon opens a floating panel with setup status, model management, language settings, auto-paste, and quit.

## Features

- **Push-to-talk dictation** — system-wide modifier-only shortcut (`ctrl + option`) that works while any app is focused
- **100% local transcription** — audio is written to a temporary `.wav`, transcribed on-device, then cleaned up
- **Model management** — download, verify (hash-checked), select, and remove Whisper models from the panel:

  | Model | Whisper variant | Size | Notes |
  |---|---|---|---|
  | Fast | `base` | ~142 MB | Small download, good for quick notes |
  | Balanced | `small` | ~466 MB | Recommended default, multilingual |
  | Accurate | `large-v3-turbo-q5_0` | ~547 MB | Best accuracy, ideal on Apple Silicon |

- **Multilingual** — automatic language detection or an explicit language hint (dozens of languages supported)
- **Voice feedback overlay** — transparent, click-through overlay on every screen showing waveform → spinner → completion states near the mouse
- **Auto-paste** — optionally inserts the transcript into the active text field after transcription
- **Startup diagnostics** — checks microphone permission, accessibility permission, engine launchability, and model integrity before recording is allowed
- **Login item** — starts with your Mac

## Permissions

| Permission | Why |
|---|---|
| Microphone | Recording your voice during push-to-talk |
| Accessibility | The global `ctrl + option` shortcut (listen-only event tap) and auto-paste |
| Network (outbound) | Downloading Whisper models from Hugging Face only |

## Requirements

- macOS, Xcode (SwiftUI + AppKit, no external package dependencies)
- A signed `whisper-cli` executable at `leanring-buddy/Resources/Whisper/whisper-cli` (from [whisper.cpp](https://github.com/ggerganov/whisper.cpp))
- Optional: pre-bundled models in `leanring-buddy/Resources/Whisper/Models`; otherwise models download to Application Support at runtime

## Build & run

```bash
open leanring-buddy.xcodeproj
```

Select the `leanring-buddy` scheme, set your signing team, and run with `Cmd+R`.

> **Note:** Do not build with `xcodebuild` from the terminal — it invalidates TCC permissions (microphone, accessibility) and the app will re-prompt for them every run.

> The "leanring" typo in the project/scheme name is intentional legacy — don't rename it.

## Architecture

SwiftUI with AppKit bridging where required (`NSStatusItem`, borderless `NSPanel`, transparent overlay `NSWindow`s, `CGEvent` tap). Small MVVM-style state objects with `@Published`/`@ObservedObject`, `@MainActor` isolation around UI state.

| Component | File |
|---|---|
| App entry point, login item registration | `leanring-buddy/App/leanring_buddyApp.swift` |
| Central shell state (recording, transcription, clipboard, permissions, overlay) | `Features/Companion/CompanionManager.swift` |
| Menu bar icon + floating panel lifecycle | `Features/UI/MenuBarPanelManager.swift` |
| Panel UI (setup, models, languages, auto-paste) | `Features/Companion/CompanionPanelView.swift` |
| Push-to-talk recorder (`AVAudioEngine` → temp `.wav`) | `Features/Audio/BuddyDictationManager.swift` |
| Global shortcut monitor (listen-only `CGEvent` tap) | `Features/Audio/GlobalPushToTalkShortcutMonitor.swift` |
| Local Whisper transcription boundary | `Features/Transcription/BuddyTranscriptionProvider.swift` |
| Model catalog (URLs, hashes, sizes) | `Features/Transcription/WhisperModelCatalog.swift` |
| Model download/verify/select/remove | `Features/Transcription/WhisperModelManager.swift` |
| Startup readiness checks | `Features/Transcription/WhisperInstallationDiagnostics.swift` |
| Multi-monitor voice feedback overlay | `Core/OverlayWindow.swift` |

## Distribution

The app disables the App Sandbox and relies on Accessibility (global event tap, synthetic paste events), so it is intended for **direct distribution with Developer ID signing and notarization** (Hardened Runtime is already enabled), not the Mac App Store.

## Privacy

- Audio is recorded to a temporary local file and deleted after transcription
- Transcription runs entirely on-device; transcripts go only to your clipboard
- The only network traffic is model downloads from `huggingface.co`, verified against known hashes
