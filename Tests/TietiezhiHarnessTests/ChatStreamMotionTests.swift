import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("OpenCode-Style Chat Stream Auto-Scroll & Adaptive Drip Tests")
struct ChatStreamMotionTests {
    // MARK: - ChatAutoScrollMachine

    @Test("Auto-scroll pins on content growth while following and never falsely detaches")
    func testAutoScrollPinsOnContentGrowth() {
        var machine = ChatAutoScrollMachine()
        #expect(machine.isFollowing == true)
        #expect(machine.showJumpToLatest == false)

        let before = ChatScrollMetrics(
            contentHeight: 900,
            containerHeight: 500,
            visibleMinY: 400,
            visibleMaxY: 900
        )
        // Streaming text adds 64pt before scroll offset updates
        let afterGrowth = ChatScrollMetrics(
            contentHeight: 964,
            containerHeight: 500,
            visibleMinY: 400,
            visibleMaxY: 900
        )

        let effects = machine.handleGeometryChange(
            old: before,
            new: afterGrowth,
            isUserInteracting: false
        )
        #expect(machine.isFollowing == true)
        #expect(machine.showJumpToLatest == false)
        #expect(effects == [.pinToBottom(animated: false)])
    }

    @Test("Auto-scroll honors in-flight programmatic pin and catches up when content grows mid-flight")
    func testAutoScrollInFlightPinGuard() {
        var machine = ChatAutoScrollMachine()
        machine.markInFlightPin(contentHeight: 1000)

        let old = ChatScrollMetrics(
            contentHeight: 1000,
            containerHeight: 500,
            visibleMinY: 460,
            visibleMaxY: 960
        )
        // Content grew slightly before our pin landed, offset moved down (not up)
        let new = ChatScrollMetrics(
            contentHeight: 1032,
            containerHeight: 500,
            visibleMinY: 500,
            visibleMaxY: 1000
        )

        let effects = machine.handleGeometryChange(
            old: old,
            new: new,
            isUserInteracting: false
        )
        #expect(machine.isFollowing == true)
        #expect(effects == [.pinToBottom(animated: false)])
    }

    @Test("Auto-scroll detaches immediately on upward user scroll, toggles JumpToLatest past 140pt, and re-attaches near bottom")
    func testAutoScrollDetachJumpAndReattach() {
        var machine = ChatAutoScrollMachine()

        let atBottom = ChatScrollMetrics(
            contentHeight: 1200,
            containerHeight: 500,
            visibleMinY: 700,
            visibleMaxY: 1200
        )
        // User scrolls up 50pt (> 24pt detach threshold, <= 140pt far threshold)
        let scrolledUpSlightly = ChatScrollMetrics(
            contentHeight: 1200,
            containerHeight: 500,
            visibleMinY: 650,
            visibleMaxY: 1150
        )
        let e1 = machine.handleGeometryChange(
            old: atBottom,
            new: scrolledUpSlightly,
            isUserInteracting: true
        )
        #expect(e1.isEmpty)
        #expect(machine.isFollowing == false)
        #expect(machine.showJumpToLatest == false)

        // User scrolls further up to 200pt from bottom (> 140pt far threshold)
        let scrolledFarUp = ChatScrollMetrics(
            contentHeight: 1200,
            containerHeight: 500,
            visibleMinY: 500,
            visibleMaxY: 1000
        )
        _ = machine.handleGeometryChange(
            old: scrolledUpSlightly,
            new: scrolledFarUp,
            isUserInteracting: true
        )
        #expect(machine.isFollowing == false)
        #expect(machine.showJumpToLatest == true)

        // While detached, streaming growth does NOT pull the user down
        let grewWhileDetached = ChatScrollMetrics(
            contentHeight: 1320,
            containerHeight: 500,
            visibleMinY: 500,
            visibleMaxY: 1000
        )
        let eGrowth = machine.handleGeometryChange(
            old: scrolledFarUp,
            new: grewWhileDetached,
            isUserInteracting: false
        )
        #expect(eGrowth.isEmpty)
        #expect(machine.isFollowing == false)
        #expect(machine.showJumpToLatest == true)

        // User scrolls back within 16pt of bottom -> automatically resumes following
        let returnedNearBottom = ChatScrollMetrics(
            contentHeight: 1320,
            containerHeight: 500,
            visibleMinY: 810,
            visibleMaxY: 1310
        )
        _ = machine.handleGeometryChange(
            old: grewWhileDetached,
            new: returnedNearBottom,
            isUserInteracting: true
        )
        #expect(machine.isFollowing == true)
        #expect(machine.showJumpToLatest == false)
    }

