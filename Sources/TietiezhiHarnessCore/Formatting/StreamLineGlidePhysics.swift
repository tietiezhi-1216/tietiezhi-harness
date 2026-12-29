import Foundation

/// Critically damped 2nd-order vertical spring for smooth upward line-wrap gliding during live
/// streaming. Absorbs positive content-height deltas (`Δh`) on the exact frame a line wraps and
/// glides them smoothly back to `0` with zero overshoot (zero bounce).
public struct StreamLineGlidePhysics: Sendable {
    public static let stiffness: Double = 220.0
    public static let damping: Double = 29.7
    public static let maxOffset: Double = 180.0
    public static let settleEpsilon: Double = 0.15
    public static let velocityEpsilon: Double = 0.5

    public private(set) var offsetY: Double = 0.0
    public private(set) var velocityY: Double = 0.0

    public init() {}

    public var isSettled: Bool {
        abs(offsetY) < Self.settleEpsilon && abs(velocityY) < Self.velocityEpsilon
    }

    /// Absorbs a positive layout height increase (`Δh > 1pt`), clamping total lag to `maxOffset`
    /// while preserving existing velocity so rapid consecutive wraps blend into one continuous glide.
    public mutating func absorbGrowth(_ deltaHeight: Double) {
        guard deltaHeight > 1.0 else { return }
        offsetY = min(Self.maxOffset, max(0.0, offsetY) + deltaHeight)
    }

    /// Advances the spring by `dt` seconds. Returns `true` while still moving, `false` once settled.
    @discardableResult
    public mutating func step(dt: Double) -> Bool {
        let clampedDt = min(max(dt, 1.0 / 240.0), 1.0 / 30.0)
        let force = -Self.stiffness * offsetY - Self.damping * velocityY
        velocityY += force * clampedDt
        offsetY += velocityY * clampedDt

        // Critically damped zero-bounce clamp: never overshoot past 0.
        if offsetY <= 0.0 {
            offsetY = 0.0
            velocityY = 0.0
            return false
        }

        if abs(offsetY) < Self.settleEpsilon && abs(velocityY) < Self.velocityEpsilon {
            offsetY = 0.0
            velocityY = 0.0
            return false
        }

        return true
    }

    public mutating func snapToZero() {
        offsetY = 0.0
        velocityY = 0.0
    }
}
