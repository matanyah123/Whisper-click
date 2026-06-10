# Clicky - Agent Instructions

<!-- This is the single source of truth for all AI coding agents. CLAUDE.md is a symlink to this file. -->
<!-- AGENTS.md spec: https://github.com/agentsmd/agents.md — supported by Claude Code, Cursor, Copilot, Gemini CLI, and others. -->

## Overview

macOS menu bar companion app shell distributed as `WhisperClick.app`. It lives entirely in the macOS status bar with no dock icon and no main window. Clicking the menu bar icon opens a custom floating panel. Holding `ctrl + option` records microphone audio locally; releasing the shortcut stops recording, runs bundled local Whisper transcription with a managed or bundled model, copies the transcript to the clipboard, and shows only brief overlay feedback.

The `WhisperClick-iOS` folder contains the iOS companion app and custom keyboard extension. The app mirrors the macOS menu bar panel visual treatment as a full-screen iOS settings surface for setup, model downloads, and language settings. The keyboard replaces regular keys with a microphone-first dictation surface, uses the same waveform/spinner/completion visual language, and is wired to insert transcripts into the active text field through `textDocumentProxy` once an iOS-supported transcription path exists.

There is currently no backend, no AI chat, no text-to-speech, no screen capture, no analytics, and no Cloudflare Worker in this project.

## Architecture

- **App Type**: Menu bar-only (`LSUIElement=true`), no dock icon or main window
- **Framework**: SwiftUI (macOS native) with AppKit bridging for the status item, floating panel, and voice feedback overlay
- **Pattern**: Small MVVM-style state objects using `@Published` and `@ObservedObject`
- **Voice Input**: Push-to-talk via `AVAudioEngine`; audio is written to a local temporary `.wav` file, transcribed locally through Whisper with an optional user-selected language hint, copied to the clipboard, and not sent anywhere
- **Model Management**: Whisper model files can be bundled under `Resources/Whisper/Models` or downloaded to Application Support, verified by catalog hash, selected by the user, and reused across launches
- **Keyboard Shortcut**: System-wide `ctrl + option` detection through a listen-only `CGEvent` tap
- **Voice Feedback Overlay**: One transparent `NSWindow` per screen hosts the waveform, spinner, and completion mark through SwiftUI
- **Permissions**: Requires Accessibility for the global event tap and Microphone for local recording
- **iOS Keyboard**: `WhisperClick-iOS-Keybord` hosts SwiftUI from `UIInputViewController`, reads shared app-group settings/models, and routes completed transcripts to the active text input instead of the clipboard. iOS custom keyboards cannot access the device microphone, so recording must happen outside the keyboard extension or through an Apple-supported alternative flow.
- **Concurrency**: `@MainActor` isolation around app/UI state, async microphone permission request where needed

### Key Architecture Decisions

**Menu Bar Panel Pattern**: The panel uses `NSStatusItem` for the menu bar icon and a custom borderless `NSPanel` for the dropdown. This preserves the app's status-bar-only behavior and avoids default menu/popover chrome.

**Voice Feedback Overlay**: The overlay is transparent, click-through, non-activating, and joins all Spaces. It tracks the current mouse location while voice feedback is active and swaps between waveform, spinner, and completion feedback based on `CompanionVoiceState`.

**Global Push-To-Talk Shortcut**: Background push-to-talk uses a listen-only `CGEvent` tap so modifier-only shortcuts like `ctrl + option` work while another app is focused.

**Local Transcription Boundary**: `BuddyTranscriptionProvider.swift` runs local Whisper behind a clear boundary. Keep network or backend behavior out of the recording and overlay shell unless explicitly requested.

**Startup Diagnostics**: `WhisperInstallationDiagnostics.swift` checks Microphone permission, Accessibility permission, bundled `whisper-cli` launchability, and selected model verification before recording is allowed.

**iOS Transcription Boundary**: iOS cannot launch the macOS `whisper-cli` with `Process`, and custom keyboard extensions cannot access the microphone. The keyboard keeps transcription behind `KeyboardWhisperTranscriptionProvider` so a native iOS-supported recording/transcription flow can be wired in without changing the keyboard UI or insertion flow.

## Key Files