    @Test("Auto-scroll enters 300ms settling tail when work ends and forceFollow resumes from detached")
    func testAutoScrollSettlingAndForceFollow() {
        var machine = ChatAutoScrollMachine()

        let stopEffects = machine.handleWorkingChanged(isWorking: false)
        #expect(machine.isFollowing == true)
        #expect(stopEffects == [.startSettleTimer(generation: 1, delaySeconds: ChatAutoScrollMachine.settleDuration)])

        // Footer appears during settle tail -> stays pinned
        let beforeFooter = ChatScrollMetrics(contentHeight: 800, containerHeight: 500, visibleMinY: 300, visibleMaxY: 800)
        let afterFooter = ChatScrollMetrics(contentHeight: 828, containerHeight: 500, visibleMinY: 300, visibleMaxY: 800)
        let footerEffects = machine.handleGeometryChange(old: beforeFooter, new: afterFooter, isUserInteracting: false)
        #expect(footerEffects == [.pinToBottom(animated: false)])

        _ = machine.handleSettleElapsed(generation: 1)
        #expect(machine.mode == .following)

        // Detach then forceFollow (e.g., user sends message or taps Jump to Latest)
        let detachedGeo = ChatScrollMetrics(contentHeight: 1200, containerHeight: 500, visibleMinY: 400, visibleMaxY: 900)
        _ = machine.handleGeometryChange(
            old: ChatScrollMetrics(contentHeight: 1200, containerHeight: 500, visibleMinY: 700, visibleMaxY: 1200),
            new: detachedGeo,
            isUserInteracting: true
        )
        #expect(machine.isFollowing == false)
        #expect(machine.showJumpToLatest == true)

        let forceEffects = machine.forceFollow(animated: true)
        #expect(machine.isFollowing == true)
        #expect(machine.showJumpToLatest == false)
        #expect(forceEffects == [.pinToBottom(animated: true)])
    }

    // MARK: - StreamingMarkdownSanitizer

    @Test("Sanitizer snaps ASCII words cleanly and streams CJK character-by-character")
    func testSanitizerWordAndCJKBoundaries() {
        let english = "Hello streaming world"
        // Target in the middle of "streaming" (after "Hello str", byte 9)
        let enIdx = StreamingMarkdownSanitizer.snapStreamPrefix(english, targetUTF8Length: 9, allowPartialTable: false)
        #expect(String(english[..<enIdx]) == "Hello ")

        // CJK characters (3 bytes each) should commit cleanly without jumping back across whole sentences
        let chinese = "贴贴纸对话流很丝滑"
        let firstThreeCharsBytes = "贴贴纸".utf8.count
        let zhIdx = StreamingMarkdownSanitizer.snapStreamPrefix(
            chinese,
            targetUTF8Length: firstThreeCharsBytes + 1, // mid-4th character
            allowPartialTable: false
        )
        #expect(String(chinese[..<zhIdx]) == "贴贴纸")
    }

    @Test("Sanitizer strips dangling bare block markers and holds incomplete table rows until allowed")
    func testSanitizerBareBlockMarkersAndTableHold() {
        for suffix in ["###", "-", "1.", "```swift", "| --- |"] {
            let text = "Intro line\n\(suffix)"
            let idx = StreamingMarkdownSanitizer.snapStreamPrefix(
                text,
                targetUTF8Length: text.utf8.count,
                allowPartialTable: false
            )
            #expect(String(text[..<idx]) == "Intro line", "Expected bare prefix \(suffix) to be stripped")
        }

        let partialTable = "Summary\n| Name | Value"
        let heldIdx = StreamingMarkdownSanitizer.snapStreamPrefix(
            partialTable,
            targetUTF8Length: partialTable.utf8.count,
            allowPartialTable: false
        )
        #expect(String(partialTable[..<heldIdx]) == "Summary")

        let releasedIdx = StreamingMarkdownSanitizer.snapStreamPrefix(
            partialTable,
            targetUTF8Length: partialTable.utf8.count,
            allowPartialTable: true
        )
        #expect(String(partialTable[..<releasedIdx]) == partialTable)
    }

    @Test("Sanitizer closes dangling inline Markdown delimiters without breaking complete syntax")
    func testSanitizerCloseDanglingInlineMarkdown() {
        #expect(StreamingMarkdownSanitizer.closeDanglingInlineMarkdown("This is **bold text") == "This is **bold text**")
        #expect(StreamingMarkdownSanitizer.closeDanglingInlineMarkdown("Trailing bare **") == "Trailing bare ")
        #expect(StreamingMarkdownSanitizer.closeDanglingInlineMarkdown("Run `swift test") == "Run `swift test`")
        #expect(StreamingMarkdownSanitizer.closeDanglingInlineMarkdown("See [OpenCode](https://github.com/anom") == "See OpenCode")
        // Already balanced text stays untouched
        let complete = "Use **bold**, `code`, and [link](https://example.com)."
        #expect(StreamingMarkdownSanitizer.closeDanglingInlineMarkdown(complete) == complete)
    }

    // MARK: - AdaptiveTextDrip

