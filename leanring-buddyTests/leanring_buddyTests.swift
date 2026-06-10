//
//  leanring_buddyTests.swift
//  leanring-buddyTests
//

import Testing
@testable import leanring_buddy

struct leanring_buddyTests {
    @Test func extractedShellHasNoTranscriptionBackend() async throws {
        #expect(BuddyTranscriptionBackend.displayName == "None")
    }

    @Test func pushToTalkDisplayTextMatchesCurrentShortcut() async throws {
        #expect(BuddyPushToTalkShortcut.pushToTalkDisplayText == "ctrl + option")
    }
}
