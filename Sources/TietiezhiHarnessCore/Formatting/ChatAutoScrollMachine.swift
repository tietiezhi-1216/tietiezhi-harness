import Foundation

/// Post-layout scroll viewport geometry measured in the scroll view's content coordinate space.
public struct ChatScrollMetrics: Equatable, Sendable {
    public let contentHeight: Double
    public let containerHeight: Double
    public let visibleMinY: Double
    public let visibleMaxY: Double

    public init(
        contentHeight: Double,
        containerHeight: Double,
        visibleMinY: Double,
        visibleMaxY: Double
    ) {
        self.contentHeight = contentHeight
        self.containerHeight = containerHeight
        self.visibleMinY = visibleMinY
        self.visibleMaxY = visibleMaxY
    }

    public var isOverflowing: Bool {
        contentHeight - containerHeight > 1.0
    }

    public var distanceFromBottom: Double {
        max(0.0, contentHeight - visibleMaxY)
    }
}

/// Follow state of a conversation timeline (modeled on OpenCode's `auto-scroll-machine` & `follow`).
public enum ChatFollowMode: Equatable, Sendable {
    /// Actively pinned to the latest content at the bottom.
    case following
    /// Short settle tail after a streaming turn finishes so finalized message & footer stay pinned.
    case settling(generation: Int)
    /// Reader explicitly scrolled up; timeline stays anchored to what they are reading.
    case detached(isFarFromBottom: Bool)
}

/// Side effects emitted by ``ChatAutoScrollMachine`` transitions.
public enum ChatAutoScrollEffect: Equatable, Sendable {
    case pinToBottom(animated: Bool)
    case startSettleTimer(generation: Int, delaySeconds: Double)
    case cancelSettleTimer
}

/// Pure, testable state machine for sticky-bottom conversation auto-scrolling.
///
/// Key invariants (from OpenCode's `createAutoScroll` / `follow.rs`):
/// - Distinguishes content height growth from user upward scrolling so rapid streaming never
///   falsely detaches the reader.
/// - Guards against programmatic in-flight pins being misinterpreted as user scroll deltas.
/// - Detaches immediately when the reader scrolls up and re-attaches automatically once they
///   return near the bottom.
/// - Preserves a 300ms `.settling` tail when streaming ends so footer/finalization layout stays pinned.
public struct ChatAutoScrollMachine: Sendable {
    public static let bottomReattachThreshold: Double = 16.0
    public static let detachThreshold: Double = 24.0
    public static let farFromBottomThreshold: Double = 140.0
    public static let endEpsilon: Double = 1.5
    public static let settleDuration: Double = 0.30

    public private(set) var mode: ChatFollowMode = .following
    private var inFlightTargetContentHeight: Double?
    private var settleGeneration: Int = 0

    public init() {}

    public var isFollowing: Bool {
        switch mode {
        case .following, .settling:
            return true
        case .detached:
            return false
        }
    }

    public var showJumpToLatest: Bool {
        if case .detached(let isFar) = mode {
            return isFar
        }
        return false
    }

    /// Records an outgoing programmatic pin so the subsequent geometry update is treated as our
    /// own flight rather than user scroll interaction.
    public mutating func markInFlightPin(contentHeight: Double) {
        inFlightTargetContentHeight = contentHeight
    }

    public mutating func handleGeometryChange(
        old: ChatScrollMetrics,
        new: ChatScrollMetrics,
        isUserInteracting: Bool
    ) -> [ChatAutoScrollEffect] {
        guard new.isOverflowing else {
            inFlightTargetContentHeight = nil
            if case .detached = mode {
                mode = .following
            }
            return []
        }

        let contentGrew = new.contentHeight > old.contentHeight + 0.5
        let scrolledUp = new.visibleMinY < old.visibleMinY - 1.5
        let nearBottom = new.distanceFromBottom <= Self.bottomReattachThreshold
        let isFar = new.distanceFromBottom > Self.farFromBottomThreshold

        switch mode {
        case .detached:
            if nearBottom {
                inFlightTargetContentHeight = nil
                mode = .following
                return []
            }
            mode = .detached(isFarFromBottom: isFar)
            return []

        case .following, .settling:
            if new.distanceFromBottom <= Self.endEpsilon {
                inFlightTargetContentHeight = nil
                return []
            }

            // Content grew while following — catch up instead of interpreting the new gap as user scroll-up.
            if contentGrew && !isUserInteracting {
                return [.pinToBottom(animated: false)]
            }

            // Our own programmatic pin was in flight and content did not shrink / user did not scroll up.
            if let flightH = inFlightTargetContentHeight,
               new.contentHeight >= flightH - 1.0,
               !scrolledUp,
               !isUserInteracting {
                inFlightTargetContentHeight = nil
                return [.pinToBottom(animated: false)]
            }

            if (scrolledUp || isUserInteracting) && new.distanceFromBottom > Self.detachThreshold {
                inFlightTargetContentHeight = nil
                let wasSettling: Bool
                if case .settling = mode {
                    wasSettling = true
                } else {
                    wasSettling = false
                }
                mode = .detached(isFarFromBottom: isFar)
                return wasSettling ? [.cancelSettleTimer] : []
            }

            if new.distanceFromBottom > Self.endEpsilon && !isUserInteracting {
                return [.pinToBottom(animated: false)]
            }

            return []
        }
    }

    public mutating func handleWorkingChanged(isWorking: Bool) -> [ChatAutoScrollEffect] {
        if case .detached = mode {
            return []
        }

        if isWorking {
            if case .settling = mode {
                mode = .following
                return [.cancelSettleTimer, .pinToBottom(animated: false)]
            }
            mode = .following
            return [.pinToBottom(animated: false)]
        }

        if case .following = mode {
            settleGeneration += 1
            mode = .settling(generation: settleGeneration)
            return [.startSettleTimer(generation: settleGeneration, delaySeconds: Self.settleDuration)]
        }

        return []
    }

    public mutating func handleSettleElapsed(generation: Int) -> [ChatAutoScrollEffect] {
        if case .settling(let current) = mode, current == generation {
            mode = .following
        }
        return []
    }

    public mutating func forceFollow(animated: Bool) -> [ChatAutoScrollEffect] {
        var effects: [ChatAutoScrollEffect] = []
        if case .settling = mode {
            effects.append(.cancelSettleTimer)
        }
        mode = .following
        inFlightTargetContentHeight = nil
        effects.append(.pinToBottom(animated: animated))
        return effects
    }

    public mutating func resetForConversationSwitch() -> [ChatAutoScrollEffect] {
        mode = .following
        inFlightTargetContentHeight = nil
        return [.cancelSettleTimer, .pinToBottom(animated: false)]
    }

    public mutating func restoreDetachedPosition(isFarFromBottom: Bool) -> [ChatAutoScrollEffect] {
        mode = .detached(isFarFromBottom: isFarFromBottom)
        inFlightTargetContentHeight = nil
        return [.cancelSettleTimer]
    }
}
