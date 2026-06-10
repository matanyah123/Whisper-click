//
//  leanring_buddyApp.swift
//  leanring-buddy
//
//  Menu bar-only shell for Clicky. The app owns a status item, a floating
//  settings panel, a voice feedback overlay, and push-to-talk microphone capture.
//

import ServiceManagement
import SwiftUI

@main
struct leanring_buddyApp: App {
    @NSApplicationDelegateAdaptor(CompanionAppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class CompanionAppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarPanelManager: MenuBarPanelManager?
    private let companionManager = CompanionManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 0])

        menuBarPanelManager = MenuBarPanelManager(companionManager: companionManager)
        companionManager.start()

        if !companionManager.allPermissionsGranted {
            menuBarPanelManager?.showPanelOnLaunch()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if !self.companionManager.isReadyForTranscription {
                self.menuBarPanelManager?.showPanelOnLaunch()
            }
        }

        registerAsLoginItemIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        companionManager.stop()
    }

    private func registerAsLoginItemIfNeeded() {
        let loginItemService = SMAppService.mainApp
        guard loginItemService.status != .enabled else { return }

        do {
            try loginItemService.register()
        } catch {
            print("Clicky: failed to register as login item: \(error)")
        }
    }
}
