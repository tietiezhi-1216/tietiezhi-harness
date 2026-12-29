import AppKit
import QuartzCore
import SwiftUI

/// Pure SwiftUI 120Hz sidebar motion engine:
/// - Weighted, slightly delayed drag-resizing (`displayedWidth` trails cursor with exponential damping).
/// - Elastic resistance when dragging left past `minWidth`, smoothly collapsing past threshold.
/// - Critically-damped 2nd-order spring animation for BOTH full collapse (`244 -> 0`) and full expand (`0 -> 244`).
/// - Zero AppKit `NSSplitView`/`NSSplitViewController` manipulation (completely crash-free).
/// - Automatically stops its 120Hz timer when settled (0% idle CPU).
@MainActor
public final class SidebarMotionController: ObservableObject {
    public let minWidth: CGFloat = 220
    public let maxWidth: CGFloat = 320
    public let defaultWidth: CGFloat = 244
    public let collapseTriggerWidth: CGFloat = 135
    public let collapseReleaseWidth: CGFloat = 175

    @Published public var displayedWidth: CGFloat = 244
    @Published public var isCollapsed = false
    @Published public var isDraggingDivider = false
    public private(set) var lastExpandedWidth: CGFloat = 244

    private var targetWidth: CGFloat = 244
    private var widthVelocity: CGFloat = 0
    private var lastRawDragWidth: CGFloat = 244
    private var collapseCommittedDuringDrag = false
    private var lastStepTimestamp: TimeInterval?
    nonisolated(unsafe) private var timer: Timer?

    public init(initiallyCollapsed: Bool = false) {
        if initiallyCollapsed {
            self.displayedWidth = 0
            self.targetWidth = 0
            self.isCollapsed = true
        }
    }

    deinit {
        timer?.invalidate()
    }

    /// Keeps inner sidebar layout full-width while sliding out/in during collapse/expand so labels never squish.
    public var innerLayoutWidth: CGFloat {
        max(minWidth, displayedWidth > minWidth ? displayedWidth : lastExpandedWidth)
    }

    public var contentOpacity: Double {
        min(1.0, max(0.0, Double(displayedWidth / minWidth)))
    }

    /// `0` when sidebar is open; smoothly approaches `1` as sidebar slides closed so collapsed restore button
    /// fades in and detail title shifts cleanly past the traffic lights.
    public var collapsedRevealProgress: CGFloat {
        min(1.0, max(0.0, 1.0 - (displayedWidth / 120.0)))
    }

    public func beginResizeDrag() {
        collapseCommittedDuringDrag = false
        isDraggingDivider = true
        widthVelocity = 0
        targetWidth = displayedWidth
        lastRawDragWidth = displayedWidth
        startTimerIfNeeded()
    }

    public func updateResizeDrag(rawWidth: CGFloat, maxAllowedWidth: CGFloat? = nil) {
        guard isDraggingDivider, !collapseCommittedDuringDrag else { return }
        lastRawDragWidth = rawWidth
        let effectiveMax = min(maxWidth, max(minWidth, maxAllowedWidth ?? maxWidth))

        if rawWidth < minWidth {
            // Elastic resistance below minWidth before committing collapse
            targetWidth = max(192, minWidth - (minWidth - rawWidth) * 0.28)
            if rawWidth <= collapseTriggerWidth {
                collapseCommittedDuringDrag = true
                setCollapsed(true)
                return
            }
        } else {
            let clamped = min(effectiveMax, rawWidth)
            targetWidth = clamped
            lastExpandedWidth = clamped
        }
        startTimerIfNeeded()
    }

    public func endResizeDrag() {
        guard !collapseCommittedDuringDrag else {
            collapseCommittedDuringDrag = false
            return
        }
        isDraggingDivider = false
        if lastRawDragWidth < collapseReleaseWidth {
            setCollapsed(true)
        } else {
            targetWidth = max(minWidth, min(maxWidth, lastExpandedWidth))
            startTimerIfNeeded()
        }
    }

