//
//  GlobalPushToTalkShortcutMonitor.swift
//  leanring-buddy
//
//  Captures push-to-talk keyboard shortcuts while makesomething is running in the
//  background. Uses a listen-only CGEvent tap so modifier-only shortcuts like
//  ctrl + option behave more like a real system-wide voice tool.
//

import AppKit
import Combine
import CoreGraphics
import Foundation

final class GlobalPushToTalkShortcutMonitor: ObservableObject {
    let shortcutTransitionPublisher = PassthroughSubject<BuddyPushToTalkShortcut.ShortcutTransition, Never>()

    private static let exactShortcutValidationGraceDurationSeconds: TimeInterval = 0.5
    private static let tabKeyCode: UInt16 = 48
    private static let escapeKeyCode: UInt16 = 53

    private var globalEventTap: CFMachPort?
    private var globalEventTapRunLoopSource: CFRunLoopSource?
    private var pendingShortcutValidationWorkItem: DispatchWorkItem?
    private var isWaitingForExactShortcutValidation = false
    private var didReleaseShortcutDuringValidation = false
    private var isLanguageSwitchShortcutHoldActive = false
    private var pressedNonModifierKeyCodes: Set<UInt16> = []
    private var wakeObserver: NSObjectProtocol?
    /// Mutated exclusively from the CGEvent tap callback, which runs on
    /// `CFRunLoopGetMain()` and therefore always executes on the main thread.
    /// Published so the overlay can hide immediately on key release without
    /// waiting for the async dictation state pipeline to catch up.
    @Published private(set) var isShortcutCurrentlyPressed = false

    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        stop()
    }

    func start() {
        // If the event tap is already running, don't restart it.
        // Restarting resets isShortcutCurrentlyPressed, which would kill
        // the waveform overlay mid-press when the permission poller calls
        // refreshAllPermissions → start() every few seconds.
        guard globalEventTap == nil else { return }

        // Restart the tap after system wake — macOS invalidates event taps
        // during sleep so the tap must be recreated to restore shortcut detection.
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.restartAfterWake()
            }
        }

        let monitoredEventTypes: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        let eventMask = monitoredEventTypes.reduce(CGEventMask(0)) { currentMask, eventType in
            currentMask | (CGEventMask(1) << eventType.rawValue)
        }

        let eventTapCallback: CGEventTapCallBack = { _, eventType, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }

            let globalPushToTalkShortcutMonitor = Unmanaged<GlobalPushToTalkShortcutMonitor>
                .fromOpaque(userInfo)
                .takeUnretainedValue()

            return globalPushToTalkShortcutMonitor.handleGlobalEventTap(
                eventType: eventType,
                event: event
            )
        }

        guard let globalEventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            print("⚠️ Global push-to-talk: couldn't create CGEvent tap")
            return
        }

        guard let globalEventTapRunLoopSource = CFMachPortCreateRunLoopSource(
            kCFAllocatorDefault,
            globalEventTap,
            0
        ) else {
            CFMachPortInvalidate(globalEventTap)
            print("⚠️ Global push-to-talk: couldn't create event tap run loop source")
            return
        }

        self.globalEventTap = globalEventTap
        self.globalEventTapRunLoopSource = globalEventTapRunLoopSource

        CFRunLoopAddSource(CFRunLoopGetMain(), globalEventTapRunLoopSource, .commonModes)
        CGEvent.tapEnable(tap: globalEventTap, enable: true)
    }

    func stop() {
        pendingShortcutValidationWorkItem?.cancel()
        pendingShortcutValidationWorkItem = nil
        isWaitingForExactShortcutValidation = false
        didReleaseShortcutDuringValidation = false
        isLanguageSwitchShortcutHoldActive = false
        pressedNonModifierKeyCodes.removeAll()
        isShortcutCurrentlyPressed = false

        tearDownEventTap()
    }

    private func restartAfterWake() {
        // The system may have invalidated the tap during sleep.
        // Tear it down unconditionally so start() recreates it cleanly.
        tearDownEventTap()
        isShortcutCurrentlyPressed = false
        pressedNonModifierKeyCodes.removeAll()
        isWaitingForExactShortcutValidation = false
        didReleaseShortcutDuringValidation = false
        isLanguageSwitchShortcutHoldActive = false
        pendingShortcutValidationWorkItem?.cancel()
        pendingShortcutValidationWorkItem = nil
        start()
    }

    private func tearDownEventTap() {
        if let globalEventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), globalEventTapRunLoopSource, .commonModes)
            self.globalEventTapRunLoopSource = nil
        }

        if let globalEventTap {
            CFMachPortInvalidate(globalEventTap)
            self.globalEventTap = nil
        }
    }

    private func handleGlobalEventTap(
        eventType: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if eventType == .tapDisabledByTimeout || eventType == .tapDisabledByUserInput {
            if let globalEventTap {
                CGEvent.tapEnable(tap: globalEventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let eventKeyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let shortcutTransition = handleShortcutEvent(
            eventType: eventType,
            keyCode: eventKeyCode,
            modifierFlagsRawValue: event.flags.rawValue,
            isAutoRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        )

        switch shortcutTransition {
        case .none:
            break
        case .pressed:
            isShortcutCurrentlyPressed = true
            shortcutTransitionPublisher.send(shortcutTransition)
        case .released:
            isShortcutCurrentlyPressed = false
            shortcutTransitionPublisher.send(.released)
        case .cancel:
            isShortcutCurrentlyPressed = false
            shortcutTransitionPublisher.send(.cancel)
        case .languageSwitch:
            shortcutTransitionPublisher.send(shortcutTransition)
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleShortcutEvent(
        eventType: CGEventType,
        keyCode: UInt16,
        modifierFlagsRawValue: UInt64,
        isAutoRepeat: Bool
    ) -> BuddyPushToTalkShortcut.ShortcutTransition {
        guard let shortcutEventType = ShortcutEventType(eventType: eventType) else { return .none }

        let modifierFlags = NSEvent.ModifierFlags(rawValue: UInt(modifierFlagsRawValue))
            .intersection(.deviceIndependentFlagsMask)

        switch shortcutEventType {
        case .flagsChanged:
            return handleFlagsChanged(modifierFlags: modifierFlags)
        case .keyDown:
            if shouldHandleCancelShortcut(
                keyCode: keyCode,
                modifierFlags: modifierFlags,
                isAutoRepeat: isAutoRepeat
            ) {
                pressedNonModifierKeyCodes.insert(keyCode)
                cancelPendingShortcutValidationIfNeeded()
                isLanguageSwitchShortcutHoldActive = false
                return .cancel
            }

            if shouldHandleLanguageSwitch(
                keyCode: keyCode,
                modifierFlags: modifierFlags,
                isAutoRepeat: isAutoRepeat
            ) {
                let isFirstPressInShortcutHold = !isLanguageSwitchShortcutHoldActive
                isLanguageSwitchShortcutHoldActive = true
                cancelPendingShortcutValidationIfNeeded()
                return .languageSwitch(isFirstPressInShortcutHold: isFirstPressInShortcutHold)
            }

            pressedNonModifierKeyCodes.insert(keyCode)
            cancelPendingShortcutValidationIfNeeded()
            return .none
        case .keyUp:
            pressedNonModifierKeyCodes.remove(keyCode)
            return .none
        }
    }

    private func handleFlagsChanged(
        modifierFlags: NSEvent.ModifierFlags
    ) -> BuddyPushToTalkShortcut.ShortcutTransition {
        let isExactShortcutPressed = modifierFlags == [.control, .option]
        let areRequiredShortcutKeysStillPressed = modifierFlags.contains([.control, .option])

        if !areRequiredShortcutKeysStillPressed {
            isLanguageSwitchShortcutHoldActive = false
        }

        if isExactShortcutPressed {
            guard pressedNonModifierKeyCodes.isEmpty else { return .none }
            guard !isShortcutCurrentlyPressed && !isWaitingForExactShortcutValidation else { return .none }

            startExactShortcutValidation()
            return .none
        }

        if isWaitingForExactShortcutValidation {
            if modifierFlags.isSubset(of: [.control, .option]) {
                didReleaseShortcutDuringValidation = true
            } else {
                cancelPendingShortcutValidationIfNeeded()
            }

            return .none
        }

        if isShortcutCurrentlyPressed {
            return areRequiredShortcutKeysStillPressed ? .none : .released
        }

        return .none
    }

    private func shouldHandleLanguageSwitch(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isAutoRepeat: Bool
    ) -> Bool {
        guard keyCode == Self.tabKeyCode else { return false }
        guard modifierFlags == [.control, .option] else { return false }
        return !isAutoRepeat
    }

    private func shouldHandleCancelShortcut(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isAutoRepeat: Bool
    ) -> Bool {
        guard keyCode == Self.escapeKeyCode else { return false }
        guard modifierFlags == [.control, .option] else { return false }
        return !isAutoRepeat
    }

    private func startExactShortcutValidation() {
        pendingShortcutValidationWorkItem?.cancel()
        isWaitingForExactShortcutValidation = true
        didReleaseShortcutDuringValidation = false

        let pendingShortcutValidationWorkItem = DispatchWorkItem { [weak self] in
            guard let self else { return }

            self.pendingShortcutValidationWorkItem = nil
            self.isWaitingForExactShortcutValidation = false

            let activationMode: BuddyPushToTalkShortcut.ActivationMode = self.didReleaseShortcutDuringValidation
                ? .toggle
                : .pushToTalk

            self.didReleaseShortcutDuringValidation = false
            self.isShortcutCurrentlyPressed = activationMode == .pushToTalk
            self.shortcutTransitionPublisher.send(.pressed(activationMode))
        }

        self.pendingShortcutValidationWorkItem = pendingShortcutValidationWorkItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.exactShortcutValidationGraceDurationSeconds,
            execute: pendingShortcutValidationWorkItem
        )
    }

    private func cancelPendingShortcutValidationIfNeeded() {
        pendingShortcutValidationWorkItem?.cancel()
        pendingShortcutValidationWorkItem = nil
        isWaitingForExactShortcutValidation = false
        didReleaseShortcutDuringValidation = false
    }
}

private enum ShortcutEventType {
    case flagsChanged
    case keyDown
    case keyUp

    init?(eventType: CGEventType) {
        switch eventType {
        case .flagsChanged:
            self = .flagsChanged
        case .keyDown:
            self = .keyDown
        case .keyUp:
            self = .keyUp
        default:
            return nil
        }
    }
}
