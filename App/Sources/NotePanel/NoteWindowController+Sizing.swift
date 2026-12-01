import AppKit

/// 고정 높이는 본문에서 스크롤하고 글에 맞춤은 위쪽 끝에서 아래로 자란다.
/// 직접 정한 높이는 두 모드 모두 화면 표시 영역까지 쓸 수 있다.
extension NoteWindowController: NSWindowDelegate {
    func applySizeLimits() {
        let policy = environment.sizePolicy
        isSettingHeight = true
        defer { isSettingHeight = false }
        panel.contentMinSize = NSSize(width: policy.minWidth, height: policy.minHeight)
        panel.contentMaxSize = NSSize(width: policy.maxWidth, height: .greatestFiniteMagnitude)
    }

    func heightModeDidChange() {
        if let start = sizeResetStart {
            finishSizeReset(from: start)
            cancelHeightAnimation()
        }
        if environment.options().heightMode == .fixed, manualHeight == nil {
            rememberHeight(panel.frame.height)
        }
        applyContentHeight(animated: false)
    }

    private func rememberHeight(_ height: CGFloat) {
        manualHeight = height
        environment.recorder.recordHeight(noteID, height: height)
    }

    var canResetSize: Bool {
        sizeResetStart == nil && (manualHeight != nil || panel.frame.width != environment.sizePolicy.defaultWidth)
    }

    func resetSize() {
        guard canResetSize else { return }
        cancelHeightAnimation()
        manualHeight = nil
        defaultFixedHeight = environment.sizePolicy.defaultHeight
        let start = panel.frame
        let target = defaultFrame(anchoredAt: start)
        // 전환 도중 창을 닫거나 앱을 종료해도 복원할 너비와 높이 정책은 이미 정해졌다.
        environment.recorder.recordDefaultSize(noteID, frame: target)
        sizeResetStart = start
        let transition = HeightTransition(from: start.height, to: target.height,
            duration: environment.style.transitionDuration, curve: environment.theme.motion.curve)
        if isShown, panel.isVisible, start != target, transition.duration > 0 {
            startHeightAnimation(transition)
        } else {
            finishSizeReset(from: start)
        }
        updateBodyScroller()
    }

    private func defaultFrame(anchoredAt start: CGRect) -> CGRect {
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        let screenHeight = visible?.height ?? .greatestFiniteMagnitude
        let policy = environment.sizePolicy
        let height = environment.options().heightMode == .fixed
            ? policy.manualHeight(defaultFixedHeight, screenHeight: screenHeight)
            : policy.windowHeight(contentHeight: contentHeight, screenHeight: screenHeight,
                                  roomBelowTop: visible.map { start.maxY - $0.minY } ?? .greatestFiniteMagnitude)
        let frame = CGRect(x: start.minX, y: start.maxY - height, width: policy.defaultWidth, height: height)
        return visible.map { environment.placement.clamped(frame, to: $0) } ?? frame
    }

    private func finishSizeReset(from start: CGRect) {
        setSizingFrame(defaultFrame(anchoredAt: start))
        // 기본 너비로 줄바꿈을 마친 편집기의 실제 높이를 마지막 프레임에 반영한다.
        root.layoutSubtreeIfNeeded()
        setSizingFrame(defaultFrame(anchoredAt: start))
        sizeResetStart = nil
        recordFrameIfSettled()
    }

    /// 내용 높이에 창 높이를 맞춘다. 한도(화면 높이의 몫, 화면 아래 끝)에 닿으면 거기서 멈추고 본문이 스크롤된다.
    func applyContentHeight(animated: Bool) {
        guard !isDraggingHeight, sizeResetStart == nil else { return }
        let top = liveResizeTop ?? panel.frame.maxY
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        let fixedHeight = manualHeight ?? (environment.options().heightMode == .fixed ? defaultFixedHeight : nil)
        if let fixedHeight {
            applyManualHeight(fixedHeight, top: top, screenHeight: visible?.height ?? .greatestFiniteMagnitude)
            return
        }
        guard contentHeight > 0 else { return }
        let target = environment.sizePolicy.frame(
            current: panel.frame, top: top, contentHeight: contentHeight,
            screenHeight: visible?.height ?? .greatestFiniteMagnitude,
            roomBelowTop: visible.map { top - $0.minY } ?? .greatestFiniteMagnitude
        )
        defer { updateBodyScroller() }
        guard heightTarget != nil || target.height != panel.frame.height || target.maxY != panel.frame.maxY else { return }
        let transition = HeightTransition(
            from: panel.frame.height, to: target.height,
            duration: environment.style.transitionDuration, curve: environment.theme.motion.curve
        )
        if animated, isShown, panel.isVisible, liveResizeTop == nil, !transition.isInstant {
            guard heightTarget != target.height else { return }
            startHeightAnimation(transition)
        } else {
            cancelHeightAnimation()
            if panel.frame != target {
                setHeight(target.height, top: top)
                panel.invalidateShadow()
            }
        }
        if isShown { environment.recorder.recordFrame(noteID, frame: target) }
    }

