import AppKit
import QuartzCore
import SwiftUI

/// Drives weighted, slightly delayed sidebar drag-resizing and smooth animated
/// collapse/expand transitions on macOS 26's native `NavigationSplitView`.
@MainActor
public final class SidebarMotionController: ObservableObject {
    public let minWidth: CGFloat = 220
    public let maxWidth: CGFloat = 300
    public let collapseTriggerWidth: CGFloat = 140
    public let collapseReleaseWidth: CGFloat = 175

    @Published public var displayedWidth: CGFloat = 244
    @Published public var isDraggingDivider = false
    @Published public var collapseDragProgress: CGFloat = 0
    @Published public var sidebarContentOpacity: Double = 1
    @Published public var sidebarContentOffsetX: CGFloat = 0

    private weak var splitView: NSSplitView?
    private weak var splitViewController: NSSplitViewController?
    private var targetWidth: CGFloat = 244
    private var lastExpandedWidth: CGFloat = 244
    private var lastRawDragWidth: CGFloat = 244
    private var collapseCommittedDuringDrag = false
    nonisolated(unsafe) private var smoothingTimer: Timer?

    public init() {}

    deinit {
        smoothingTimer?.invalidate()
    }

    public var effectiveContentOpacity: Double {
        max(0, min(1, sidebarContentOpacity * (1.0 - 0.35 * Double(collapseDragProgress))))
    }

    public var effectiveContentOffsetX: CGFloat {
        sidebarContentOffsetX - 10.0 * collapseDragProgress
    }

    public func attach(to window: NSWindow?) {
        guard let rootView = window?.contentView else { return }
        if let found = Self.findVerticalSplitView(in: rootView) {
            splitView = found
            splitViewController = found.delegate as? NSSplitViewController
            if let leading = found.arrangedSubviews.first, leading.frame.width >= minWidth {
                let width = min(maxWidth, leading.frame.width)
                if !isDraggingDivider && smoothingTimer == nil {
                    displayedWidth = width
                    targetWidth = width
                    lastExpandedWidth = width
                }
            }
        }
    }

    public func currentSidebarWidth() -> CGFloat {
        if let leading = splitView?.arrangedSubviews.first, leading.frame.width > 1 {
            return leading.frame.width
        }
        return displayedWidth
    }

    public func beginResizeDrag(initialWidth: CGFloat) {
        let clamped = max(minWidth, min(maxWidth, initialWidth))
        displayedWidth = clamped
        targetWidth = clamped
        lastRawDragWidth = clamped
        collapseCommittedDuringDrag = false
        isDraggingDivider = true
        startSmoothingIfNeeded()
    }

    public func updateResizeDrag(
        rawWidth: CGFloat,
        onSyncVisibility: @escaping @MainActor (NavigationSplitViewVisibility) -> Void
    ) {
        guard isDraggingDivider, !collapseCommittedDuringDrag else { return }
        lastRawDragWidth = rawWidth

        if rawWidth < minWidth {
            targetWidth = minWidth
            let progress = min(1, max(0, (minWidth - rawWidth) / (minWidth - collapseTriggerWidth)))
            collapseDragProgress = progress
            if rawWidth <= collapseTriggerWidth {
                collapseCommittedDuringDrag = true
                isDraggingDivider = false
                stopSmoothingTimer()
                setCollapsed(true, onSyncVisibility: onSyncVisibility)
                return
            }
        } else {
            if collapseDragProgress != 0 {
                withAnimation(.easeOut(duration: 0.14)) {
                    collapseDragProgress = 0
                }
            }
            targetWidth = min(maxWidth, rawWidth)
            lastExpandedWidth = targetWidth
        }
        startSmoothingIfNeeded()
    }

