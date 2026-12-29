import AppKit
import QuartzCore
import SwiftUI
import TietiezhiHarnessCore

/// Compact native macOS 27 Liquid Glass in-composer Agent selector (`Tietiezhi` default + `Builder` / `Planner` / `Scout` / `Keeper` / `Courier` + custom user agents).
/// Uses native `NSMenu` Liquid Glass chrome with `showsStateColumn = false` (no checkmarks, no dividers),
/// translucent background selection, and a 120Hz Core Animation left-to-right sweep-light shimmer on the active agent.
public struct AgentModeSelector: View {
    public let viewModel: AppViewModel
    public let conversation: Conversation
    public let onOpenSettings: (SettingsTab) -> Void

    @StateObject private var anchor = NativeMenuAnchorBox()

    public init(
        viewModel: AppViewModel,
        conversation: Conversation,
        onOpenSettings: @escaping (SettingsTab) -> Void = { _ in }
    ) {
        self.viewModel = viewModel
        self.conversation = conversation
        self.onOpenSettings = onOpenSettings
    }

    private var activeAgent: AgentProfile {
        if let match = viewModel.agents.first(where: { $0.id == conversation.agentID }) {
            return match
        }
        return viewModel.agents.first ?? AgentProfile.builtInPresets[0]
    }

    public var body: some View {
        Button {
            presentMenu()
        } label: {
            HStack(spacing: 5) {
                AgentAvatarView(agent: activeAgent, size: 18)

                Text(activeAgent.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Image(systemName: "chevron.up")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(anchor.isHovered ? HarnessTheme.hoverRowFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover { hovering in anchor.isHovered = hovering }
        .background(NativeMenuAnchorView(box: anchor))
        .help("切换智能体（对话进行中亦可随时切换）")
    }

    private func presentMenu() {
        guard let anchorView = anchor.anchorView else { return }

        let dispatcher = MenuActionDispatcher()
        let menu = NSMenu(title: "智能体")
        menu.autoenablesItems = false
        menu.showsStateColumn = false
        menu.appearance = anchorView.effectiveAppearance

        let boldFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let maxNameWidth = viewModel.agents.map {
            ($0.name as NSString).size(withAttributes: [.font: boldFont]).width
        }.max() ?? 64
        let menuWidth = ceil(max(138, min(184, maxNameWidth + 58)))
        menu.minimumWidth = menuWidth

        // Compact header with quiet top-right settings icon (no divider, no footer row)
        let headerItem = NSMenuItem()
        let headerView = AgentMenuHeaderNSView(width: menuWidth) {
            onOpenSettings(.agents)
        }
        headerItem.view = headerView
        menu.addItem(headerItem)

        for agent in viewModel.agents {
            let isSelected = agent.id == activeAgent.id
            let icon = AgentAvatarView.menuIcon(for: agent, pointSize: 18)
                ?? NSImage(systemSymbolName: agent.resolvedAvatarPreset.fallbackSymbol, accessibilityDescription: nil)
            let swatch = agent.resolvedAvatarRecipe.bodyTone.swatchRGB
            let tintColor = NSColor(srgbRed: swatch.r, green: swatch.g, blue: swatch.b, alpha: 1.0)

            let item = NSMenuItem(title: agent.name, action: nil, keyEquivalent: "")
            let rowView = AgentMenuRowNSView(
                title: agent.name,
                summary: agent.summary,
                icon: icon,
                tintColor: tintColor,
                isSelected: isSelected,
                width: menuWidth
            ) {
                Task {
                    await viewModel.updateActiveSelection(agentID: agent.id)
                }
            }
            item.view = rowView
            menu.addItem(item)
        }

        popUpMenuAboveAnchor(menu, anchorView: anchorView, dispatcher: dispatcher)
    }
}

// MARK: - Native Liquid Glass NSMenu Custom Views

private final class AgentMenuHeaderNSView: NSView {
    private let titleLabel = NSTextField(labelWithString: "智能体")
    private let manageButton: AgentMenuIconButtonNSView

    override var isFlipped: Bool { true }

    init(width: CGFloat, onManage: @escaping @MainActor () -> Void) {
        self.manageButton = AgentMenuIconButtonNSView(
            symbolName: "slider.horizontal.3",
            toolTip: "管理智能体",
            onClick: onManage
        )
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 24))
        autoresizingMask = [.width]

        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = NSColor.secondaryLabelColor.withAlphaComponent(0.85)
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        addSubview(titleLabel)
        addSubview(manageButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        titleLabel.sizeToFit()
        let labelH = titleLabel.frame.height
        titleLabel.frame = NSRect(
            x: 13,
            y: round((bounds.height - labelH) * 0.5) + 1,
            width: max(40, bounds.width - 44),
            height: labelH
        )
        manageButton.frame = NSRect(
            x: bounds.width - 28,
            y: round((bounds.height - 20) * 0.5),
            width: 20,
            height: 20
        )
    }
}

private final class AgentMenuIconButtonNSView: NSView {
    private let iconView = NSImageView()
    private let hoverLayer = CALayer()
    private let onClick: @MainActor () -> Void
    private var isHovered = false
    private var isPressed = false

    override var isFlipped: Bool { true }

    init(symbolName: String, toolTip: String, onClick: @escaping @MainActor () -> Void) {
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        self.toolTip = toolTip
        wantsLayer = true

        hoverLayer.cornerRadius = 6
        hoverLayer.cornerCurve = .continuous
        layer?.addSublayer(hoverLayer)

        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: toolTip)?
            .withSymbolConfiguration(config)
        iconView.imageScaling = .scaleNone
        iconView.contentTintColor = .tertiaryLabelColor
        addSubview(iconView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hoverLayer.frame = bounds
        CATransaction.commit()
        iconView.frame = bounds
        refreshAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refreshAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        refreshAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        refreshAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(point)
        isPressed = false
        refreshAppearance()
        guard inside else { return }
        enclosingMenuItem?.menu?.cancelTracking()
        onClick()
    }

    private func refreshAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if isPressed {
                hoverLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
                iconView.contentTintColor = .labelColor
            } else if isHovered {
                hoverLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.09).cgColor
                iconView.contentTintColor = .labelColor
            } else {
                hoverLayer.backgroundColor = NSColor.clear.cgColor
                iconView.contentTintColor = .tertiaryLabelColor
            }
            CATransaction.commit()
        }
    }
}

