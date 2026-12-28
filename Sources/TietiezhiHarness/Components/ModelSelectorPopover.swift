import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Shared AppKit `NSView` anchor helper so SwiftUI buttons can pop native macOS 26 cascading `NSMenu`s.
@MainActor
final class NativeMenuAnchorBox: ObservableObject {
    weak var anchorView: NSView?
    @Published var isHovered = false
}

struct NativeMenuAnchorView: NSViewRepresentable {
    let box: NativeMenuAnchorBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        box.anchorView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        box.anchorView = nsView
    }
}

@MainActor
final class MenuClosureAction: NSObject {
    let handler: @MainActor () -> Void
    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }
}

@MainActor
final class MenuActionDispatcher: NSObject {
    @objc func invoke(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? MenuClosureAction else { return }
        action.handler()
    }
}

extension NSMenuItem {
    /// Forces `NSMenuItem.image` to display on macOS 27+ (where `preferredImageVisibility`
    /// defaults to `.automatic` and suppresses icons), while remaining compile-safe on older SDKs.
    func forceImageVisible() {
        let sel = NSSelectorFromString("setPreferredImageVisibility:")
        guard responds(to: sel) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        let imp = method(for: sel)
        let fn = unsafeBitCast(imp, to: Setter.self)
        fn(self, sel, 1) // NSMenuItemImageVisibilityVisible
    }
}

/// Pops an `NSMenu` cleanly UPWARD above the anchor control (into the open chat canvas).
@MainActor
func popUpMenuAboveAnchor(_ menu: NSMenu, anchorView: NSView, dispatcher: MenuActionDispatcher) {
    menu.update()
    let menuHeight = max(36, menu.size.height)
    let point: NSPoint
    if anchorView.isFlipped {
        point = NSPoint(x: 0, y: -menuHeight - 6)
    } else {
        point = NSPoint(x: 0, y: anchorView.bounds.height + menuHeight + 6)
    }
    _ = withExtendedLifetime(dispatcher) {
        menu.popUp(positioning: nil, at: point, in: anchorView)
    }
}

/// Native macOS 26 upward-opening cascading model selector:
/// - Renders ONLY explicitly added & enabled vendors (`viewModel.enabledModelVendors`).
/// - Displays crisp 16×16 official `lobe-icons` logos beside every model row.
/// - Hovering any reasoning-capable model natively opens a right-side cascading submenu for Thinking Levels.
public struct ModelSelectorPopover: View {
    public let viewModel: AppViewModel
    public let conversation: Conversation
    public let onOpenSettings: (SettingsTab) -> Void

    @Environment(\.colorScheme) private var colorScheme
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

    private var hasEnabledVendors: Bool {
        !viewModel.enabledModelVendors.isEmpty
    }

    private var isCurrentVendorEnabled: Bool {
        viewModel.isVendorEnabledInModelPicker(conversation.vendor)
    }

    private var currentModel: ModelDescriptor {
        viewModel.modelDescriptor(for: conversation)
    }

    public var body: some View {
        Button {
            presentCascadingMenu()
        } label: {
            HStack(spacing: 6) {
                if hasEnabledVendors && isCurrentVendorEnabled {
                    VendorLogoView(vendor: conversation.vendor, size: 15)

                    Text(currentModel.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if currentModel.supportsThinking && conversation.thinkingLevel != .off {
                        Text(conversation.thinkingLevel.displayName)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Image(systemName: "cpu")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 15, height: 15)

                    Text("选择模型")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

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
        .buttonStyle(.plain)
        .onHover { hovering in anchor.isHovered = hovering }
        .background(NativeMenuAnchorView(box: anchor))
        .help("选择已添加供应商的模型（悬停支持思考的模型可在右侧选择思考等级）")
    }

    private func presentCascadingMenu() {
        guard let anchorView = anchor.anchorView else { return }

        let dispatcher = MenuActionDispatcher()
        let menu = NSMenu(title: "选择模型")
        menu.autoenablesItems = false
        menu.showsStateColumn = true
        menu.appearance = anchorView.effectiveAppearance

        let isDark = colorScheme == .dark
        let vendors = viewModel.enabledModelVendors

        if vendors.isEmpty {
            let emptyItem = NSMenuItem(title: "尚未添加任何模型供应商", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for (vIndex, vendor) in vendors.enumerated() {
                if vIndex > 0 {
                    menu.addItem(.separator())
                }
                let credSource = viewModel.discoveredCredentials[vendor]?.sourceKind.displayName
                let headerTitle = credSource.map { "\(vendor.displayName) · \($0)" } ?? vendor.displayName
                menu.addItem(.sectionHeader(title: headerTitle))

                let customIDs = viewModel.providerConfigs.first { $0.vendor == vendor }?.customModelIDs ?? []
                let models = ModelCatalog.models(for: vendor, customModelIDs: customIDs)
                let icon = VendorLogoView.menuIcon(for: vendor, isDark: isDark, pointSize: 16)

                for model in models {
                    let isSelected = isCurrentVendorEnabled && conversation.vendor == vendor && conversation.modelID == model.id
                    let item = NSMenuItem(title: model.displayName, action: #selector(MenuActionDispatcher.invoke(_:)), keyEquivalent: "")
                    item.target = dispatcher
                    item.image = icon
                    item.forceImageVisible()
                    item.state = isSelected ? .on : .off

                    let defaultThinking = model.supportedThinkingLevels.contains(conversation.thinkingLevel)
                        ? conversation.thinkingLevel
                        : (model.supportedThinkingLevels.last ?? .off)
                    item.representedObject = MenuClosureAction {
                        Task {
                            await viewModel.updateActiveSelection(
                                vendor: vendor,
                                modelID: model.id,
                                thinkingLevel: model.supportsThinking ? defaultThinking : .off
                            )
                        }
                    }

                    if model.supportsThinking {
                        let submenu = NSMenu(title: model.displayName)
                        submenu.autoenablesItems = false
                        submenu.appearance = anchorView.effectiveAppearance
                        submenu.addItem(.sectionHeader(title: "思考等级"))

                        for level in model.supportedThinkingLevels {
                            let subItem = NSMenuItem(
                                title: level.displayName,
                                action: #selector(MenuActionDispatcher.invoke(_:)),
                                keyEquivalent: ""
                            )
                            subItem.target = dispatcher
                            subItem.state = (isSelected && conversation.thinkingLevel == level) ? .on : .off
                            subItem.representedObject = MenuClosureAction {
                                Task {
                                    await viewModel.updateActiveSelection(
                                        vendor: vendor,
                                        modelID: model.id,
                                        thinkingLevel: level
                                    )
                                }
                            }
                            submenu.addItem(subItem)
                        }
                        item.submenu = submenu
                    }

                    menu.addItem(item)
                }
            }
        }

        menu.addItem(.separator())
        let manageItem = NSMenuItem(
            title: vendors.isEmpty ? "添加模型供应商…" : "管理供应商与模型…",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        manageItem.target = dispatcher
        manageItem.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: nil)
        manageItem.forceImageVisible()
        manageItem.representedObject = MenuClosureAction {
            onOpenSettings(.providers)
        }
        menu.addItem(manageItem)

        popUpMenuAboveAnchor(menu, anchorView: anchorView, dispatcher: dispatcher)
    }
}
