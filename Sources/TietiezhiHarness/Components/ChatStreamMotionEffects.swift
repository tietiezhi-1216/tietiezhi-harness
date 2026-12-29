import QuartzCore
import SwiftUI
import TietiezhiHarnessCore

// MARK: - Composer-to-Bubble Shrink & Glide Morph Controller

/// Isolated leaf state observed ONLY by ``SentBubbleMorphOverlay`` at 120Hz.
@MainActor
public final class SentBubbleOverlayState: ObservableObject {
    @Published public fileprivate(set) var text: String = ""
    @Published public fileprivate(set) var currentRect: CGRect = .zero
    @Published public fileprivate(set) var progress: Double = 0
    @Published public fileprivate(set) var isVisible: Bool = false
    public init() {}
}

/// Isolated state observed ONLY by `UserMessageRow` (mutates just twice per send: launch & land).
@MainActor
public final class SentBubbleHiddenState: ObservableObject {
    @Published public fileprivate(set) var hiddenMessageID: UUID?
    public fileprivate(set) var lastFlownMessageID: UUID?
    public init() {}
}

/// Animates a newly sent message smoothly shrinking from the wide bottom composer box into its
/// compact right-aligned chat bubble inside the conversation stream (120Hz, zero bounce).
/// Deliberately has NO `@Published` properties on itself so `ChatView` and `ChatMessageTimelineView`
/// never re-evaluate during 120Hz flights.
@MainActor
public final class SentBubbleFlightController: ObservableObject {
    public let overlayState = SentBubbleOverlayState()
    public let hiddenState = SentBubbleHiddenState()
    public private(set) var activeMessageID: UUID?

    private var startRect: CGRect = .zero
    private var targetRect: CGRect?
    private var startTime: CFTimeInterval = 0
    private let duration: CFTimeInterval = 0.36
    private var fallbackTask: Task<Void, Never>?
    nonisolated(unsafe) private var timer: Timer?

    public init() {}

    deinit {
        timer?.invalidate()
        fallbackTask?.cancel()
    }

    public func startFlight(
        messageID: UUID,
        text: String,
        sourceRect: CGRect,
        reduceMotion: Bool
    ) {
        cancel()
        guard !reduceMotion, sourceRect.width >= 40, sourceRect.height >= 20 else { return }

        // Anchor the launch rect to the upper text region of the composer box.
        let initialHeight = max(38.0, min(sourceRect.height - 34.0, 120.0))
        let launchRect = CGRect(
            x: sourceRect.minX,
            y: sourceRect.minY,
            width: sourceRect.width,
            height: initialHeight
        )

        activeMessageID = messageID
        startRect = launchRect
        targetRect = nil
        startTime = CACurrentMediaTime()

        hiddenState.lastFlownMessageID = messageID
        hiddenState.hiddenMessageID = messageID
        overlayState.text = text
        overlayState.currentRect = launchRect
        overlayState.progress = 0
        overlayState.isVisible = true

        fallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 480_000_000)
            guard !Task.isCancelled, let self, self.activeMessageID == messageID else { return }
            self.finish()
        }
    }

    /// Called from `.onGeometryChange`: records destination rect and starts the 120Hz timer
    /// without synchronously mutating `@Published` state inside a SwiftUI layout callback.
    public func updateTargetRect(_ rect: CGRect, for messageID: UUID) {
        guard activeMessageID == messageID, rect.width > 10, rect.height > 10 else { return }
        let wasWaiting = targetRect == nil
        targetRect = rect
        if wasWaiting {
            let refinedHeight = max(38.0, min(startRect.height, rect.height + 12.0))
            startRect = CGRect(
                x: startRect.minX,
                y: startRect.minY,
                width: max(startRect.width, rect.width + 60.0),
                height: refinedHeight
            )
            startTime = CACurrentMediaTime()
            startTimerIfNeeded()
        }
    }

    public func cancel() {
        timer?.invalidate()
        timer = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        activeMessageID = nil
        targetRect = nil
        if hiddenState.hiddenMessageID != nil {
            hiddenState.hiddenMessageID = nil
        }
        if overlayState.isVisible {
            overlayState.isVisible = false
        }
        overlayState.progress = 0
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        activeMessageID = nil
        targetRect = nil
        if hiddenState.hiddenMessageID != nil {
            hiddenState.hiddenMessageID = nil
        }
        if overlayState.isVisible {
            overlayState.isVisible = false
        }
        overlayState.progress = 1
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepFlight()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stepFlight() {
        guard let dest = targetRect else { return }
        let now = CACurrentMediaTime()
        let rawT = min(1.0, max(0.0, (now - startTime) / duration))
        // Crisp critically-damped ease-out curve (zero bounce): shrinks briskly and settles softly.
        let p = 1.0 - pow(1.0 - rawT, 3.2)

        let lerp = { (a: CGFloat, b: CGFloat) -> CGFloat in a + (b - a) * CGFloat(p) }
        overlayState.currentRect = CGRect(
            x: lerp(startRect.minX, dest.minX),
            y: lerp(startRect.minY, dest.minY),
            width: max(20, lerp(startRect.width, dest.width)),
            height: max(20, lerp(startRect.height, dest.height))
        )
        overlayState.progress = p

        if rawT >= 1.0 {
            finish()
        }
    }
}

