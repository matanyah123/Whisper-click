//
//  BuddyDictationManager.swift
//  leanring-buddy
//
//  Push-to-talk microphone capture for the extracted UI shell. This records
//  audio while the shortcut is held, updates waveform power, and returns a
//  local audio file when released. No transcription or backend call happens.
//

import AppKit
import AVFoundation
import Combine
import Foundation

enum BuddyPushToTalkShortcut {
    enum ActivationMode {
        case pushToTalk
        case toggle
    }

    enum ShortcutTransition {
        case none
        case pressed(ActivationMode)
        case released
        case cancel
        case languageSwitch(isFirstPressInShortcutHold: Bool)
    }

    private enum ShortcutEventType {
        case flagsChanged
        case keyDown
        case keyUp
    }

    static let pushToTalkDisplayText = "ctrl + option"
    static let pushToTalkTooltipText = "push to talk (\(pushToTalkDisplayText))"

    static func shortcutTransition(
        for eventType: CGEventType,
        keyCode: UInt16,
        modifierFlagsRawValue: UInt64,
        wasShortcutPreviouslyPressed: Bool
    ) -> ShortcutTransition {
        guard let shortcutEventType = shortcutEventType(for: eventType) else { return .none }

        return shortcutTransition(
            for: shortcutEventType,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(modifierFlagsRawValue))
                .intersection(.deviceIndependentFlagsMask),
            wasShortcutPreviouslyPressed: wasShortcutPreviouslyPressed
        )
    }

    private static func shortcutEventType(for eventType: CGEventType) -> ShortcutEventType? {
        switch eventType {
        case .flagsChanged:
            return .flagsChanged
        case .keyDown:
            return .keyDown
        case .keyUp:
            return .keyUp
        default:
            return nil
        }
    }

    private static func shortcutTransition(
        for shortcutEventType: ShortcutEventType,
        modifierFlags: NSEvent.ModifierFlags,
        wasShortcutPreviouslyPressed: Bool
    ) -> ShortcutTransition {
        guard shortcutEventType == .flagsChanged else { return .none }

        let isShortcutCurrentlyPressed = modifierFlags == [.control, .option]

        if isShortcutCurrentlyPressed && !wasShortcutPreviouslyPressed {
            return .pressed(.pushToTalk)
        }

        if !isShortcutCurrentlyPressed && wasShortcutPreviouslyPressed {
            return .released
        }

        return .none
    }
}

struct BuddyRecordingResult {
    let fileURL: URL
    let durationSeconds: TimeInterval
}

@MainActor
final class BuddyDictationManager: NSObject, ObservableObject {
    private static let recordedAudioPowerHistoryLength = 44
    private static let recordedAudioPowerHistoryBaselineLevel: CGFloat = 0.02
    private static let recordedAudioPowerHistorySampleIntervalSeconds: TimeInterval = 0.07

    @Published private(set) var isRecordingFromKeyboardShortcut = false
    @Published private(set) var isPreparingToRecord = false
    @Published private(set) var currentAudioPowerLevel: CGFloat = 0
    @Published private(set) var recordedAudioPowerHistory = Array(
        repeating: BuddyDictationManager.recordedAudioPowerHistoryBaselineLevel,
        count: BuddyDictationManager.recordedAudioPowerHistoryLength
    )
    @Published var lastErrorMessage: String?

    var isDictationInProgress: Bool {
        isPreparingToRecord || isRecordingFromKeyboardShortcut
    }

    private var audioEngine = AVAudioEngine()
    private var audioEngineConfigChangeObserver: NSObjectProtocol?
    private var activeRecordingFile: AVAudioFile?
    private var activeRecordingStartedAt: Date?
    private var activeRecordingURL: URL?
    private var pendingStartRequestIdentifier = UUID()
    private var lastRecordedAudioPowerSampleDate = Date.distantPast
    private var onRecordingFinished: ((BuddyRecordingResult) -> Void)?

    func startPushToTalkFromKeyboardShortcut(
        onRecordingFinished: @escaping (BuddyRecordingResult) -> Void
    ) async {
        guard !isDictationInProgress else { return }

        let startRequestIdentifier = UUID()
        pendingStartRequestIdentifier = startRequestIdentifier
        self.onRecordingFinished = onRecordingFinished
        lastErrorMessage = nil
        isPreparingToRecord = true

        guard await requestMicrophonePermissionIfNeeded() else {
            isPreparingToRecord = false
            lastErrorMessage = "microphone permission is required for push to talk."
            return
        }

        guard !Task.isCancelled, pendingStartRequestIdentifier == startRequestIdentifier else {
            isPreparingToRecord = false
            return
        }

        do {
            try startRecordingAudio()
            activeRecordingStartedAt = Date()
            isPreparingToRecord = false
            isRecordingFromKeyboardShortcut = true
        } catch {
            isPreparingToRecord = false
            lastErrorMessage = "couldn't start recording. try again."
            print("Clicky: failed to start recording: \(error)")
            resetRecordingState()
        }
    }