    public func endResizeDrag(
        onSyncVisibility: @escaping @MainActor (NavigationSplitViewVisibility) -> Void
    ) {
        guard !collapseCommittedDuringDrag else {
            collapseCommittedDuringDrag = false
            return
        }
        isDraggingDivider = false
        if lastRawDragWidth < collapseReleaseWidth {
            stopSmoothingTimer()
            setCollapsed(true, onSyncVisibility: onSyncVisibility)
        } else {
            if collapseDragProgress != 0 {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                    collapseDragProgress = 0
                }
            }
            startSmoothingIfNeeded()
        }
    }

    public func setCollapsed(
        _ collapsed: Bool,
        onSyncVisibility: @escaping @MainActor (NavigationSplitViewVisibility) -> Void
    ) {
        stopSmoothingTimer()

        if collapsed {
            let current = currentSidebarWidth()
            if current >= minWidth {
                lastExpandedWidth = min(maxWidth, current)
            }
            withAnimation(.easeOut(duration: 0.22)) {
                sidebarContentOpacity = 0
                sidebarContentOffsetX = -18
                collapseDragProgress = 0
            }
        } else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                sidebarContentOpacity = 0
                sidebarContentOffsetX = -16
                collapseDragProgress = 0
            }
        }

        guard let controller = splitViewController,
              let sidebarItem = controller.splitViewItems.first else {
            withAnimation(.spring(response: 0.40, dampingFraction: 0.88)) {
                onSyncVisibility(collapsed ? .detailOnly : .all)
                if !collapsed {
                    sidebarContentOpacity = 1
                    sidebarContentOffsetX = 0
                }
            }
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = collapsed ? 0.36 : 0.38
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            context.allowsImplicitAnimation = true
            sidebarItem.animator().isCollapsed = collapsed
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if collapsed {
                    onSyncVisibility(.detailOnly)
                } else {
                    let restoreWidth = max(self.minWidth, min(self.maxWidth, self.lastExpandedWidth))
                    self.displayedWidth = restoreWidth
                    self.targetWidth = restoreWidth
                    self.splitView?.setPosition(restoreWidth, ofDividerAt: 0)
                    onSyncVisibility(.all)
                }
            }
        })

        if !collapsed {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                    self?.sidebarContentOpacity = 1
                    self?.sidebarContentOffsetX = 0
                }
            }
        }
    }

    public func stopAllTimers() {
        stopSmoothingTimer()
    }

    private func startSmoothingIfNeeded() {
        guard smoothingTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepSmoothing()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        smoothingTimer = timer
    }

    private func stopSmoothingTimer() {
        smoothingTimer?.invalidate()
        smoothingTimer = nil
    }

    private func stepSmoothing() {
        let delta = targetWidth - displayedWidth
        if !isDraggingDivider && abs(delta) < 0.25 {
            displayedWidth = targetWidth
            splitView?.setPosition(displayedWidth, ofDividerAt: 0)
            stopSmoothingTimer()
            return
        }
        displayedWidth += delta * 0.16
        splitView?.setPosition(displayedWidth, ofDividerAt: 0)
    }

    private static func findVerticalSplitView(in root: NSView) -> NSSplitView? {
        var queue: [NSView] = [root]
        var index = 0
        while index < queue.count {
            let current = queue[index]
            index += 1
            if let split = current as? NSSplitView, split.isVertical, split.arrangedSubviews.count >= 2 {
                return split
            }
            queue.append(contentsOf: current.subviews)
        }
        return nil
    }
}

/// Transparent edge drag handle layered along the sidebar's trailing edge so pointer
/// drags drive `SidebarMotionController`'s weighted inertial smoothing instead of raw 1:1 snaps.
struct SidebarResizeHandle: NSViewRepresentable {
    @ObservedObject var motion: SidebarMotionController
    let onSyncVisibility: @MainActor (NavigationSplitViewVisibility) -> Void

    func makeNSView(context: Context) -> SidebarResizeHandleNSView {
        let view = SidebarResizeHandleNSView()
        view.motion = motion
        view.onSyncVisibility = onSyncVisibility
        return view
    }

