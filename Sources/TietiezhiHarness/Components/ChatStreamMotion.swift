import QuartzCore
import SwiftUI
import TietiezhiHarnessCore

// MARK: - Word-Frontier Ink Fade Snapshot

/// Per-character alpha ramp for newly revealed trailing characters at the live streaming frontier.
public struct InkFrontierSnapshot: Equatable, Sendable {
    /// Oldest-to-newest opacity values in `[0.0, 1.0]` corresponding to the final N characters.
    public let trailingAlphas: [Double]

    public static let settled = InkFrontierSnapshot(trailingAlphas: [])

    public var isActive: Bool {
        !trailingAlphas.isEmpty
    }

    public init(trailingAlphas: [Double]) {
        self.trailingAlphas = trailingAlphas
    }
}

// MARK: - 120Hz Causal Adaptive Drip & Ink Reveal Driver

/// Drives ``AdaptiveTextDrip`` at up to 120Hz during live assistant streaming and computes the
/// trailing word-frontier ink fade window. Stops its timer automatically when settled (0% idle CPU).
@MainActor
public final class StreamingTextRevealController: ObservableObject {
    @Published public private(set) var displayedText: String = ""
    @Published public private(set) var inkFrontier: InkFrontierSnapshot = .settled

    private static let inkFadeDuration: CFTimeInterval = 0.38
    private static let maxInkTrailingChars = 72

    private var drip = AdaptiveTextDrip()
    private var latestFullText: String = ""
    private var isLive: Bool = true
    private var reduceMotion: Bool = false
    private var inkSpans: [(charCount: Int, revealedAt: CFTimeInterval)] = []
    nonisolated(unsafe) private var timer: Timer?

    public init() {}

    deinit {
        timer?.invalidate()
    }

    public func update(fullText: String, isLive: Bool, reduceMotion: Bool) {
        let didReset = fullText.utf8.count < latestFullText.utf8.count
        let changed = fullText != latestFullText || isLive != self.isLive || reduceMotion != self.reduceMotion
        guard changed else { return }

        if didReset || reduceMotion {
            inkSpans.removeAll()
        }
        latestFullText = fullText
        self.isLive = isLive
        self.reduceMotion = reduceMotion
        stepNow()
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepNow()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stepNow() {
        let now = CACurrentMediaTime()
        let result = drip.step(
            fullText: latestFullText,
            isLive: isLive,
            now: now,
            reduceMotion: reduceMotion
        )

        if result.newlyRevealedCharCount > 0 && !reduceMotion {
            if let last = inkSpans.last, (now - last.revealedAt) < 0.008 {
                inkSpans[inkSpans.count - 1].charCount += result.newlyRevealedCharCount
            } else {
                inkSpans.append((charCount: result.newlyRevealedCharCount, revealedAt: now))
            }
        }

        if reduceMotion {
            inkSpans.removeAll()
        } else if !inkSpans.isEmpty {
            inkSpans.removeAll { (now - $0.revealedAt) >= Self.inkFadeDuration }
        }

        let nextInk = buildInkFrontier(now: now)

        if displayedText != result.displayedText {
            displayedText = result.displayedText
        }
        if inkFrontier != nextInk {
            inkFrontier = nextInk
        }

        if result.isActive || !inkSpans.isEmpty {
            startTimerIfNeeded()
        } else {
            stop()
        }
    }

    private func buildInkFrontier(now: CFTimeInterval) -> InkFrontierSnapshot {
        guard !inkSpans.isEmpty else { return .settled }

        var alphas: [Double] = []
        alphas.reserveCapacity(min(Self.maxInkTrailingChars, 32))

        for span in inkSpans {
            let progress = min(1.0, max(0.0, (now - span.revealedAt) / Self.inkFadeDuration))
            let eased = 1.0 - pow(1.0 - progress, 2.4)
            let alpha = min(1.0, max(0.0, eased))
            for _ in 0..<span.charCount {
                alphas.append(alpha)
            }
        }

        if alphas.count > Self.maxInkTrailingChars {
            alphas = Array(alphas.suffix(Self.maxInkTrailingChars))
        }
        return InkFrontierSnapshot(trailingAlphas: alphas)
    }
}

// MARK: - Sticky-Bottom Auto-Scroll Controller

/// Bridges ``ChatAutoScrollMachine`` with SwiftUI `ScrollView` geometry and scroll phases.
@MainActor
public final class ChatScrollController: ObservableObject {
    @Published public private(set) var isFollowing: Bool = true
    @Published public private(set) var showJumpToLatest: Bool = false

