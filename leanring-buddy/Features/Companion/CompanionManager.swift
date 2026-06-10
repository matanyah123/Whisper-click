//
//  CompanionManager.swift
//  leanring-buddy
//
//  Minimal state manager for the extracted Clicky UI shell. It shows the
//  voice feedback overlay, listens for Control+Option, records microphone audio while
//  the shortcut is held, then transcribes locally and copies the result.
//

import AVFoundation
import Combine
import SwiftUI

enum CompanionVoiceState {
    case idle
    case preparingToRecord
    case listening
    case transcribing
    case copiedToClipboard
    case failed
}

@MainActor
final class CompanionManager: ObservableObject {
    private static let autoPastePreferenceKey = "clicky.shouldAutoPaste"
    private static let selectedTranscriptionLanguageCodeKey = "clicky.selectedTranscriptionLanguageCode"
    private static let previousTranscriptionLanguageCodeKey = "clicky.previousTranscriptionLanguageCode"
    private static let addedTranscriptionLanguageCodesKey = "clicky.addedTranscriptionLanguageCodes"
    private static let completionFeedbackDurationSeconds: TimeInterval = 2.0
    private static let languageSwitchFeedbackDurationSeconds: TimeInterval = 1.0
    private static let pushToTalkReleaseGraceDurationSeconds: TimeInterval = 0.5

    @Published private(set) var voiceState: CompanionVoiceState = .idle
    @Published private(set) var currentAudioPowerLevel: CGFloat = 0
    @Published private(set) var hasAccessibilityPermission = false
    @Published private(set) var hasMicrophonePermission = false
    @Published private(set) var shouldAutoPaste: Bool
    @Published private(set) var selectedTranscriptionLanguageCode: String
    @Published private(set) var addedTranscriptionLanguageCodes: [String]
    @Published private(set) var isOverlayVisible = false
    @Published private(set) var languageSwitchFeedbackText: String?
    @Published private(set) var lastTranscriptionErrorMessage: String?

    let buddyDictationManager = BuddyDictationManager()
    let whisperModelManager = WhisperModelManager()
    let whisperInstallationDiagnostics = WhisperInstallationDiagnostics()

    private let transcriptionProvider = BuddyLocalWhisperTranscriptionProvider()
    private let globalPushToTalkShortcutMonitor = GlobalPushToTalkShortcutMonitor()
    private let overlayWindowManager = OverlayWindowManager()
    private var shortcutTransitionCancellable: AnyCancellable?
    private var audioPowerCancellable: AnyCancellable?
    private var recordingStateCancellable: AnyCancellable?
    private var modelManagerChangeCancellable: AnyCancellable?
    private var diagnosticsChangeCancellable: AnyCancellable?
    private var accessibilityCheckTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var pendingKeyboardShortcutStartTask: Task<Void, Never>?
    private var pendingKeyboardShortcutStopTask: Task<Void, Never>?
    private var activeTranscriptionTask: Task<Void, Never>?
    private var completionFeedbackTask: Task<Void, Never>?
    private var languageSwitchFeedbackTask: Task<Void, Never>?
    private var activeRecordingActivationMode: BuddyPushToTalkShortcut.ActivationMode?
    private var previousTranscriptionLanguageCode: String?
    private var isRefreshingWhisperSetup = false

    init() {
        let userDefaults = UserDefaults.standard

        shouldAutoPaste = userDefaults.bool(
            forKey: Self.autoPastePreferenceKey
        )
        selectedTranscriptionLanguageCode = userDefaults.string(
            forKey: Self.selectedTranscriptionLanguageCodeKey
        ) ?? WhisperLanguageCatalog.automaticLanguageCode
        previousTranscriptionLanguageCode = userDefaults.string(
            forKey: Self.previousTranscriptionLanguageCodeKey
        )
        addedTranscriptionLanguageCodes = userDefaults.stringArray(
            forKey: Self.addedTranscriptionLanguageCodesKey
        ) ?? []

        if selectedTranscriptionLanguage == nil {
            selectedTranscriptionLanguageCode = WhisperLanguageCatalog.automaticLanguageCode
        }
    }