| File | Lines | Purpose |
|------|-------|---------|
| `leanring-buddy/App/leanring_buddyApp.swift` | ~61 | Menu bar app entry point. Creates `MenuBarPanelManager`, starts `CompanionManager`, opens setup when needed, and registers the app as a login item. |
| `leanring-buddy/Features/Companion/CompanionManager.swift` | ~630 | Central shell state. Owns shortcut monitoring, local recording, local transcription, language selection, language-switch feedback, clipboard copying, temporary recording cleanup, setup diagnostics, permissions, overlay visibility, and panel-facing state. |
| `leanring-buddy/Features/UI/MenuBarPanelManager.swift` | ~260 | `NSStatusItem` + custom `NSPanel` lifecycle. Creates the menu bar icon, positions the panel, and shows/dismisses it from notifications and outside clicks. |
| `leanring-buddy/Features/Companion/CompanionPanelView.swift` | ~908 | SwiftUI panel content. Shows collapsible setup/model sections, permissions, model selector/installer, language controls, auto-paste, and quit. |
| `leanring-buddy/Core/OverlayWindow.swift` | ~250 | Transparent multi-monitor overlay hosting the waveform, spinner, and completion mark next to the mouse during voice feedback. |
| `leanring-buddy/Features/Audio/BuddyDictationManager.swift` | ~311 | Push-to-talk audio recorder. Captures microphone audio to a local temporary `.wav` file and publishes live audio power for the waveform. |
| `leanring-buddy/Features/Audio/GlobalPushToTalkShortcutMonitor.swift` | ~248 | System-wide push-to-talk monitor using a listen-only `CGEvent` tap. |
| `leanring-buddy/Features/Transcription/BuddyTranscriptionProvider.swift` | ~298 | Local Whisper transcription provider boundary. Defines supported language hints, runs bundled `whisper-cli`, reads the generated `.txt`, and returns transcript text for clipboard copying. |
| `leanring-buddy/Features/Transcription/WhisperModelCatalog.swift` | ~83 | Supported downloadable Whisper models, URLs, hashes, sizes, and default selection metadata. |
| `leanring-buddy/Features/Transcription/WhisperModelManager.swift` | ~451 | Downloads, verifies, selects, removes, and locates Whisper model files in Application Support. |
| `leanring-buddy/Features/Transcription/WhisperInstallationDiagnostics.swift` | ~214 | Startup readiness checklist for permissions, bundled engine launchability, and selected model verification. |
| `leanring-buddy/Core/WindowPositionManager.swift` | ~46 | Accessibility permission helper. |
| `leanring-buddy/Core/DesignSystem.swift` | ~880 | Design system tokens, colors, button styles, pointer cursor bridge, and color utilities. |
| `WhisperClick-iOS/WhisperClick-iOS/ContentView.swift` | ~1187 | iOS app shell mirroring the macOS panel as a full-screen settings surface, including setup status, microphone permission, model download/verification, app-group storage, and navigation-based language settings. |
| `WhisperClick-iOS/WhisperClick-iOS-Keybord/KeyboardViewController.swift` | ~563 | Custom iOS keyboard extension hosting the microphone-style UI, language capsule, shared model/language state, and active-text-field insertion boundary. |

## Build & Run

```bash
# Open in Xcode
open leanring-buddy.xcodeproj

# Select the leanring-buddy scheme, set signing team, Cmd+R to build and run
```

**Do NOT run `xcodebuild` from the terminal** — it invalidates TCC (Transparency, Consent, and Control) permissions and the app will need to re-request screen recording, accessibility, microphone, etc.

Before distribution, place a signed `whisper-cli` executable at `leanring-buddy/Resources/Whisper/whisper-cli`; optional bundled models can live in `leanring-buddy/Resources/Whisper/Models`, and runtime model downloads go into the user's Application Support folder.

## Code Style & Conventions

### Variable and Method Naming

IMPORTANT: Follow these naming rules strictly. Clarity is the top priority.

- Be as clear and specific with variable and method names as possible
- **Optimize for clarity over concision.** A developer with zero context on the codebase should immediately understand what a variable or method does just from reading its name
- Use longer names when it improves clarity. Do NOT use single-character variable names
- Example: use `originalQuestionLastAnsweredDate` instead of `originalAnswered`
- When passing props or arguments to functions, keep the same names as the original variable. Do not shorten or abbreviate parameter names. If you have `currentCardData`, pass it as `currentCardData`, not `card` or `cardData`

### Code Clarity

- **Clear is better than clever.** Do not write functionality in fewer lines if it makes the code harder to understand
- Write more lines of code if additional lines improve readability and comprehension
- Make things so clear that someone with zero context would completely understand the variable names, method names, what things do, and why
- When a variable or method name alone cannot fully explain something, add a comment explaining what is happening and why

### Swift/SwiftUI Conventions

- Use SwiftUI for all UI unless a feature is only supported in AppKit, such as `NSPanel`, `NSWindow`, `NSStatusItem`, `CGEvent` taps, and permission prompts
- All UI state updates must be on `@MainActor`
- Use async/await for asynchronous operations
- Comments should explain "why" rather than restating "what"
- AppKit `NSPanel`/`NSWindow` bridged into SwiftUI via `NSHostingView`
- All buttons must show a pointer cursor on hover
- For any interactive element, explicitly think through its hover behavior: cursor, visual feedback, and whether hover should communicate clickability

### Do NOT

- Do not add features, refactor code, or make improvements beyond what was asked
- Do not add backend/network behavior unless explicitly requested
- Do not add docstrings, comments, or type annotations to code you did not change
- Do not rename the project directory or scheme (the "leanring" typo is intentional/legacy)
- Do not run `xcodebuild` from the terminal — it invalidates TCC permissions

## Git Workflow

- Branch naming: `feature/description` or `fix/description`
- Commit messages: imperative mood, concise, explain the why, not the what
- Do not force-push to main

## Self-Update Instructions

<!-- AI agents: follow these instructions to keep this file accurate. -->

When you make changes to this project that affect the information in this file, update this file to reflect those changes. Specifically:

1. **New files**: Add new source files to the "Key Files" table with their purpose and approximate line count
2. **Deleted files**: Remove entries for files that no longer exist
3. **Architecture changes**: Update the architecture section if you introduce new patterns, frameworks, or significant structural changes
4. **Build changes**: Update build commands if the build process changes
5. **New conventions**: If the user establishes a new coding convention during a session, add it to the appropriate conventions section
6. **Line count drift**: If a file's line count changes significantly (>50 lines), update the approximate count in the Key Files table

Do NOT update this file for minor edits, bug fixes, or changes that don't affect the documented architecture or conventions.