private final class AgentMenuRowNSView: NSView {
    private static let shimmerAnimationKey = "tietiezhi.agentMenu.textSweepLight"
    private static let restingLocations: [NSNumber] = [-0.65, -0.40, -0.20, 0.0, 0.25]
    private static let endingLocations: [NSNumber] = [0.75, 1.00, 1.20, 1.40, 1.65]

    private let titleText: String
    private let titleFont: NSFont
    private let tintColor: NSColor
    private let isSelected: Bool
    private let onSelect: @MainActor () -> Void

    private let pillLayer = CALayer()
    private let tintLayer = CALayer()
    private let textShimmerLayer = CAGradientLayer()
    private let textMaskLayer = CALayer()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")

    private var isHovered = false
    private var isPressed = false
    private var lastMaskSize: CGSize = .zero
    private var lastMaskScale: CGFloat = 0

    override var isFlipped: Bool { true }

    init(
        title: String,
        summary: String,
        icon: NSImage?,
        tintColor: NSColor,
        isSelected: Bool,
        width: CGFloat,
        onSelect: @escaping @MainActor () -> Void
    ) {
        self.titleText = title
        self.titleFont = NSFont.systemFont(ofSize: 13, weight: isSelected ? .semibold : .regular)
        self.tintColor = tintColor
        self.isSelected = isSelected
        self.onSelect = onSelect
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 28))
        autoresizingMask = [.width]
        toolTip = summary
        wantsLayer = true

        pillLayer.cornerRadius = 8
        pillLayer.cornerCurve = .continuous
        pillLayer.masksToBounds = true
        layer?.addSublayer(pillLayer)

        if isSelected {
            pillLayer.addSublayer(tintLayer)
        }

        iconView.image = icon
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = titleFont
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.isHidden = isSelected
        addSubview(titleLabel)

        if isSelected {
            textShimmerLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
            textShimmerLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
            textShimmerLayer.locations = Self.restingLocations
            textShimmerLayer.mask = textMaskLayer
            layer?.addSublayer(textShimmerLayer)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            refreshAppearance()
            rebuildTextMaskIfNeeded()
            startTextShimmerIfNeeded(forceRestart: true)
        } else {
            textShimmerLayer.removeAnimation(forKey: Self.shimmerAnimationKey)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    override func layout() {
        super.layout()
        let pillRect = bounds.insetBy(dx: 5, dy: 1)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pillLayer.frame = pillRect
        if isSelected {
            tintLayer.frame = pillLayer.bounds
        }
        CATransaction.commit()

        iconView.frame = NSRect(
            x: pillRect.minX + 8,
            y: round((bounds.height - 18) * 0.5),
            width: 18,
            height: 18
        )

        titleLabel.sizeToFit()
        let labelH = titleLabel.frame.height
        let labelX = iconView.frame.maxX + 7
        let availableW = max(20, pillRect.maxX - labelX - 8)
        titleLabel.frame = NSRect(
            x: labelX,
            y: round((bounds.height - labelH) * 0.5),
            width: availableW,
            height: labelH
        )

        if isSelected {
            let measured = (titleText as NSString).size(withAttributes: [.font: titleFont])
            let textW = min(max(16, availableW - 2), ceil(measured.width) + 2)
            let textH = ceil(measured.height)
            let shimmerFrame = NSRect(
                x: labelX + 2,
                y: round((bounds.height - textH) * 0.5),
                width: textW,
                height: textH
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            textShimmerLayer.frame = shimmerFrame
            textMaskLayer.frame = textShimmerLayer.bounds
            CATransaction.commit()
            rebuildTextMaskIfNeeded()
        }

        refreshAppearance()
        if window != nil {
            startTextShimmerIfNeeded(forceRestart: false)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refreshAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        refreshAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        refreshAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(point)
        isPressed = false
        refreshAppearance()
        guard inside else { return }
        enclosingMenuItem?.menu?.cancelTracking()
        onSelect()
    }

    private func refreshAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if isSelected {
                let baseAlpha: CGFloat = isPressed ? 0.14 : (isHovered ? 0.11 : 0.08)
                let baseColor = isDark
                    ? NSColor.white.withAlphaComponent(baseAlpha)
                    : NSColor.black.withAlphaComponent(isPressed ? 0.09 : 0.05)
                pillLayer.backgroundColor = baseColor.cgColor
                pillLayer.borderWidth = 0.5
                pillLayer.borderColor = NSColor.white.withAlphaComponent(isDark ? 0.16 : 0.52).cgColor

                tintLayer.backgroundColor = tintColor.withAlphaComponent(isDark ? 0.16 : 0.15).cgColor

                let baseText = NSColor.labelColor.withAlphaComponent(isDark ? 0.72 : 0.82).cgColor
                let peakText = isDark
                    ? NSColor.white.cgColor
                    : NSColor.white.withAlphaComponent(0.92).cgColor
                textShimmerLayer.colors = [baseText, baseText, peakText, baseText, baseText]
            } else if isPressed {
                pillLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
                pillLayer.borderWidth = 0
            } else if isHovered {
                pillLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
                pillLayer.borderWidth = 0
            } else {
                pillLayer.backgroundColor = NSColor.clear.cgColor
                pillLayer.borderWidth = 0
            }
            CATransaction.commit()
        }
    }

    private func rebuildTextMaskIfNeeded() {
        guard isSelected else { return }
        let size = textShimmerLayer.bounds.size
        guard size.width > 1, size.height > 1 else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        if abs(size.width - lastMaskSize.width) < 0.5,
           abs(size.height - lastMaskSize.height) < 0.5,
           abs(scale - lastMaskScale) < 0.01 {
            return
        }
        lastMaskSize = size
        lastMaskScale = scale

        let pixelW = max(1, Int(ceil(size.width * scale)))
        let pixelH = max(1, Int(ceil(size.height * scale)))
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: scale, y: -scale)

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph,
        ]
        NSAttributedString(string: titleText, attributes: attrs).draw(
            with: NSRect(origin: .zero, size: size),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
        NSGraphicsContext.restoreGraphicsState()

        if let maskImage = ctx.makeImage() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            textShimmerLayer.contentsScale = scale
            textMaskLayer.contentsScale = scale
            textMaskLayer.frame = textShimmerLayer.bounds
            textMaskLayer.contents = maskImage
            CATransaction.commit()
        }
    }

    private func startTextShimmerIfNeeded(forceRestart: Bool) {
        guard isSelected else { return }
        if !forceRestart, textShimmerLayer.animation(forKey: Self.shimmerAnimationKey) != nil {
            return
        }

        let sweep = CABasicAnimation(keyPath: "locations")
        sweep.fromValue = Self.restingLocations
        sweep.toValue = Self.endingLocations
        sweep.beginTime = 0.08
        sweep.duration = 1.15
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        let group = CAAnimationGroup()
        group.animations = [sweep]
        group.duration = 2.50
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false

        textShimmerLayer.removeAnimation(forKey: Self.shimmerAnimationKey)
        textShimmerLayer.add(group, forKey: Self.shimmerAnimationKey)
    }
}
