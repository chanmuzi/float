import Testing
@testable import FloatingNotes

@Suite struct ReopenDecisionTests {
    @Test(arguments: [false, true])
    func hiddenNotesReturnInPlace(libraryVisible: Bool) {
        let decision = ReopenDecision(notesHidden: true, hasVisibleOrHiddenNotes: true,
                                      libraryVisible: libraryVisible, hasVisibleWindow: libraryVisible)
        #expect(decision.unhideNotes)
        #expect(decision.focus == (libraryVisible ? .library : .unchanged))
    }

    @Test func visibleNotesKeepClosedOrMinimizedLibraryAndVisibleLibraryComesForward() {
        for libraryVisible in [false, true] {
            let decision = ReopenDecision(notesHidden: false, hasVisibleOrHiddenNotes: true,
                                          libraryVisible: libraryVisible, hasVisibleWindow: true)
            #expect(!decision.unhideNotes)
            #expect(decision.focus == (libraryVisible ? .library : .previousNote))
        }
    }

    @Test(arguments: [false, true])
    func noNotesFallsBackOnlyWithoutAnotherVisibleWindow(hiddenMode: Bool) {
        for otherWindow in [false, true] {
            let decision = ReopenDecision(notesHidden: hiddenMode, hasVisibleOrHiddenNotes: false,
                                          libraryVisible: false, hasVisibleWindow: otherWindow)
            #expect(decision.unhideNotes == hiddenMode)
            #expect(decision.focus == (otherWindow ? .unchanged : .library))
        }
    }

    @Test func activationAfterReopenKeepsItsFocusUntilTheAppResigns() {
        var policy = ActivationFocusPolicy()
        policy.launchFinished(at: 0)
        policy.didResignActive()
        var helper = ActivationHistory()
        helper.activated(.accessory)
        policy.didHandleReopen()
        let activation = policy.decide(at: 10, history: helper)
        #expect(activation.reason == .reopen && activation.reused)
        policy.didResignActive()
        #expect(policy.decide(at: 20, history: helper).reason == .helperReturn)
    }

    @Test(arguments: [false, true])
    func launchPlacesLibraryAccordingToSuccessfullyRestoredNotes(wasOpen: Bool) {
        #expect(LaunchLibraryPlacement(restoredNotes: false, wasOpen: wasOpen) == .front)
        #expect(LaunchLibraryPlacement(restoredNotes: true, wasOpen: wasOpen) == (wasOpen ? .behindNotes : .closed))
    }
}
