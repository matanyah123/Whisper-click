//
//  WindowPositionManager.swift
//  leanring-buddy
//
//  Permission helpers for the extracted Clicky shell.
//

import AppKit
import ApplicationServices

enum PermissionRequestPresentationDestination: Equatable {
    case alreadyGranted
    case systemPrompt
    case systemSettings
}

@MainActor
enum WindowPositionManager {
    private static var hasAttemptedAccessibilitySystemPromptDuringCurrentLaunch = false

    static func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPermission() -> PermissionRequestPresentationDestination {
        if hasAccessibilityPermission() {
            return .alreadyGranted
        }

        if hasAttemptedAccessibilitySystemPromptDuringCurrentLaunch {
            openAccessibilitySettings()
            return .systemSettings
        }

        hasAttemptedAccessibilitySystemPromptDuringCurrentLaunch = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        return .systemPrompt
    }

    static func openAccessibilitySettings() {
        guard let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(settingsURL)
    }
}