/// Leaf overlay rendering the morphing user bubble shrinking from the composer into the chat stream.
struct SentBubbleMorphOverlay: View {
    @ObservedObject var state: SentBubbleOverlayState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if state.isVisible && state.currentRect.width > 10 && state.currentRect.height > 10 {
            let rect = state.currentRect
            let radius = CGFloat(16.0 - 2.0 * state.progress)
            let liftPulse = sin(state.progress * .pi)
            let liftColor: Color = colorScheme == .dark ? .white : HarnessTheme.mintAccent
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

            Text(state.text)
                .font(.system(size: 13.5))
                .lineSpacing(4)
                .foregroundStyle(HarnessTheme.primaryText)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(width: rect.width, height: rect.height, alignment: .topLeading)
                .background(shape.fill(HarnessTheme.userBubbleFill))
                .overlay(
                    shape.fill(liftColor.opacity((colorScheme == .dark ? 0.08 : 0.06) * liftPulse))
                )
                .overlay(
                    shape.strokeBorder(
                        HarnessTheme.hairlineBorder.opacity(max(0.0, 1.0 - state.progress)),
                        lineWidth: 1
                    )
                )
                .clipShape(shape)
                .shadow(
                    color: Color.black.opacity(0.08 * (1.0 - state.progress)),
                    radius: 8 * (1.0 - state.progress),
                    x: 0,
                    y: 2 * (1.0 - state.progress)
                )
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - OpenCode / Codex / Antigravity Text Shimmer Status Labels

/// Glitch-free left-to-right text glyph shimmer with cubic easing and calm breathing pause.
/// Strictly masks the moving specular beam to the text glyphs (zero background bleed, zero edge clamping pop).
struct ShimmerLabel: View {
    let text: String
    var font: Font = .system(size: 12, weight: .medium)
    var period: Double = 2.05
    var sweepDuration: Double = 1.15

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var startDate = LocalState(Date.now)

    var body: some View {
        let baseText = Text(text).font(font)
        if reduceMotion {
            baseText.foregroundStyle(HarnessTheme.secondaryText)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let progress = Self.sweepProgress(
                    now: context.date,
                    start: startDate.value,
                    sweepDuration: sweepDuration,
                    period: period
                )
                baseText
                    .foregroundStyle(
                        colorScheme == .dark
                            ? HarnessTheme.secondaryText.opacity(0.76)
                            : HarnessTheme.tertiaryText
                    )
                    .overlay {
                        if let p = progress {
                            GeometryReader { geo in
                                let width = geo.size.width
                                let beamWidth = max(44, width * 0.50)
                                let startX = -beamWidth * 0.85
                                let endX = width + beamWidth * 0.85
                                let currentX = startX + (endX - startX) * p
                                let peakColor: Color = colorScheme == .dark ? .white : HarnessTheme.primaryText

                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: peakColor.opacity(colorScheme == .dark ? 0.35 : 0.40), location: 0.28),
                                        .init(color: peakColor, location: 0.50),
                                        .init(color: peakColor.opacity(colorScheme == .dark ? 0.35 : 0.40), location: 0.72),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: beamWidth, height: geo.size.height)
                                .position(x: currentX, y: geo.size.height * 0.5)
                            }
                            .mask(baseText)
                            .allowsHitTesting(false)
                        }
                    }
            }
            .onAppear {
                startDate.value = .now
            }
        }
    }

    static func sweepProgress(
        now: Date,
        start: Date,
        sweepDuration: Double,
        period: Double
    ) -> CGFloat? {
        let elapsed = now.timeIntervalSince(start) - 0.06
        guard elapsed >= 0, period > 0, sweepDuration > 0 else { return nil }
        let phase = elapsed.truncatingRemainder(dividingBy: period)
        guard phase <= sweepDuration else { return nil }
        let t = phase / sweepDuration
        let eased = t < 0.5
            ? 4.0 * t * t * t
            : 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0
        return CGFloat(eased)
    }
}

