import AppKit
import Testing
@testable import Editor

@MainActor @Suite struct LinkBoundaryTypingTests {
    @Test(arguments: [
        ("[문서|](u)", "[문서](u)글|"),
        ("[문서](u)|", "[문서](u)글|"),
        ("앞 [|문서](u)", "앞 글|[문서](u)"),
        ("[|문서](u)", "글|[문서](u)"),
        ("[문|서](u)", "[문글|서](u)"),
        ("**[가|](u)**", "**[가](u)글|**"),
        ("[**가|**](u)", "[**가**](u)글|"),
        ("[가|](u)[나](v)", "[가](u)글|[나](v)"),
    ])
    func typingAndUndo(pair: (String, String)) throws {
        let h = try EditorHarness.at(pair.0)
        h.type("글")
        #expect(h.marked == pair.1)
        h.undo()
        #expect(h.marked == pair.0)
        h.redo()
        #expect(h.marked == pair.1)
    }

    @Test(arguments: [false, true])
    func arrivingAtLabelEnd(usingEnd: Bool) throws {
        let h = try EditorHarness.at("[문|서](u)")
        h.press(usingEnd ? NSResponder.end : NSResponder.right)
        h.type("글")
        #expect(h.marked == "[문서](u)글|")
    }

    @Test(arguments: [
        ("[문서|](u)", "[문서](u) |", "[문서](u) 다음|"),
        ("**[문서|](u)**", "**[문서](u)** |", "**[문서](u) 다음|**"),
        ("[**문서|**](u)", "[**문서**](u) |", "[**문서**](u) 다음|"),
    ])
    func spaceThenText(pair: (String, String, String)) throws {
        let h = try EditorHarness.at(pair.0)
        h.type(" ")
        #expect(h.marked == pair.1)
        h.type("다음")
        #expect(h.marked == pair.2)
    }

    @Test(arguments: [
        ("[문서|](u)", "[문서](u)한|"),
        ("[**문서|**](u)", "[**문서**](u)한|"),
        ("**[문서|](u)**", "**[문서](u)한|**"),
        ("[문|서](u)", "[문한|서](u)"),
    ])
    func compositionAtBoundaryIsOneEdit(pair: (String, String)) throws {
        let (before, after) = pair
        let h = try EditorHarness.at(before)
        h.mark("ㅎ")
        h.mark("하")
        h.commit("한")
        #expect(h.marked == after)
        h.undo()
        #expect(h.marked == before)
        h.redo()
        #expect(h.marked == after)
    }

    @Test(arguments: [
        ("[문서|](u)", "[참고](v)", "[문서](u)[참고](v)|"),
        ("[문서|](u)뒤", "하나\n둘", "[문서](u)하나\n둘|뒤"),
        ("[문|서](u)", "[참고](v)", "[문참고|서](u)"),
        ("|문서|", "https://a.b", "[문서|](https://a.b)"),
        ("[|문서|](u)", "https://a.b", "[https://a.b|](u)"),
    ])
    func pasteAndUndo(pair: (String, String, String)) throws {
        let (before, pasted, after) = pair
        let h = try EditorHarness.at(before)
        h.step { h.controller.pasteSource(pasted) }
        #expect(h.marked == after)
        h.undo()
        #expect(h.marked == before)
        h.redo()
        #expect(h.marked == after)
    }

    @Test func returnAfterLinkRemovesFollowingSpace() throws {
        let before = "[문서|](u) 다음"
        let after = "[문서](u)\n|다음"
        let h = try EditorHarness.at(before)
        h.press(NSResponder.newline)
        #expect(h.marked == after)
        h.undo()
        #expect(h.marked == before)
        h.redo()
        #expect(h.marked == after)
    }

    @Test func hitTestingJustAfterLabelTypesOutside() throws {
        let h = try EditorHarness.at("|앞 [문서](https://a.b) 뒤")
        let label = (h.editor.text as NSString).range(of: "문서")
        let rect = try #require(h.controller.segmentRects(for: label).last)
        let point = CGPoint(x: rect.maxX + 1, y: rect.midY)
        #expect(!h.controller.handleMouseDown(at: point))
        h.caret(at: h.view.characterIndexForInsertion(at: point))
        h.type("글")
        #expect(h.marked == "앞 [문서](https://a.b)글| 뒤")
    }

    @Test func deleteAndBracketStillEditLabel() throws {
        let h = try EditorHarness.at("[문서|](u)")
        h.press(NSResponder.backspace)
        #expect(h.editor.text == "[문](u)")
        let inside = try EditorHarness.at("[문|서](u)")
        inside.type("]")
        #expect(inside.marked == "[문\\]|서](u)")
    }
}