    private static let maxPinsPerHeight = 3

    private var machine = ChatAutoScrollMachine()
    private var scrollPhase: ScrollPhase = .idle
    private var settleTask: Task<Void, Never>?
    private var restoreTask: Task<Void, Never>?
    private var activeConversationID: UUID?
    private var isRestoringConversation: Bool = false
    private var lastContentHeight: Double = 0
    private var lastPinnedContentHeight: Double = -1
    private var sameHeightPinCount: Int = 0

    public init() {}

    deinit {
        settleTask?.cancel()
        restoreTask?.cancel()
    }

    private var isUserInteracting: Bool {
        scrollPhase == .interacting || scrollPhase == .decelerating
    }

    public func handleScrollPhaseChange(_ phase: ScrollPhase) {
        scrollPhase = phase
    }

    public func handleGeometryChange(
        old: ChatScrollMetrics,
        new: ChatScrollMetrics,
        pin: (Bool) -> Void
    ) {
        if abs(new.contentHeight - lastPinnedContentHeight) > 0.5 {
            sameHeightPinCount = 0
        }
        lastContentHeight = new.contentHeight

        if isRestoringConversation {
            if machine.isFollowing,
               new.isOverflowing,
               new.distanceFromBottom > ChatAutoScrollMachine.endEpsilon {
                apply(effects: [.pinToBottom(animated: false)], allowLoopGuard: true, pin: pin)
            }
            return
        }

        let effects = machine.handleGeometryChange(
            old: old,
            new: new,
            isUserInteracting: isUserInteracting
        )
        apply(effects: effects, allowLoopGuard: true, pin: pin)

        if let activeConversationID, new.isOverflowing || machine.isFollowing {
            if machine.isFollowing {
                ChatScrollMemory.shared.save(
                    ConversationScrollSnapshot(
                        isPinnedToBottom: true,
                        offsetY: CGFloat(max(0, new.visibleMinY)),
                        isFarFromBottom: false
                    ),
                    for: activeConversationID
                )
            } else {
                ChatScrollMemory.shared.save(
                    ConversationScrollSnapshot(
                        isPinnedToBottom: false,
                        offsetY: CGFloat(max(0, new.visibleMinY)),
                        isFarFromBottom: machine.showJumpToLatest
                    ),
                    for: activeConversationID
                )
            }
        }
    }

    public func handleWorkingChanged(_ isWorking: Bool, pin: (Bool) -> Void) {
        sameHeightPinCount = 0
        let effects = machine.handleWorkingChanged(isWorking: isWorking)
        apply(effects: effects, allowLoopGuard: false, pin: pin)
    }

    public func forceFollow(animated: Bool, pin: (Bool) -> Void) {
        sameHeightPinCount = 0
        if let activeConversationID {
            ChatScrollMemory.shared.pinToBottom(for: activeConversationID)
        }
        let effects = machine.forceFollow(animated: animated)
        apply(effects: effects, allowLoopGuard: false, pin: pin)
    }