    func updateNSView(_ nsView: SidebarResizeHandleNSView, context: Context) {
        nsView.motion = motion
        nsView.onSyncVisibility = onSyncVisibility
    }
}

final class SidebarResizeHandleNSView: NSView {
    weak var motion: SidebarMotionController?
    var onSyncVisibility: (@MainActor (NavigationSplitViewVisibility) -> Void)?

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
        motion.attach(to: window)
        dragStartWindowX = event.locationInWindow.x
        dragStartWidth = motion.currentSidebarWidth()
        motion.beginResizeDrag(initialWidth: dragStartWidth)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let motion, let onSyncVisibility else { return }
        let rawWidth = dragStartWidth + (event.locationInWindow.x - dragStartWindowX)
        motion.updateResizeDrag(rawWidth: rawWidth, onSyncVisibility: onSyncVisibility)
    }

    override func mouseUp(with event: NSEvent) {
        guard let motion, let onSyncVisibility else { return }
        motion.endResizeDrag(onSyncVisibility: onSyncVisibility)
    }
}

/// 120Hz critically/gently damped 2nd-order spring integrator for detail-pane recentering.
/// Absorbs sudden horizontal center shifts (sidebar drag / collapse / expand / inspector toggle)
/// and glides logo, title, workspace selector, composer, and chat messages with staggered inertia.
@MainActor
public final class CenterInertiaState: ObservableObject {
    private struct SpringChannel {
        var value: CGFloat = 0
        var velocity: CGFloat = 0
        let stiffness: CGFloat
        let damping: CGFloat

        mutating func addImpulse(_ delta: CGFloat) {
            value = max(-240, min(240, value + delta))
        }

        mutating func step(dt: CGFloat) -> Bool {
            let force = -stiffness * value - damping * velocity
            velocity += force * dt
            value += velocity * dt
            if abs(value) < 0.08 && abs(velocity) < 0.4 {
                value = 0
                velocity = 0
                return false
            }
            return true
        }
    }

    @Published public var logoOffset: CGFloat = 0
    @Published public var titleOffset: CGFloat = 0
    @Published public var metaOffset: CGFloat = 0
    @Published public var composerOffset: CGFloat = 0
    @Published public var messagesOffset: CGFloat = 0

    private var logo = SpringChannel(stiffness: 115, damping: 21)
    private var title = SpringChannel(stiffness: 145, damping: 24)
    private var meta = SpringChannel(stiffness: 175, damping: 26)
    private var composer = SpringChannel(stiffness: 200, damping: 28)
    private var messages = SpringChannel(stiffness: 170, damping: 26)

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
        let clamped = max(-220, min(220, jump))

        logo.addImpulse(clamped)
        title.addImpulse(clamped)
        meta.addImpulse(clamped)
        composer.addImpulse(clamped)
        messages.addImpulse(clamped)
        publishOffsets()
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
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepPhysics()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        physicsTimer = timer
    }

    private func stepPhysics() {
        let now = CACurrentMediaTime()
        let rawDt = lastStepTimestamp.map { now - $0 } ?? (1.0 / 120.0)
        lastStepTimestamp = now
        let dt = CGFloat(min(max(rawDt, 1.0 / 240.0), 1.0 / 30.0))

        let logoActive = logo.step(dt: dt)
        let titleActive = title.step(dt: dt)
        let metaActive = meta.step(dt: dt)
        let composerActive = composer.step(dt: dt)
        let messagesActive = messages.step(dt: dt)
        let active = logoActive || titleActive || metaActive || composerActive || messagesActive

        publishOffsets()
        if !active {
            stop()
        }
    }

    private func publishOffsets() {
        logoOffset = logo.value
        titleOffset = title.value
        metaOffset = meta.value
        composerOffset = composer.value
        messagesOffset = messages.value
    }
}
