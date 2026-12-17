import AppKit
import Testing
@testable import Editor

/// 편집기가 입력기를 거치지 않고 조합을 끝낼 때 입력기에도 알리는지 본다.
///
/// 알리지 않으면 입력 문맥이 조합 중이라고 믿는 채로 남는다. 텍스트 뷰는 마우스 누름을 입력기에 먼저 넘기는데,
/// 그 상태의 입력기는 누름을 모두 가져가서 본문을 눌러도 커서가 옮겨지지 않고 두 번 눌러도 단어가 선택되지 않았다
/// (한글 조합 중 ⌘Z 뒤에 재현).
@MainActor @Suite(.serialized) struct CompositionInputContextTests {
    /// 받은 알림만 센다.
    private nonisolated final class RecordingInputContext: NSTextInputContext, @unchecked Sendable {
        private(set) var discards = 0
        override func discardMarkedText() { discards += 1 }
    }

    private func composing(_ text: String, at caret: Int) throws -> (EditorHarness, RecordingInputContext) {
        let h = try EditorHarness(text)
        let context = RecordingInputContext(client: h.view)
        h.editor.controller.textView.inputContextOverride = context
        h.caret(at: caret)
        h.mark("ㅇ")
        #expect(h.view.hasMarkedText())
        return (h, context)
    }

    @Test func undoWhileComposingTellsTheInputMethod() throws {
        let (h, context) = try composing("처음", at: 2)
        h.undo()
        #expect(!h.view.hasMarkedText())
        #expect(context.discards == 1)
    }

    @Test func assigningTextWhileComposingTellsTheInputMethod() throws {
        let (h, context) = try composing("처음", at: 2)
        h.editor.text = "새 글"
        #expect(!h.view.hasMarkedText())
        #expect(context.discards == 1)
    }

    @Test func outsideChangeOverTheCompositionTellsTheInputMethod() throws {
        let (h, context) = try composing("처음", at: 2)
        h.editor.applyOutsideChange(to: "처음x")
        #expect(!h.view.hasMarkedText())
        #expect(context.discards == 1)
    }

    @Test func boldWhileComposingTellsTheInputMethod() throws {
        let (h, context) = try composing("처음", at: 2)
        h.editor.perform(.bold)
        #expect(!h.view.hasMarkedText())
        #expect(context.discards == 1)
    }

    /// 조합이 없으면 입력기에 알릴 것이 없다.
    @Test func undoWithoutCompositionLeavesTheInputMethodAlone() throws {
        let h = try EditorHarness("처음")
        let context = RecordingInputContext(client: h.view)
        h.editor.controller.textView.inputContextOverride = context
        h.caret(at: 2)
        h.view.insertText("글", replacementRange: h.view.selectedRange())
        h.undo()
        #expect(context.discards == 0)
    }
}