    public func setCollapsed(_ collapsed: Bool) {
        isDraggingDivider = false
        if collapsed, displayedWidth >= minWidth {
            lastExpandedWidth = min(maxWidth, displayedWidth)
        }
        isCollapsed = collapsed
        targetWidth = collapsed ? 0 : max(minWidth, min(maxWidth, lastExpandedWidth))
        startTimerIfNeeded()
    }

    public func toggleCollapsed() {
        setCollapsed(!isCollapsed)
    }

    public func stopAllTimers() {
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
        let dt = CGFloat(min(max(rawDt, 1.0 / 240.0), 1.0 / 30.0))

        if isDraggingDivider {
            // Subtle frame-rate-independent exponential drag lag
            let alpha = 1.0 - pow(1.0 - 0.24, dt * 120.0)
            let previous = displayedWidth
            displayedWidth += (targetWidth - displayedWidth) * alpha
            widthVelocity = (displayedWidth - previous) / max(dt, 0.001)
            return
        }

        // Crisp critically-damped 2nd-order spring for smooth collapse & expand (~0.28s)
        let stiffness: CGFloat = 260
        let damping: CGFloat = 32
        let displacement = displayedWidth - targetWidth
        let force = -stiffness * displacement - damping * widthVelocity
        widthVelocity += force * dt
        displayedWidth = max(0, displayedWidth + widthVelocity * dt)

        if abs(displayedWidth - targetWidth) < 0.15 && abs(widthVelocity) < 0.5 {
            displayedWidth = targetWidth
            widthVelocity = 0
            stopAllTimers()
        }
    }
}

/// Transparent divider drag handle strictly centered on the 1px seam between sidebar and detail
/// (never overlapping the sidebar `[◫]` button).
struct SidebarResizeHandle: NSViewRepresentable {
    @ObservedObject var motion: SidebarMotionController
    var maxAllowedWidth: CGFloat? = nil

    func makeNSView(context: Context) -> SidebarResizeHandleNSView {
        let view = SidebarResizeHandleNSView()
        view.motion = motion
        view.maxAllowedWidth = maxAllowedWidth
        return view
    }

    func updateNSView(_ nsView: SidebarResizeHandleNSView, context: Context) {
        nsView.motion = motion
        nsView.maxAllowedWidth = maxAllowedWidth
    }
}

final class SidebarResizeHandleNSView: NSView {
    weak var motion: SidebarMotionController?
    var maxAllowedWidth: CGFloat?
    private var dragStartWindowX: CGFloat = 0
    private var dragStartWidth: CGFloat = 244

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        guard let motion else { return }
        dragStartWindowX = event.locationInWindow.x
        dragStartWidth = motion.displayedWidth
        motion.beginResizeDrag()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let motion else { return }
        let rawWidth = dragStartWidth + (event.locationInWindow.x - dragStartWindowX)
        motion.updateResizeDrag(rawWidth: rawWidth, maxAllowedWidth: maxAllowedWidth)
    }

    override func mouseUp(with event: NSEvent) {
        motion?.endResizeDrag()
    }
}

/// Transparent divider drag handle for the right workspace panel (Files/Editor or Built-in Browser).
struct RightPanelResizeHandle: NSViewRepresentable {
    let currentWidth: @MainActor () -> CGFloat
    let onUpdateWidth: @MainActor (CGFloat) -> Void

    func makeNSView(context: Context) -> RightPanelResizeHandleNSView {
        let view = RightPanelResizeHandleNSView()
        view.currentWidth = currentWidth
        view.onUpdateWidth = onUpdateWidth
        return view
    }

    func updateNSView(_ nsView: RightPanelResizeHandleNSView, context: Context) {
        nsView.currentWidth = currentWidth
        nsView.onUpdateWidth = onUpdateWidth
    }
}