/// Sweeps ONE continuous left-to-right text shimmer wave across a live tool action line
/// (verb + target + optional detail badge), modeled on Codex / Antigravity / OpenCode.
struct ShimmerActionText: View {
    let verb: String
    let target: String?
    let detailBadge: String?
    let targetMonospace: Bool
    var truncationMode: Text.TruncationMode = .tail
    var period: Double = 2.05
    var sweepDuration: Double = 1.15

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var startDate = LocalState(Date.now)

    @ViewBuilder
    private var composedLine: some View {
        HStack(spacing: 5) {
            Text(verb)
                .font(.system(size: 12, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)

            if let target, !target.isEmpty {
                Text(target)
                    .font(.system(size: 12, weight: .regular, design: targetMonospace ? .monospaced : .default))
                    .lineLimit(1)
                    .truncationMode(truncationMode)
            }

            if let detailBadge, !detailBadge.isEmpty {
                Text(detailBadge)
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    var body: some View {
        if reduceMotion {
            composedLine.foregroundStyle(HarnessTheme.secondaryText)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let progress = ShimmerLabel.sweepProgress(
                    now: context.date,
                    start: startDate.value,
                    sweepDuration: sweepDuration,
                    period: period
                )
                composedLine
                    .foregroundStyle(
                        colorScheme == .dark
                            ? HarnessTheme.secondaryText.opacity(0.76)
                            : HarnessTheme.tertiaryText
                    )
                    .overlay {
                        if let p = progress {
                            GeometryReader { geo in
                                let width = geo.size.width
                                let beamWidth = max(54, width * 0.44)
                                let startX = -beamWidth * 0.85
                                let endX = width + beamWidth * 0.85
                                let currentX = startX + (endX - startX) * p
                                let peakColor: Color = colorScheme == .dark ? .white : HarnessTheme.primaryText

                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: peakColor.opacity(colorScheme == .dark ? 0.35 : 0.40), location: 0.28),
                                        .init(color: peakColor, location: 0.50),
                                        .init(color: peakColor.opacity(colorScheme == .dark ? 0.35 : 0.40), location: 0.72),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: beamWidth, height: geo.size.height)
                                .position(x: currentX, y: geo.size.height * 0.5)
                            }
                            .mask(composedLine)
                            .allowsHitTesting(false)
                        }
                    }
            }
            .onAppear {
                startDate.value = .now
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

/// Applies OpenCode-style shrink-settle + subtle arrival surface lift glow ONLY to newly sent
/// user bubbles (history rows remain completely static with zero overhead).
struct UserMessageArrivalModifier: ViewModifier {
    let isNewlyArrived: Bool
    var onlySurfaceGlow: Bool = false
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
                .opacity(onlySurfaceGlow ? 1.0 : (appeared.value ? 1.0 : 0.0))
                .scaleEffect(onlySurfaceGlow ? 1.0 : (appeared.value ? 1.0 : 1.06), anchor: .bottomTrailing)
                .offset(y: onlySurfaceGlow ? 0 : (appeared.value ? 0 : 14))
                .onAppear {
                    guard !appeared.value else { return }
                    arrivalStartDate.value = Date()
                    if onlySurfaceGlow {
                        appeared.value = true
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.90)) {
                            appeared.value = true
                        }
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