    /// 직접 정한 높이를 지킨다. 화면이 바뀌어 한도가 줄었으면 거기에 맞춘다.
    private func applyManualHeight(_ height: CGFloat, top: CGFloat, screenHeight: CGFloat) {
        cancelHeightAnimation()
        let clamped = environment.sizePolicy.manualHeight(height, screenHeight: screenHeight)
        if clamped != panel.frame.height {
            setHeight(clamped, top: top)
            panel.invalidateShadow()
        }
        updateBodyScroller()
        recordFrameIfSettled()
    }

    /// 높이만 바꾼다. 가로 자리와 너비는 그때의 창을 따르므로 움직이는 중에 창을 끌어도 어긋나지 않는다.
    private func setHeight(_ height: CGFloat, top: CGFloat) {
        let frame = panel.frame
        setSizingFrame(CGRect(x: frame.minX, y: top - height, width: frame.width, height: height))
    }

    private func setSizingFrame(_ frame: CGRect) {
        guard frame != panel.frame else { return }
        isSettingHeight = true
        defer { isSettingHeight = false }
        panel.setFrame(frame, display: true)
        knownHeight = panel.frame.height
    }

    /// 화면 표시 영역의 높이(직접 정한 높이의 한도).
    private var visibleScreenHeight: CGFloat {
        (panel.screen ?? NSScreen.main)?.visibleFrame.height ?? .greatestFiniteMagnitude
    }

    func updateBodyScroller() {
        root.scrollView.update(contentHeight: contentHeight, fittingHeight: heightTarget != nil)
    }

    private func startHeightAnimation(_ transition: HeightTransition) {
        heightTransition = transition
        heightStartedAt = .now
        if heightAnimation == nil {
            heightAnimation = Task { [weak self] in
                // 다음 프레임을 기다리는 동안 창 컨트롤러의 수명을 연장하지 않는다.
                while !Task.isCancelled, self?.advanceHeightAnimation(at: .now) == true {
                    try? await Task.sleep(for: Self.frameInterval)
                }
            }
        }
    }

    private func cancelHeightAnimation() {
        sizeResetStart = nil
        heightAnimation?.cancel()
        heightAnimation = nil
        heightTransition = nil
    }