    public func activateConversation(
        _ conversationID: UUID,
        restoreOffset: @escaping @MainActor (CGFloat) -> Void,
        pinBottom: @escaping @MainActor () -> Void
    ) {
        restoreTask?.cancel()
        restoreTask = nil
        activeConversationID = conversationID
        isRestoringConversation = true
        sameHeightPinCount = 0
        lastPinnedContentHeight = -1
        scrollPhase = .idle

        if let saved = ChatScrollMemory.shared.snapshot(for: conversationID),
           !saved.isPinnedToBottom {
            let effects = machine.restoreDetachedPosition(isFarFromBottom: saved.isFarFromBottom)
            apply(effects: effects, allowLoopGuard: false, pin: { _ in })
            restoreOffset(saved.offsetY)
            restoreTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, self.activeConversationID == conversationID else { return }
                restoreOffset(saved.offsetY)
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard !Task.isCancelled, self.activeConversationID == conversationID else { return }
                self.isRestoringConversation = false
            }
        } else {
            let effects = machine.resetForConversationSwitch()
            apply(effects: effects, allowLoopGuard: false, pin: { _ in pinBottom() })
            restoreTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, self.activeConversationID == conversationID else { return }
                if self.machine.isFollowing {
                    pinBottom()
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard !Task.isCancelled, self.activeConversationID == conversationID else { return }
                self.isRestoringConversation = false
            }
        }
    }

    public func resetForConversationSwitch(pin: (Bool) -> Void) {
        sameHeightPinCount = 0
        lastPinnedContentHeight = -1
        let effects = machine.resetForConversationSwitch()
        apply(effects: effects, allowLoopGuard: false, pin: pin)
    }

    public func stop() {
        settleTask?.cancel()
        settleTask = nil
        restoreTask?.cancel()
        restoreTask = nil
    }

    private func apply(
        effects: [ChatAutoScrollEffect],
        allowLoopGuard: Bool,
        pin: (Bool) -> Void
    ) {
        syncPublished()

        for effect in effects {
            switch effect {
            case .cancelSettleTimer:
                settleTask?.cancel()
                settleTask = nil

            case .startSettleTimer(let generation, let delaySeconds):
                settleTask?.cancel()
                settleTask = Task { @MainActor [weak self] in
                    let ns = UInt64(max(0, delaySeconds) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: ns)
                    guard !Task.isCancelled, let self else { return }
                    _ = self.machine.handleSettleElapsed(generation: generation)
                    self.syncPublished()
                }

            case .pinToBottom(let animated):
                if allowLoopGuard {
                    if abs(lastContentHeight - lastPinnedContentHeight) <= 0.5 {
                        guard sameHeightPinCount < Self.maxPinsPerHeight else { continue }
                        sameHeightPinCount += 1
                    } else {
                        lastPinnedContentHeight = lastContentHeight
                        sameHeightPinCount = 1
                    }
                } else {
                    lastPinnedContentHeight = lastContentHeight
                    sameHeightPinCount = 0
                }

                machine.markInFlightPin(contentHeight: lastContentHeight)
                pin(animated)
            }
        }
    }

    private func syncPublished() {
        if isFollowing != machine.isFollowing {
            isFollowing = machine.isFollowing
        }
        if showJumpToLatest != machine.showJumpToLatest {
            showJumpToLatest = machine.showJumpToLatest
        }
    }
}

// MARK: - Non-Publishing Reference Storage & ScrollPosition Bridge

/// Reference box retained by `@StateObject` with ZERO `@Published` properties so layout measurements
/// (such as `composerFrame`) never invalidate enclosing SwiftUI view bodies.
@MainActor
final class MutableBox<Value>: ObservableObject {
    var value: Value
    init(_ initial: Value) {
        self.value = initial
    }
}

/// Safe `ScrollPosition` bridge for macOS SwiftUI when `@State` macro plugins are unavailable.
///
/// SwiftUI `ScrollView` writes its resolved position back into the `.scrollPosition(...)` binding
/// during layout passes. Storing `position` without `@Published` ensures those write-backs NEVER
/// fire `objectWillChange` (eliminating the synchronous AttributeGraph infinite update loop),
/// while explicit programmatic `scrollTo(...)` calls notify SwiftUI once with the active transaction.
@MainActor
final class ScrollPositionStorage: ObservableObject {
    var position: ScrollPosition

