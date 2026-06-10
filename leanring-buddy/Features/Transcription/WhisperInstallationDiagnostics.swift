//
//  WhisperInstallationDiagnostics.swift
//  leanring-buddy
//
//  Startup readiness checks for local transcription.
//

import AVFoundation
import Foundation
import Combine

enum WhisperDiagnosticItemIdentifier: String, CaseIterable, Identifiable {
    case microphonePermission
    case accessibilityPermission
    case whisperEngine
    case selectedModel

    var id: String {
        rawValue
    }
}

enum WhisperDiagnosticItemState: Equatable {
    case passed
    case failed
    case checking
}

struct WhisperDiagnosticItem: Identifiable, Equatable {
    let identifier: WhisperDiagnosticItemIdentifier
    let title: String
    let detail: String
    let state: WhisperDiagnosticItemState

    var id: WhisperDiagnosticItemIdentifier {
        identifier
    }
}

struct WhisperDiagnosticsSnapshot: Equatable {
    let items: [WhisperDiagnosticItem]

    var isReadyForTranscription: Bool {
        items.allSatisfy { diagnosticItem in
            diagnosticItem.state == .passed
        }
    }
}

enum WhisperRuntimeLocator {
    static func bundledWhisperExecutableURL() -> URL? {
        if let executableURL = Bundle.main.url(
            forResource: "whisper-cli",
            withExtension: nil,
            subdirectory: "Whisper"
        ) {
            return executableURL
        }

        return Bundle.main.url(
            forResource: "whisper-cli",
            withExtension: nil
        )
    }

    static func isBundledWhisperExecutableReady() -> Bool {
        guard let executableURL = bundledWhisperExecutableURL() else { return false }

        return FileManager.default.isExecutableFile(atPath: executableURL.path)
    }

    static func canLaunchBundledWhisperExecutable() async -> Bool {
        guard let executableURL = bundledWhisperExecutableURL() else { return false }
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else { return false }

        return await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = executableURL
            process.arguments = ["--help"]
            process.standardOutput = Pipe()
            process.standardError = Pipe()

            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus == 0
            } catch {
                return false
            }
        }.value
    }
}

@MainActor
final class WhisperInstallationDiagnostics: ObservableObject {
    @Published private(set) var snapshot = WhisperDiagnosticsSnapshot(items: [])
    @Published private(set) var isChecking = false

    func refresh(
        hasAccessibilityPermission: Bool,
        modelManager: WhisperModelManager
    ) async {
        isChecking = true

        await modelManager.verifyInstalledModels()

        let canLaunchWhisperExecutable = await WhisperRuntimeLocator.canLaunchBundledWhisperExecutable()

        snapshot = WhisperDiagnosticsSnapshot(
            items: [
                microphonePermissionItem,
                accessibilityPermissionItem(hasAccessibilityPermission: hasAccessibilityPermission),
                whisperEngineItem(canLaunchWhisperExecutable: canLaunchWhisperExecutable),
                selectedModelItem(modelManager: modelManager)
            ]
        )

        isChecking = false
    }

    func markChecking() {
        snapshot = WhisperDiagnosticsSnapshot(
            items: [
                WhisperDiagnosticItem(
                    identifier: .microphonePermission,
                    title: "Microphone",
                    detail: "Checking microphone permission",
                    state: .checking
                ),
                WhisperDiagnosticItem(
                    identifier: .accessibilityPermission,
                    title: "Keyboard shortcut",
                    detail: "Checking Accessibility permission",
                    state: .checking
                ),
                WhisperDiagnosticItem(
                    identifier: .whisperEngine,
                    title: "Whisper engine",
                    detail: "Checking bundled whisper-cli",
                    state: .checking
                ),
                WhisperDiagnosticItem(
                    identifier: .selectedModel,
                    title: "Transcription model",
                    detail: "Checking selected model",
                    state: .checking
                )
            ]
        )
    }

    private var microphonePermissionItem: WhisperDiagnosticItem {
        let hasMicrophonePermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

        return WhisperDiagnosticItem(
            identifier: .microphonePermission,
            title: "Microphone",
            detail: hasMicrophonePermission
                ? "Allowed to capture push-to-talk audio"
                : "Required to record your voice locally",
            state: hasMicrophonePermission ? .passed : .failed
        )
    }

    private func accessibilityPermissionItem(hasAccessibilityPermission: Bool) -> WhisperDiagnosticItem {
        WhisperDiagnosticItem(
            identifier: .accessibilityPermission,
            title: "Keyboard shortcut",
            detail: hasAccessibilityPermission
                ? "Allowed to listen for ctrl + option"
                : "Required for the global ctrl + option shortcut",
            state: hasAccessibilityPermission ? .passed : .failed
        )
    }

    private func whisperEngineItem(canLaunchWhisperExecutable: Bool) -> WhisperDiagnosticItem {
        WhisperDiagnosticItem(
            identifier: .whisperEngine,
            title: "Whisper engine",
            detail: canLaunchWhisperExecutable
                ? "Bundled whisper-cli launches correctly"
                : "Add a signed whisper-cli executable to Resources/Whisper",
            state: canLaunchWhisperExecutable ? .passed : .failed
        )
    }

    private func selectedModelItem(modelManager: WhisperModelManager) -> WhisperDiagnosticItem {
        let selectedModelDefinition = modelManager.selectedModelDefinition

        if modelManager.isSelectedModelVerified {
            return WhisperDiagnosticItem(
                identifier: .selectedModel,
                title: "Transcription model",
                detail: "\(selectedModelDefinition.displayName) is installed and verified",
                state: .passed
            )
        }

        if modelManager.isSelectedModelInstalled {
            return WhisperDiagnosticItem(
                identifier: .selectedModel,
                title: "Transcription model",
                detail: "\(selectedModelDefinition.displayName) is installed but did not verify",
                state: .failed
            )
        }

        return WhisperDiagnosticItem(
            identifier: .selectedModel,
            title: "Transcription model",
            detail: "\(selectedModelDefinition.displayName) needs to be installed or bundled",
            state: .failed
        )
    }
}