    var allPermissionsGranted: Bool {
        hasAccessibilityPermission && hasMicrophonePermission
    }

    var isReadyForTranscription: Bool {
        whisperInstallationDiagnostics.snapshot.isReadyForTranscription
    }

    var selectedTranscriptionLanguage: WhisperLanguageDefinition? {
        WhisperLanguageCatalog.language(for: selectedTranscriptionLanguageCode)
    }

    var selectedWhisperLanguageCode: String? {
        selectedTranscriptionLanguageCode == WhisperLanguageCatalog.automaticLanguageCode
            ? nil
            : selectedTranscriptionLanguageCode
    }

    var configuredTranscriptionLanguages: [WhisperLanguageDefinition] {
        [WhisperLanguageCatalog.automaticLanguage]
            + addedTranscriptionLanguageCodes.compactMap(WhisperLanguageCatalog.language(for:))
    }

    var addedTranscriptionLanguages: [WhisperLanguageDefinition] {
        addedTranscriptionLanguageCodes.compactMap(WhisperLanguageCatalog.language(for:))
    }

    func start() {
        whisperInstallationDiagnostics.markChecking()
        refreshAllPermissions()
        bindSetupObjectChanges()
        bindAudioPowerLevel()
        bindRecordingState()
        bindShortcutTransitions()
        startModelFileChangeMonitoring()
        startPermissionPolling()
        startWakeObserver()
        refreshWhisperSetup()
    }