    init(_ initial: ScrollPosition) {
        self.position = initial
    }

    var binding: Binding<ScrollPosition> {
        Binding(
            get: { self.position },
            set: { self.position = $0 }
        )
    }

    func scrollTo(edge: Edge) {
        objectWillChange.send()
        position.scrollTo(edge: edge)
    }

    func scrollTo(y: CGFloat) {
        objectWillChange.send()
        position.scrollTo(y: y)
    }
}

// MARK: - 120Hz Smooth Upward Line-Wrap Glide Controller

/// Isolated leaf observable state for ``StreamLineGlideOffsetModifier`` so 120Hz ticks only update
/// the GPU `.offset(y:)` transform without re-evaluating `ChatView` or `ChatMessageTimelineView`.
@MainActor
public final class StreamLineGlideState: ObservableObject {
    @Published public fileprivate(set) var offsetY: CGFloat = 0
    public init() {}
}

/// Compensates instant scroll-bottom height jumps on line wraps with a 120Hz critically damped
/// spring so previous lines glide smoothly upward while new lines rise cleanly into view.
/// Deliberately has NO `@Published` properties on itself; observe `state` only at the leaf modifier.
@MainActor
public final class StreamLineGlideController: ObservableObject {
    public let state = StreamLineGlideState()

    private var physics = StreamLineGlidePhysics()
    private var lastContentHeight: Double?
    private var suppressUntil: CFTimeInterval = 0
    private var lastStepTimestamp: CFTimeInterval?
    nonisolated(unsafe) private var timer: Timer?

    public init() {}

    deinit {
        timer?.invalidate()
    }

    public func suppressBriefly(seconds: Double = 0.18) {
        suppressUntil = CACurrentMediaTime() + seconds
        lastContentHeight = nil
    }

    public func handleContentHeightChange(
        _ newHeight: Double,
        isOverflowing: Bool,
        isFollowing: Bool,
        reduceMotion: Bool
    ) {
        if reduceMotion || !isFollowing || !isOverflowing {
            lastContentHeight = newHeight
            if state.offsetY != 0 || timer != nil {
                snapToZero()
            }
            return
        }

        if CACurrentMediaTime() < suppressUntil {
            lastContentHeight = newHeight
            return
        }

        guard let prev = lastContentHeight else {
            lastContentHeight = newHeight
            return
        }
        lastContentHeight = newHeight

        let delta = newHeight - prev
        guard delta > 1.0 else { return }

        physics.absorbGrowth(delta)
        state.offsetY = CGFloat(physics.offsetY)
        startTimerIfNeeded()
    }

    public func snapToZero() {
        stop()
        physics.snapToZero()
        if state.offsetY != 0 {
            state.offsetY = 0
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        lastStepTimestamp = nil
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        lastStepTimestamp = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepMotion()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stepMotion() {
        let now = CACurrentMediaTime()
        let rawDt = lastStepTimestamp.map { now - $0 } ?? (1.0 / 120.0)
        lastStepTimestamp = now

        let stillMoving = physics.step(dt: rawDt)
        let nextY = CGFloat(physics.offsetY)
        if abs(nextY - state.offsetY) > 0.01 || (!stillMoving && state.offsetY != 0) {
            state.offsetY = nextY
        }
        if !stillMoving {
            stop()
        }
    }
}

/// Leaf modifier that observes ONLY `StreamLineGlideState.offsetY` at 120Hz.
struct StreamLineGlideOffsetModifier: ViewModifier {
    @ObservedObject var state: StreamLineGlideState

    func body(content: Content) -> some View {
        content.offset(y: state.offsetY)
    }
}