    @discardableResult func advanceHeightAnimation(at instant: ContinuousClock.Instant) -> Bool {
        guard let transition = heightTransition else { return false }
        let elapsed = environment.style.reducesMotion ? transition.duration
            : (instant - heightStartedAt) / .seconds(1)
        if let start = sizeResetStart {
            if elapsed >= transition.duration {
                finishSizeReset(from: start)
            } else {
                let target = defaultFrame(anchoredAt: start)
                let progress = transition.curve.progress(at: max(0, elapsed) / transition.duration)
                func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + ((b - a) * progress).rounded() }
                let height = between(start.height, target.height)
                setSizingFrame(CGRect(x: between(start.minX, target.minX),
                                      y: between(start.maxY, target.maxY) - height,
                                      width: between(start.width, target.width), height: height))
                root.layoutSubtreeIfNeeded()
            }
        } else {
            setHeight(transition.height(at: elapsed), top: panel.frame.maxY)
        }
        // 배치 도중 다른 목표가 들어오면 같은 작업의 다음 프레임에서 이어간다.
        guard heightTransition == transition, elapsed >= transition.duration else { return true }
        heightTransition = nil
        heightAnimation = nil
        root.layoutSubtreeIfNeeded()
        updateBodyScroller()
        panel.invalidateShadow()
        if isShown { environment.recorder.recordFrame(noteID, frame: panel.frame) }
        return false
    }

    /// 높이를 다시 그리는 간격. 화면 주사율보다 촘촘해도 창은 화면이 그릴 때만 그려진다.
    private static var frameInterval: Duration { .milliseconds(8) }

    private func recordFrameIfSettled() {
        guard isShown, sizeResetStart == nil, heightTarget == nil, liveResizeTop == nil else { return }
        environment.recorder.recordFrame(noteID, frame: panel.frame)
    }

    // MARK: - NSWindowDelegate

    /// 사용자가 가장자리를 끌면 너비와 높이가 바뀐다. 높이를 바꾸면 그때부터 그 높이를 지키고(D-158),
    /// 한도는 내용을 따라 자랄 때의 몫이 아니라 화면 표시 영역 전체다. 이 컨트롤러가 내용에 맞추는 변경은 그대로 둔다.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard !isSettingHeight else { return frameSize }
        let policy = environment.sizePolicy
        let heightChanges = abs(frameSize.height - sender.frame.height) >= 0.5
        if sender.inLiveResize, heightChanges { isDraggingHeight = true }
        let height = heightChanges || manualHeight != nil
            ? policy.manualHeight(frameSize.height, screenHeight: visibleScreenHeight)
            : sender.frame.height
        return NSSize(width: policy.clampedWidth(frameSize.width), height: height)
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        liveResizeTop = panel.frame.maxY
        isDraggingHeight = false
        cancelHeightAnimation()
        updateBodyScroller()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        liveResizeTop = nil
        if isDraggingHeight {
            isDraggingHeight = false
            rememberHeight(panel.frame.height)
            knownHeight = panel.frame.height
        }
        applyContentHeight(animated: false)
        panel.invalidateShadow()
        recordFrameIfSettled()
    }

    /// 투명한 창의 그림자는 내용의 모양에서 만들어 두고 다시 쓰인다. 크기가 바뀔 때마다(높이가 움직이는
    /// 동안의 매 단계, 가장자리를 끄는 동안) 다시 재게 해, 줄어든 창 밖에 옛 그림자가 남지 않게 한다.
    func windowDidResize(_ notification: Notification) {
        noteOutsideHeightChange()
        root.syncHover()
        root.syncButtonHover()
        panel.invalidateShadow()
    }

    /// 앱 밖에서 바꾼 높이(`setFrame`으로 오는 창 크기 조절 명령은 `windowWillResize`를 거치지 않는다)를
    /// 직접 정한 높이로 적고, 화면 표시 영역을 넘었으면 위쪽 가장자리를 둔 채 줄인다.
    private func noteOutsideHeightChange() {
        let height = panel.frame.height
        guard !isSettingHeight, !panel.inLiveResize else { return }
        guard isShown, let knownHeight, abs(height - knownHeight) >= 0.5 else {
            knownHeight = height
            return
        }
        cancelHeightAnimation()
        let clamped = environment.sizePolicy.manualHeight(height, screenHeight: visibleScreenHeight)
        rememberHeight(clamped)
        self.knownHeight = height
        if clamped != height { setHeight(clamped, top: panel.frame.maxY) }
        recordFrameIfSettled()
    }

    func windowDidMove(_ notification: Notification) {
        root.syncHover()
        root.syncButtonHover()
        recordFrameIfSettled()
    }

    /// 화면이 바뀌면 높이 한도가 달라진다.
    func windowDidChangeScreen(_ notification: Notification) {
        applyContentHeight(animated: false)
    }

    /// 키 창이 되면 맨 앞에 온 것이다. 겹친 차례를 적고, 다른 프로그램이 고친 파일을 다시 읽게 한다.
    func windowDidBecomeKey(_ notification: Notification) {
        environment.recorder.recordFronted(noteID, openedAt: environment.now())
        refreshTopRow(animated: true)
        refreshFormatBar(focusChanged: true)
        coordinator?.noteWindowDidBecomeKey()
    }

    /// 제목 편집을 마친 뒤 현재 호버에 맞게 제목 색을 갱신한다.
    func windowDidResignKey(_ notification: Notification) {
        refreshFormatBar(focusChanged: true)
        root.topRow.endTitleEditing()
        refreshTopRow(animated: true)
    }
}
