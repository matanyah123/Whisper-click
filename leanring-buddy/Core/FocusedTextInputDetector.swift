//
//  ClipboardAutoPastePerformer.swift
//  leanring-buddy
//
//  Sends the copied transcript into the currently focused app when auto paste
//  is enabled.
//

import AppKit

enum ClipboardAutoPastePerformer {
    static func pasteClipboardIntoFocusedApp() {
        let commandDown = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 0x37,
            keyDown: true
        )
        let vDown = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 0x09,
            keyDown: true
        )
        let vUp = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 0x09,
            keyDown: false
        )
        let commandUp = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 0x37,
            keyDown: false
        )

        vDown?.flags = .maskCommand
        vUp?.flags = .maskCommand

        commandDown?.post(tap: .cghidEventTap)
        vDown?.post(tap: .cghidEventTap)
        vUp?.post(tap: .cghidEventTap)
        commandUp?.post(tap: .cghidEventTap)
    }
}