    func stop() {
        pendingKeyboardShortcutStartTask?.cancel()
        pendingKeyboardShortcutStartTask = nil
        pendingKeyboardShortcutStopTask?.cancel()
        pendingKeyboardShortcutStopTask = nil
        activeTranscriptionTask?.cancel()
        activeTranscriptionTask = nil
        completionFeedbackTask?.cancel()
        completionFeedbackTask = nil
        languageSwitchFeedbackTask?.cancel()
        languageSwitchFeedbackTask = nil
        languageSwitchFeedbackText = nil
        activeRecordingActivationMode = nil
        globalPushToTalkShortcutMonitor.stop()
        buddyDictationManager.cancelCurrentDictation()
        overlayWindowManager.hideOverlay()
        isOverlayVisible = false
        shortcutTransitionCancellable?.cancel()
        audioPowerCancellable?.cancel()
        recordingStateCancellable?.cancel()
        modelManagerChangeCancellable?.cancel()
        diagnosticsChangeCancellable?.cancel()
        whisperModelManager.stopMonitoringModelFileChanges()
        accessibilityCheckTimer?.invalidate()
        accessibilityCheckTimer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func refreshAllPermissions() {
        hasAccessibilityPermission = WindowPositionManager.hasAccessibilityPermission()
        hasMicrophonePermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

        if hasAccessibilityPermission {
            globalPushToTalkShortcutMonitor.start()
        } else {
            globalPushToTalkShortcutMonitor.stop()
        }
    }

    func requestMicrophonePermission() {
        let authorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)

        if authorizationStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshAllPermissions()
                }
            }
            return
        }

        openMicrophoneSettings()
    }

    func requestAccessibilityPermission() {
        WindowPositionManager.requestAccessibilityPermission()
        refreshAllPermissions()
    }

    func openAccessibilitySettings() {
        WindowPositionManager.openAccessibilitySettings()
        refreshAllPermissions()
    }

    func openMicrophoneSettings() {
        guard let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") else { return }
        NSWorkspace.shared.open(settingsURL)
    }

    func showOverlay() {
        overlayWindowManager.showOverlay(onScreens: NSScreen.screens, companionManager: self)
        isOverlayVisible = true
    }

    func hideOverlay() {
        overlayWindowManager.hideOverlay()
        isOverlayVisible = false
    }

    func toggleAutoPastePreference() {
        shouldAutoPaste.toggle()
        UserDefaults.standard.set(
            shouldAutoPaste,
            forKey: Self.autoPastePreferenceKey
        )
    }

    func selectTranscriptionLanguage(_ languageDefinition: WhisperLanguageDefinition) {
        updatePreviousLanguageBeforeSelecting(languageDefinition.code)
        selectedTranscriptionLanguageCode = languageDefinition.code
        saveTranscriptionLanguagePreferences()
    }

    func addTranscriptionLanguage(_ languageDefinition: WhisperLanguageDefinition) {
        guard languageDefinition.code != WhisperLanguageCatalog.automaticLanguageCode else { return }
        guard !addedTranscriptionLanguageCodes.contains(languageDefinition.code) else {
            selectTranscriptionLanguage(languageDefinition)
            return
        }

        addedTranscriptionLanguageCodes.append(languageDefinition.code)
        updatePreviousLanguageBeforeSelecting(languageDefinition.code)
        selectedTranscriptionLanguageCode = languageDefinition.code
        saveTranscriptionLanguagePreferences()
    }

    func removeTranscriptionLanguage(_ languageDefinition: WhisperLanguageDefinition) {
        guard languageDefinition.code != WhisperLanguageCatalog.automaticLanguageCode else { return }

        addedTranscriptionLanguageCodes.removeAll { languageCode in
            languageCode == languageDefinition.code
        }

        if selectedTranscriptionLanguageCode == languageDefinition.code {
            selectedTranscriptionLanguageCode = WhisperLanguageCatalog.automaticLanguageCode
        }

        saveTranscriptionLanguagePreferences()
    }

    func switchTranscriptionLanguageFromShortcut(isFirstPressInShortcutHold: Bool) {
        let targetLanguageDefinition = nextShortcutLanguageTarget(
            isFirstPressInShortcutHold: isFirstPressInShortcutHold
        )

        updatePreviousLanguageBeforeSelecting(targetLanguageDefinition.code)
        selectedTranscriptionLanguageCode = targetLanguageDefinition.code
        saveTranscriptionLanguagePreferences()
        showLanguageSwitchFeedback(for: targetLanguageDefinition)
    }

    func moveTranscriptionLanguage(withCode movedLanguageCode: String, toTargetCode targetLanguageCode: String) {
        guard movedLanguageCode != WhisperLanguageCatalog.automaticLanguageCode,
              targetLanguageCode != WhisperLanguageCatalog.automaticLanguageCode,
              let movedLanguageIndex = addedTranscriptionLanguageCodes.firstIndex(of: movedLanguageCode),
              let targetLanguageIndex = addedTranscriptionLanguageCodes.firstIndex(of: targetLanguageCode),
              movedLanguageIndex != targetLanguageIndex
        else {
            return
        }

        let movedLanguageCode = addedTranscriptionLanguageCodes.remove(at: movedLanguageIndex)
        let insertionIndex = targetLanguageIndex
        addedTranscriptionLanguageCodes.insert(
            movedLanguageCode,
            at: min(insertionIndex, addedTranscriptionLanguageCodes.count)
        )
        saveTranscriptionLanguagePreferences()
    }

    func selectWhisperModel(_ modelDefinition: WhisperModelDefinition) {
        whisperModelManager.selectModel(modelDefinition)
    }

    func installSelectedWhisperModel() {
        Task { [weak self] in
            guard let self else { return }

            await whisperModelManager.installSelectedModel()
            startModelFileChangeMonitoring()
            refreshWhisperSetup()
        }
    }

    func removeWhisperModel(_ modelDefinition: WhisperModelDefinition) {
        whisperModelManager.removeModel(modelDefinition)
        startModelFileChangeMonitoring()
        refreshWhisperSetup()
    }

    func revealWhisperModelInFinder(_ modelDefinition: WhisperModelDefinition) {
        guard let installedModelURL = whisperModelManager.installedModelURL(for: modelDefinition) else { return }

        NSWorkspace.shared.activateFileViewerSelecting([installedModelURL])
    }

    func refreshWhisperSetup() {
        guard !isRefreshingWhisperSetup else { return }
        isRefreshingWhisperSetup = true

        Task { [weak self] in
            guard let self else { return }
            defer { isRefreshingWhisperSetup = false }

            await whisperInstallationDiagnostics.refresh(
                hasAccessibilityPermission: hasAccessibilityPermission,
                modelManager: whisperModelManager
            )
        }
    }

    private func startWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAllPermissions()
            }
        }
    }

    private func startPermissionPolling() {
        // Poll at 5s while permissions are missing; once both are granted
        // the timer keeps running but refreshAllPermissions() becomes nearly
        // free (just reads two cached system values). Using a longer interval
        // prevents AXIsProcessTrusted() from piling up on the main actor.
        accessibilityCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }

                self.refreshAllPermissions()
            }
        }
    }

    private func startModelFileChangeMonitoring() {
        whisperModelManager.startMonitoringModelFileChanges { [weak self] in
            self?.refreshWhisperSetup()
        }
    }

    private func bindSetupObjectChanges() {
        modelManagerChangeCancellable = whisperModelManager.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }

        diagnosticsChangeCancellable = whisperInstallationDiagnostics.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }

    private func bindAudioPowerLevel() {
        audioPowerCancellable = buddyDictationManager.$currentAudioPowerLevel
            .receive(on: DispatchQueue.main)
            .sink { [weak self] currentAudioPowerLevel in
                self?.currentAudioPowerLevel = currentAudioPowerLevel
            }
    }

    private func bindRecordingState() {
        recordingStateCancellable = buddyDictationManager.$isRecordingFromKeyboardShortcut
            .combineLatest(buddyDictationManager.$isPreparingToRecord)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isRecordingFromKeyboardShortcut, isPreparingToRecord in
                guard let self else { return }
                guard self.activeTranscriptionTask == nil else { return }
                guard self.voiceState != .copiedToClipboard && self.voiceState != .failed else { return }

                if isRecordingFromKeyboardShortcut {
                    voiceState = .listening
                } else if isPreparingToRecord {
                    voiceState = .preparingToRecord
                } else {
                    voiceState = .idle
                }
            }
    }

    private func bindShortcutTransitions() {
        shortcutTransitionCancellable = globalPushToTalkShortcutMonitor
            .shortcutTransitionPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] transition in
                self?.handleShortcutTransition(transition)
            }
    }

    private func handleShortcutTransition(_ transition: BuddyPushToTalkShortcut.ShortcutTransition) {
        switch transition {
        case .pressed(let activationMode):
            pendingKeyboardShortcutStopTask?.cancel()
            pendingKeyboardShortcutStopTask = nil

            if buddyDictationManager.isRecordingFromKeyboardShortcut {
                if activeRecordingActivationMode == .toggle {
                    stopActiveRecording()
                } else {
                    voiceState = .listening
                    showOverlay()
                }

                return
            }

            guard !buddyDictationManager.isDictationInProgress else { return }
            guard isReadyForTranscription else {
                NotificationCenter.default.post(name: .clickyShowPanel, object: nil)
                return
            }

            NotificationCenter.default.post(name: .clickyDismissPanel, object: nil)
            showOverlay()
            activeTranscriptionTask?.cancel()
            activeTranscriptionTask = nil
            completionFeedbackTask?.cancel()
            completionFeedbackTask = nil
            lastTranscriptionErrorMessage = nil
            activeRecordingActivationMode = activationMode

            pendingKeyboardShortcutStartTask?.cancel()
            pendingKeyboardShortcutStartTask = Task {
                await buddyDictationManager.startPushToTalkFromKeyboardShortcut { [weak self] recordingResult in
                    self?.handleFinishedRecording(recordingResult)
                }
            }
        case .released:
            pendingKeyboardShortcutStartTask?.cancel()
            pendingKeyboardShortcutStartTask = nil

            if activeRecordingActivationMode == .pushToTalk {
                scheduleKeyboardShortcutStopAfterGracePeriod()
            }
        case .languageSwitch(let isFirstPressInShortcutHold):
            pendingKeyboardShortcutStartTask?.cancel()
            pendingKeyboardShortcutStartTask = nil
            switchTranscriptionLanguageFromShortcut(
                isFirstPressInShortcutHold: isFirstPressInShortcutHold
            )
        case .cancel:
            cancelActiveRecordingOrTranscription()
        case .none:
            break
        }
    }

    private func scheduleKeyboardShortcutStopAfterGracePeriod() {
        pendingKeyboardShortcutStopTask?.cancel()
        pendingKeyboardShortcutStopTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(Self.pushToTalkReleaseGraceDurationSeconds * 1_000_000_000)
            )
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard let self else { return }

                self.pendingKeyboardShortcutStopTask = nil
                self.stopActiveRecording()
            }
        }
    }

    private func stopActiveRecording() {
        activeRecordingActivationMode = nil
        buddyDictationManager.stopPushToTalkFromKeyboardShortcut()
    }

    private func cancelActiveRecordingOrTranscription() {
        pendingKeyboardShortcutStartTask?.cancel()
        pendingKeyboardShortcutStartTask = nil
        pendingKeyboardShortcutStopTask?.cancel()
        pendingKeyboardShortcutStopTask = nil
        activeRecordingActivationMode = nil

        completionFeedbackTask?.cancel()
        completionFeedbackTask = nil
        languageSwitchFeedbackTask?.cancel()
        languageSwitchFeedbackTask = nil
        languageSwitchFeedbackText = nil
        lastTranscriptionErrorMessage = nil

        activeTranscriptionTask?.cancel()
        activeTranscriptionTask = nil

        if let cancelledRecordingURL = buddyDictationManager.cancelCurrentDictation() {
            deleteTemporaryRecordingFiles(for: cancelledRecordingURL)
        }

        voiceState = .idle
        hideOverlay()
    }

    private func handleFinishedRecording(_ recordingResult: BuddyRecordingResult) {
        pendingKeyboardShortcutStopTask?.cancel()
        pendingKeyboardShortcutStopTask = nil
        activeRecordingActivationMode = nil

        let selectedModelURL: URL

        do {
            selectedModelURL = try whisperModelManager.requireSelectedModelURL()
        } catch {
            lastTranscriptionErrorMessage = error.localizedDescription
            voiceState = .failed
            showOverlay()
            scheduleCompletionFeedbackDismissal()
            return
        }

        voiceState = .transcribing
        showOverlay()

        print("Clicky recorded \(String(format: "%.2f", recordingResult.durationSeconds))s to \(recordingResult.fileURL.path)")

        activeTranscriptionTask?.cancel()
        activeTranscriptionTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.deleteTemporaryRecordingFiles(for: recordingResult.fileURL)
            }

            do {
                let transcriptionResult = try await transcriptionProvider.transcribeAudio(
                    at: recordingResult.fileURL,
                    usingModelAt: selectedModelURL,
                    languageCode: selectedWhisperLanguageCode
                )
                guard !Task.isCancelled else { return }

                await MainActor.run {
                    self.copyTranscriptToClipboard(transcriptionResult.transcript)
                    self.autoPasteTranscriptIfRequested()
                    self.voiceState = .copiedToClipboard
                    self.activeTranscriptionTask = nil
                    self.scheduleCompletionFeedbackDismissal()
                }
            } catch {
                guard !Task.isCancelled else { return }

                await MainActor.run {
                    self.lastTranscriptionErrorMessage = error.localizedDescription
                    self.voiceState = .failed
                    self.activeTranscriptionTask = nil
                    self.scheduleCompletionFeedbackDismissal()
                    print("Clicky: transcription failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func copyTranscriptToClipboard(_ transcript: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(transcript, forType: .string)
    }

    private func autoPasteTranscriptIfRequested() {
        guard shouldAutoPaste else { return }

        ClipboardAutoPastePerformer.pasteClipboardIntoFocusedApp()
    }

    private func nextShortcutLanguageTarget(isFirstPressInShortcutHold: Bool) -> WhisperLanguageDefinition {
        let configuredLanguages = configuredTranscriptionLanguages
        guard !configuredLanguages.isEmpty else {
            return WhisperLanguageCatalog.automaticLanguage
        }

        if isFirstPressInShortcutHold,
           let previousTranscriptionLanguageCode,
           previousTranscriptionLanguageCode != selectedTranscriptionLanguageCode,
           let previousLanguageDefinition = configuredLanguages.first(where: { languageDefinition in
               languageDefinition.code == previousTranscriptionLanguageCode
           }) {
            return previousLanguageDefinition
        }

        let currentLanguageIndex = configuredLanguages.firstIndex { languageDefinition in
            languageDefinition.code == selectedTranscriptionLanguageCode
        } ?? 0
        let nextLanguageIndex = configuredLanguages.index(after: currentLanguageIndex)

        return configuredLanguages[nextLanguageIndex < configuredLanguages.endIndex ? nextLanguageIndex : 0]
    }

    private func updatePreviousLanguageBeforeSelecting(_ nextLanguageCode: String) {
        guard selectedTranscriptionLanguageCode != nextLanguageCode else { return }

        previousTranscriptionLanguageCode = selectedTranscriptionLanguageCode
    }

    private func showLanguageSwitchFeedback(for languageDefinition: WhisperLanguageDefinition) {
        languageSwitchFeedbackTask?.cancel()
        languageSwitchFeedbackText = languageDefinition.displayName
        showOverlay()

        languageSwitchFeedbackTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(Self.languageSwitchFeedbackDurationSeconds * 1_000_000_000)
            )
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard let self else { return }

                self.languageSwitchFeedbackTask = nil
                self.languageSwitchFeedbackText = nil

                if self.voiceState == .idle {
                    self.hideOverlay()
                }
            }
        }
    }

    private func deleteTemporaryRecordingFiles(for recordingFileURL: URL) {
        let transcriptFileURL = recordingFileURL
            .deletingPathExtension()
            .appendingPathExtension("txt")

        for temporaryFileURL in [recordingFileURL, transcriptFileURL] {
            do {
                if FileManager.default.fileExists(atPath: temporaryFileURL.path) {
                    try FileManager.default.removeItem(at: temporaryFileURL)
                }
            } catch {
                print("Clicky: failed to delete temporary recording file \(temporaryFileURL.path): \(error.localizedDescription)")
            }
        }
    }

    private func saveTranscriptionLanguagePreferences() {
        UserDefaults.standard.set(
            selectedTranscriptionLanguageCode,
            forKey: Self.selectedTranscriptionLanguageCodeKey
        )
        UserDefaults.standard.set(
            previousTranscriptionLanguageCode,
            forKey: Self.previousTranscriptionLanguageCodeKey
        )
        UserDefaults.standard.set(
            addedTranscriptionLanguageCodes,
            forKey: Self.addedTranscriptionLanguageCodesKey
        )
    }

    private func scheduleCompletionFeedbackDismissal() {
        completionFeedbackTask?.cancel()
        completionFeedbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.completionFeedbackDurationSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard let self else { return }

                self.voiceState = .idle
                self.completionFeedbackTask = nil
                self.hideOverlay()
            }
        }
    }
}