    func stopPushToTalkFromKeyboardShortcut() {
        pendingStartRequestIdentifier = UUID()

        guard isRecordingFromKeyboardShortcut || isPreparingToRecord else {
            isPreparingToRecord = false
            return
        }

        let recordingURL = activeRecordingURL
        let recordingStartedAt = activeRecordingStartedAt
        let recordingFinished = onRecordingFinished

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        activeRecordingFile = nil

        resetRecordingState()

        guard let recordingURL, let recordingStartedAt else { return }

        let recordingResult = BuddyRecordingResult(
            fileURL: recordingURL,
            durationSeconds: Date().timeIntervalSince(recordingStartedAt)
        )
        recordingFinished?(recordingResult)
    }

    @discardableResult
    func cancelCurrentDictation() -> URL? {
        pendingStartRequestIdentifier = UUID()
        let cancelledRecordingURL = activeRecordingURL

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        activeRecordingFile = nil

        resetRecordingState()

        return cancelledRecordingURL
    }

    private func startRecordingAudio() throws {
        activeRecordingFile = nil
        activeRecordingURL = nil

        // Register the config-change observer once, on first use.
        if audioEngineConfigChangeObserver == nil {
            registerAudioEngineConfigChangeObserver()
        }

        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        let recordingURL = makeRecordingURL()
        let recordingFile = try AVAudioFile(
            forWriting: recordingURL,
            settings: waveFileSettings(for: inputFormat)
        )

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] audioBuffer, _ in
            do {
                try recordingFile.write(from: audioBuffer)
            } catch {
                print("Clicky: failed to write recording buffer: \(error)")
            }

            self?.updateAudioPowerLevel(from: audioBuffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        activeRecordingFile = recordingFile
        activeRecordingURL = recordingURL
        lastRecordedAudioPowerSampleDate = .distantPast
    }

    private func registerAudioEngineConfigChangeObserver() {
        audioEngineConfigChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            guard let self, !self.isDictationInProgress else { return }
            // The engine must be rebuilt after a hardware config change; the old
            // instance is in an undefined state and will crash on next start().
            self.rebuildAudioEngine()
        }
    }

    private func rebuildAudioEngine() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)

        if let observer = audioEngineConfigChangeObserver {
            NotificationCenter.default.removeObserver(observer)
            audioEngineConfigChangeObserver = nil
        }

        audioEngine = AVAudioEngine()
        registerAudioEngineConfigChangeObserver()
    }

    private func makeRecordingURL() -> URL {
        let fileName = "clicky-recording-\(UUID().uuidString).wav"
        return FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
    }

    private func waveFileSettings(for inputFormat: AVAudioFormat) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: inputFormat.sampleRate,
            AVNumberOfChannelsKey: Int(inputFormat.channelCount),
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
    }

    private func resetRecordingState() {
        activeRecordingStartedAt = nil
        activeRecordingURL = nil
        onRecordingFinished = nil
        isPreparingToRecord = false
        isRecordingFromKeyboardShortcut = false
        currentAudioPowerLevel = 0
        recordedAudioPowerHistory = Array(
            repeating: Self.recordedAudioPowerHistoryBaselineLevel,
            count: Self.recordedAudioPowerHistoryLength
        )
        lastRecordedAudioPowerSampleDate = .distantPast
    }

    private func requestMicrophonePermissionIfNeeded() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { isGranted in
                    continuation.resume(returning: isGranted)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func updateAudioPowerLevel(from audioBuffer: AVAudioPCMBuffer) {
        guard let channelData = audioBuffer.floatChannelData else { return }

        let channelSamples = channelData[0]
        let frameCount = Int(audioBuffer.frameLength)
        guard frameCount > 0 else { return }

        var summedSquares: Float = 0
        for sampleIndex in 0..<frameCount {
            let sample = channelSamples[sampleIndex]
            summedSquares += sample * sample
        }

        let rootMeanSquare = sqrt(summedSquares / Float(frameCount))
        let boostedLevel = min(max(rootMeanSquare * 10.2, 0), 1)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            let smoothedAudioPowerLevel = max(
                CGFloat(boostedLevel),
                self.currentAudioPowerLevel * 0.72
            )
            self.currentAudioPowerLevel = smoothedAudioPowerLevel

            let now = Date()
            if now.timeIntervalSince(self.lastRecordedAudioPowerSampleDate)
                >= Self.recordedAudioPowerHistorySampleIntervalSeconds {
                self.lastRecordedAudioPowerSampleDate = now
                self.appendRecordedAudioPowerSample(
                    max(CGFloat(boostedLevel), Self.recordedAudioPowerHistoryBaselineLevel)
                )
            }
        }
    }

    private func appendRecordedAudioPowerSample(_ audioPowerSample: CGFloat) {
        var updatedRecordedAudioPowerHistory = recordedAudioPowerHistory
        updatedRecordedAudioPowerHistory.append(audioPowerSample)

        if updatedRecordedAudioPowerHistory.count > Self.recordedAudioPowerHistoryLength {
            updatedRecordedAudioPowerHistory.removeFirst(
                updatedRecordedAudioPowerHistory.count - Self.recordedAudioPowerHistoryLength
            )
        }

        recordedAudioPowerHistory = updatedRecordedAudioPowerHistory
    }
}
