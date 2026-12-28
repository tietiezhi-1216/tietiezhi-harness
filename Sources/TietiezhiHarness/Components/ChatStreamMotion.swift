import QuartzCore
import SwiftUI
import TietiezhiHarnessCore

// MARK: - Word-Frontier Ink Fade Snapshot

/// Per-character alpha ramp for newly revealed trailing characters at the live streaming frontier.
public struct InkFrontierSnapshot: Equatable, Sendable {
    /// Oldest-to-newest opacity values in `[0.08, 1.0]` corresponding to the final N characters.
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

    private static let inkFadeDuration: CFTimeInterval = 0.22
    private static let maxInkTrailingChars = 48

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
            let inv = 1.0 - progress
            let eased = 1.0 - (inv * inv * inv)
            let alpha = 0.08 + 0.92 * eased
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

// MARK: - OpenCode-Style Text Shimmer Status Label

/// Monochrome soft highlight sweep modeled on OpenCode's `text-shimmer.css` and `working.rs`.
struct ShimmerLabel: View {
    let text: String
    var font: Font = .system(size: 11.5, weight: .medium)
    var period: Double = 1.35

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Text(text)
                .font(font)
                .foregroundStyle(.secondary)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let phase = (t.truncatingRemainder(dividingBy: period)) / period
                let center = -0.35 + phase * 1.70
                let halfBand = 0.24

                Text(text)
                    .font(font)
                    .foregroundStyle(HarnessTheme.tertiaryText)
                    .overlay {
                        GeometryReader { geo in
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: max(0, center - halfBand)),
                                    .init(color: HarnessTheme.primaryText, location: min(1, max(0, center))),
                                    .init(color: .clear, location: min(1, center + halfBand)),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: geo.size.width, height: geo.size.height)
                        }
                        .mask(Text(text).font(font))
                        .allowsHitTesting(false)
                    }
            }
        }
    }
}

// MARK: - Subtle Streaming Breathing Dot

struct StreamingPulseDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        Circle()
            .fill(HarnessTheme.mintAccent)
            .frame(width: 6, height: 6)
            .opacity(reduceMotion ? 0.85 : (isExpanded.value ? 0.95 : 0.35))
            .scaleEffect(reduceMotion ? 1.0 : (isExpanded.value ? 1.0 : 0.78))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    isExpanded.value = true
                }
            }
    }
}

// MARK: - OpenCode-Style User Message Arrival Spring & Surface Lift Glow

/// Evaluates OpenCode's exact `knobs::glow` arrival surface lift curve.
enum ArrivalGlowCurve {
    static let rise: Double = 0.07
    static let decay: Double = 0.11
    static let tail: Double = 0.20
    static let fadeStart: Double = 0.70
    static let length: Double = 0.90

    static func intensity(at elapsed: Double) -> Double {
        guard elapsed >= 0, elapsed < length else { return 0 }
        let g: Double
        if elapsed < rise {
            let rem = 1.0 - max(0.0, elapsed) / rise
            g = 1.0 - rem * rem * rem
        } else {
            let d = elapsed - rise
            g = 0.78 * pow(0.5, d / decay) + 0.22 * pow(0.5, d / tail)
        }
        let out = min(1.0, max(0.0, (elapsed - fadeStart) / max(1e-3, length - fadeStart)))
        let smoothOut = out * out * (3.0 - 2.0 * out)
        return max(0.0, g * (1.0 - smoothOut))
    }
}

/// Applies OpenCode-style spring rise + subtle arrival surface lift glow ONLY to newly sent
/// user bubbles (history rows remain completely static with zero overhead).
struct UserMessageArrivalModifier: ViewModifier {
    let isNewlyArrived: Bool
    var cornerRadius: CGFloat = 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var appeared = LocalState(false)
    @StateObject private var arrivalStartDate = LocalState<Date?>(nil)
    @StateObject private var glowFinished = LocalState(false)

    func body(content: Content) -> some View {
        if !isNewlyArrived || reduceMotion {
            content
        } else {
            content
                .overlay {
                    if let start = arrivalStartDate.value, !glowFinished.value {
                        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                            let elapsed = context.date.timeIntervalSince(start)
                            let intensity = ArrivalGlowCurve.intensity(at: elapsed)
                            let peakOpacity: Double = colorScheme == .dark ? 0.11 : 0.09
                            let liftColor: Color = colorScheme == .dark ? .white : HarnessTheme.mintAccent
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(liftColor.opacity(peakOpacity * intensity))
                        }
                        .allowsHitTesting(false)
                    }
                }
                .opacity(appeared.value ? 1.0 : 0.0)
                .scaleEffect(appeared.value ? 1.0 : 0.975, anchor: .bottomTrailing)
                .offset(y: appeared.value ? 0 : 14)
                .onAppear {
                    guard !appeared.value else { return }
                    arrivalStartDate.value = Date()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                        appeared.value = true
                    }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 940_000_000)
                        glowFinished.value = true
                    }
                }
        }
    }
}

// MARK: - Subtle Entrance Modifier for Footers, Tool Rows, and Streaming Blocks

struct SubtleRiseAppearModifier: ViewModifier {
    let enabled: Bool
    var yOffset: CGFloat = 4
    var duration: Double = 0.20
    var delay: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var appeared = LocalState(false)

    func body(content: Content) -> some View {
        if !enabled || reduceMotion {
            content
        } else {
            content
                .opacity(appeared.value ? 1.0 : 0.0)
                .offset(y: appeared.value ? 0 : yOffset)
                .onAppear {
                    guard !appeared.value else { return }
                    withAnimation(.easeOut(duration: duration).delay(delay)) {
                        appeared.value = true
                    }
                }
        }
    }
}

// MARK: - Floating "Jump to Latest" Button (OpenCode jump.rs / knobs.rs)

struct JumpToLatestButton: View {
    let isVisible: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var isHovered = LocalState(false)

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isHovered.value ? HarnessTheme.primaryText : HarnessTheme.secondaryText)
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(isHovered.value ? HarnessTheme.hoverRowFill : HarnessTheme.subtleSurface)
                        .background(Circle().fill(HarnessTheme.subtleSurface))
                )
                .overlay(
                    Circle()
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.14), radius: 6, x: 0, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover { isHovered.value = $0 }
        .help("回到底部最新消息")
        .opacity(isVisible ? 1.0 : 0.0)
        .offset(y: isVisible ? 0 : (reduceMotion ? 0 : 4))
        .allowsHitTesting(isVisible)
        .animation(
            reduceMotion
                ? nil
                : (isVisible
                    ? .timingCurve(0.2, 0.8, 0.2, 1.0, duration: 0.15)
                    : .timingCurve(0.4, 0.0, 1.0, 1.0, duration: 0.11)),
            value: isVisible
        )
    }
}