    @Test("AdaptiveTextDrip stays strictly causal, monotonic across bursty chunks, and drains over 90ms on finish")
    func testAdaptiveTextDripCausalityMonotonicityAndDrain() {
        var drip = AdaptiveTextDrip()
        var arrived = ""
        var prevShown = 0
        var now = 1.0

        let chunks = [
            "OpenCode 的对话流体验",
            "非常丝滑，因为它在流式输出时",
            "使用自适应节流器平滑 SSE 突发批次，",
            "并在收尾阶段线性排空剩余缓冲区。"
        ]

        for chunk in chunks {
            arrived += chunk
            // Simulate 4 frames (~64ms) between chunks
            for _ in 0..<4 {
                now += 0.016
                let step = drip.step(fullText: arrived, isLive: true, now: now, reduceMotion: false)
                #expect(step.shownUTF8 <= arrived.utf8.count)
                #expect(step.shownUTF8 >= prevShown)
                prevShown = step.shownUTF8
            }
        }

        // End of turn: should drain remaining bytes linearly over ~90ms
        now += 0.016
        let midDrain = drip.step(fullText: arrived, isLive: false, now: now, reduceMotion: false)
        #expect(midDrain.shownUTF8 >= prevShown)
        #expect(midDrain.shownUTF8 <= arrived.utf8.count)

        now += AdaptiveTextDrip.drainDuration + 0.01
        let finalStep = drip.step(fullText: arrived, isLive: false, now: now, reduceMotion: false)
        #expect(finalStep.displayedText == arrived)
        #expect(finalStep.shownUTF8 == arrived.utf8.count)
        #expect(finalStep.isActive == false)
    }

    @Test("AdaptiveTextDrip snaps immediately under Reduce Motion and on text reset")
    func testAdaptiveTextDripReduceMotionAndReset() {
        var drip = AdaptiveTextDrip()
        let full = "Instant reveal under reduce motion."
        let r1 = drip.step(fullText: full, isLive: true, now: 10.0, reduceMotion: true)
        #expect(r1.displayedText == full)
        #expect(r1.isActive == false)

        // Reset to shorter text (e.g., new turn)
        let short = "New"
        let r2 = drip.step(fullText: short, isLive: true, now: 10.1, reduceMotion: false)
        #expect(r2.displayedText == short)
        #expect(r2.shownUTF8 == short.utf8.count)
    }

    @Test("Auto-scroll following mode catches up even within the 16pt reattach threshold so zero bottom gap remains")
    func testFollowingCatchesUpWithinReattachThreshold() {
        var machine = ChatAutoScrollMachine()
        let before = ChatScrollMetrics(contentHeight: 1200, containerHeight: 500, visibleMinY: 688, visibleMaxY: 1188)
        let after = ChatScrollMetrics(contentHeight: 1200, containerHeight: 500, visibleMinY: 688, visibleMaxY: 1188)

        let effects = machine.handleGeometryChange(old: before, new: after, isUserInteracting: false)
        #expect(machine.isFollowing == true)
        #expect(effects == [.pinToBottom(animated: false)])

        let exactBottom = ChatScrollMetrics(contentHeight: 1200, containerHeight: 500, visibleMinY: 700, visibleMaxY: 1200)
        let settled = machine.handleGeometryChange(old: after, new: exactBottom, isUserInteracting: false)
        #expect(settled.isEmpty)
    }

    @Test("Auto-scroll restoreDetachedPosition preserves scrolled-up state without pinning to bottom")
    func testRestoreDetachedPositionPreservesScrollState() {
        var machine = ChatAutoScrollMachine()
        let effects = machine.restoreDetachedPosition(isFarFromBottom: true)
        #expect(effects == [.cancelSettleTimer])
        #expect(machine.isFollowing == false)
        #expect(machine.showJumpToLatest == true)
    }

    // MARK: - StreamLineGlidePhysics

    @Test("StreamLineGlidePhysics absorbs line-wrap height delta and decays monotonically to zero with zero bounce")
    func testStreamLineGlideDecayAndZeroBounce() {
        var physics = StreamLineGlidePhysics()
        #expect(physics.isSettled == true)

        physics.absorbGrowth(22.0)
        #expect(physics.offsetY == 22.0)
        #expect(physics.isSettled == false)

        var previous = physics.offsetY
        var steps = 0
        while physics.step(dt: 1.0 / 120.0) && steps < 240 {
            #expect(physics.offsetY >= 0.0)
            #expect(physics.offsetY <= previous + 1e-6)
            previous = physics.offsetY
            steps += 1
        }

        #expect(physics.offsetY == 0.0)
        #expect(physics.velocityY == 0.0)
        #expect(physics.isSettled == true)
        #expect(steps > 10 && steps < 180)
    }

    @Test("StreamLineGlidePhysics merges consecutive wraps smoothly, clamps large jumps, and snaps to zero")
    func testStreamLineGlideMergeClampAndSnap() {
        var physics = StreamLineGlidePhysics()
        physics.absorbGrowth(24.0)
        _ = physics.step(dt: 1.0 / 60.0)
        let midVelocity = physics.velocityY
        #expect(midVelocity < 0.0)

        // Rapid consecutive wrap merges into offset without resetting velocity
        physics.absorbGrowth(24.0)
        #expect(physics.velocityY == midVelocity)
        #expect(physics.offsetY > 24.0)

        // Huge paste clamps to maxOffset
        physics.absorbGrowth(500.0)
        #expect(physics.offsetY == StreamLineGlidePhysics.maxOffset)

        // snapToZero immediately resets
        physics.snapToZero()
        #expect(physics.offsetY == 0.0)
        #expect(physics.velocityY == 0.0)
        #expect(physics.isSettled == true)
    }
}