final class RightPanelResizeHandleNSView: NSView {
    var currentWidth: (@MainActor () -> CGFloat)?
    var onUpdateWidth: (@MainActor (CGFloat) -> Void)?
    private var dragStartWindowX: CGFloat = 0
    private var dragStartWidth: CGFloat = 480

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartWindowX = event.locationInWindow.x
        dragStartWidth = currentWidth?() ?? 480
    }

    override func mouseDragged(with event: NSEvent) {
        let delta = dragStartWindowX - event.locationInWindow.x
        onUpdateWidth?(dragStartWidth + delta)
    }
}

/// Transparent horizontal drag handle for resizing the bottom terminal drawer without AppKit `VSplitView`.
struct TerminalResizeHandle: NSViewRepresentable {
    let currentHeight: @MainActor () -> CGFloat
    let onUpdateHeight: @MainActor (CGFloat) -> Void

    func makeNSView(context: Context) -> TerminalResizeHandleNSView {
        let view = TerminalResizeHandleNSView()
        view.currentHeight = currentHeight
        view.onUpdateHeight = onUpdateHeight
        return view
    }

    func updateNSView(_ nsView: TerminalResizeHandleNSView, context: Context) {
        nsView.currentHeight = currentHeight
        nsView.onUpdateHeight = onUpdateHeight
    }
}

final class TerminalResizeHandleNSView: NSView {
    var currentHeight: (@MainActor () -> CGFloat)?
    var onUpdateHeight: (@MainActor (CGFloat) -> Void)?
    private var dragStartWindowY: CGFloat = 0
    private var dragStartHeight: CGFloat = 240

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartWindowY = event.locationInWindow.y
        dragStartHeight = currentHeight?() ?? 240
    }

    override func mouseDragged(with event: NSEvent) {
        let delta = event.locationInWindow.y - dragStartWindowY
        onUpdateHeight?(dragStartHeight + delta)
    }
}

/// Native macOS 26 behind-window sidebar vibrancy matching authentic Tahoe translucency.
struct SidebarMaterialBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != .sidebar {
            nsView.material = .sidebar
        }
    }
}

/// Single unified 120Hz damped-spring inertia channel for the right detail canvas.
/// Keeps logo, greeting text, workspace selector, composer, and messages locked together
/// as ONE cohesive unit that glides smoothly with gentle lag when the sidebar resizes or toggles.
@MainActor
public final class CenterInertiaState: ObservableObject {
    @Published public var contentOffset: CGFloat = 0

    private var value: CGFloat = 0
    private var velocity: CGFloat = 0
    private let stiffness: CGFloat = 290
    private let damping: CGFloat = 34

    private var lastMidX: CGFloat?
    private var lastStepTimestamp: TimeInterval?
    nonisolated(unsafe) private var physicsTimer: Timer?

    public init() {}

    deinit {
        physicsTimer?.invalidate()
    }

    public func handleMidXChange(_ newMidX: CGFloat) {
        guard let previous = lastMidX else {
            lastMidX = newMidX
            return
        }
        lastMidX = newMidX
        let jump = previous - newMidX
        guard abs(jump) > 0.5 else { return }
        let clamped = max(-90, min(90, jump * 0.45))
        value = max(-100, min(100, value + clamped))
        contentOffset = value
        startPhysicsIfNeeded()
    }

    public func stop() {
        physicsTimer?.invalidate()
        physicsTimer = nil
        lastStepTimestamp = nil
    }

    private func startPhysicsIfNeeded() {
        guard physicsTimer == nil else { return }
        lastStepTimestamp = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepPhysics()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        physicsTimer = t
    }

    private func stepPhysics() {
        let now = CACurrentMediaTime()
        let rawDt = lastStepTimestamp.map { now - $0 } ?? (1.0 / 120.0)
        lastStepTimestamp = now
        let dt = CGFloat(min(max(rawDt, 1.0 / 240.0), 1.0 / 30.0))

        let force = -stiffness * value - damping * velocity
        velocity += force * dt
        value += velocity * dt

        if abs(value) < 0.08 && abs(velocity) < 0.4 {
            value = 0
            velocity = 0
            contentOffset = 0
            stop()
            return
        }
        contentOffset = value
    }
}
