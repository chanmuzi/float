/// Dock 재열기와 명시 대상 없는 앱 전환은 같은 창 상태를 따른다.
struct ReopenDecision {
    enum Focus: String { case library, previousNote, unchanged }

    let unhideNotes: Bool
    let focus: Focus

    init(notesHidden: Bool, hasVisibleOrHiddenNotes: Bool, libraryVisible: Bool, hasVisibleWindow: Bool) {
        unhideNotes = notesHidden
        if libraryVisible {
            focus = .library
        } else if hasVisibleOrHiddenNotes {
            focus = notesHidden ? .unchanged : .previousNote
        } else if hasVisibleWindow {
            focus = .unchanged
        } else {
            focus = .library
        }
    }
}

enum LaunchLibraryPlacement {
    case front, behindNotes, closed

    init(restoredNotes: Bool, wasOpen: Bool) {
        if !restoredNotes { self = .front }
        else if wasOpen { self = .behindNotes }
        else { self = .closed }
    }
}
