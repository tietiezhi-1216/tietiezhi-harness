import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class SettingsModalUIState: ObservableObject {
    @Published var searchQuery = ""
    @Published var hoveredTab: SettingsTab?
}

/// Antigravity-inspired spacious in-app Settings modal:
/// - Fixed non-collapsible 224px left sidebar with subtle rounded-corner "搜索设置" box and pure surface-tone transition (ZERO middle divider).
/// - Edge-to-edge scrolling right content area with centered 640px column and soft 24pt top fade gradient.
/// - Clean hierarchy: 偏好设置 (常规 / 通知) + 全局配置 (供应商 / 智能体 / 技能 / MCP 与工具) + 项目.
public struct SettingsView: View {
    @Bindable var viewModel: AppViewModel
    let onClose: () -> Void

    @StateObject private var ui = SettingsModalUIState()

    public init(viewModel: AppViewModel, onClose: @escaping () -> Void = {}) {
        self.viewModel = viewModel
        self.onClose = onClose
    }

    private struct NavItem: Identifiable {
        let id: SettingsTab
        let title: String
        let icon: String
        let keywords: String
    }

    private let preferenceItems: [NavItem] = [
        NavItem(id: .general, title: "常规", icon: "gearshape", keywords: "general title model shortcut browser tps ttft update 常规 标题 模型 快捷键 浏览器 速率 首字 更新"),
        NavItem(id: .notifications, title: "通知", icon: "bell", keywords: "notification sound volume alert 通知 声音 提示音 音量"),
    ]

    private let globalNavItems: [NavItem] = [
        NavItem(id: .providers, title: "供应商", icon: "cpu", keywords: "provider model api key openai claude gemini ollama 供应商 模型"),
        NavItem(id: .agents, title: "智能体", icon: "sparkles", keywords: "agent build plan scout keeper courier prompt 智能体 提示词 角色"),
        NavItem(id: .skills, title: "技能", icon: "book.closed", keywords: "skills 技能 规范 全局"),
        NavItem(id: .mcpTools, title: "MCP 与工具", icon: "wrench.and.screwdriver", keywords: "mcp tools shell file web notes mail server 工具 服务器"),
    ]

    private let aboutItems: [NavItem] = [
        NavItem(id: .about, title: "关于", icon: "info.circle", keywords: "about version build update release changelog license github 关于 版本 更新 日志 开源 协议"),
    ]

    private var filteredPreferenceItems: [NavItem] { filterItems(preferenceItems) }
    private var filteredGlobalItems: [NavItem] { filterItems(globalNavItems) }
    private var filteredAboutItems: [NavItem] { filterItems(aboutItems) }

    private func filterItems(_ items: [NavItem]) -> [NavItem] {
        let q = ui.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter {
            $0.title.lowercased().contains(q) || $0.keywords.lowercased().contains(q)
        }
    }

    private var filteredProjects: [SidebarProject] {
        let q = ui.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ordered = viewModel.displayedSidebarProjects
        guard !q.isEmpty else { return ordered }
        return ordered.filter {
            $0.name.lowercased().contains(q) || $0.primaryPath.lowercased().contains(q)
        }
    }

    public var body: some View {
        HStack(spacing: 0) {
            // Fixed Non-Collapsible Left Sidebar (separated by surface tone only — ZERO divider line)
            VStack(alignment: .leading, spacing: 0) {
                // Subtle Rounded Search Bar
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                    TextField("搜索设置", text: $ui.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !ui.searchQuery.isEmpty {
                        Button {
                            ui.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HarnessTheme.canvasBackground.opacity(0.65))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                )
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 14)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if !filteredPreferenceItems.isEmpty {
                            navSection(title: "偏好设置", items: filteredPreferenceItems)
                        }

                        if !filteredGlobalItems.isEmpty {
                            navSection(title: "全局配置", items: filteredGlobalItems)
                        }

                        if !filteredProjects.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("项目")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 3)

                                ForEach(filteredProjects) { project in
                                    projectNavRow(project: project)
                                }
                            }
                        }

                        if !filteredAboutItems.isEmpty {
                            navSection(title: "应用", items: filteredAboutItems)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: 224)
            .background(HarnessTheme.subtleSurface)

            // Right Spacious Centered Content Area (edge-to-edge ScrollView + subtle top gradient fade)
            ZStack(alignment: .topTrailing) {
                Group {
                    switch viewModel.selectedSettingsTab {
                    case .general:
                        GeneralSettingsPane(viewModel: viewModel)
                    case .notifications:
                        NotificationSettingsPane(viewModel: viewModel)
                    case .providers:
                        ProvidersSettingsPane(viewModel: viewModel)
                    case .agents:
                        AgentsSettingsPane(viewModel: viewModel)
                    case .skills:
                        GlobalSkillsSettingsPane(viewModel: viewModel, onCloseSettings: onClose)
                    case .mcpTools:
                        MCPAndToolsSettingsPane(viewModel: viewModel)
                    case .project(let projectID):
                        ProjectSettingsPane(
                            viewModel: viewModel,
                            projectID: projectID,
                            onCloseSettings: onClose
                        )
                    case .about:
                        AboutSettingsPane(viewModel: viewModel)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Soft top gradient fade so scrolled text glides smoothly behind the top edge
                LinearGradient(
                    colors: [HarnessTheme.canvasBackground, HarnessTheme.canvasBackground.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 24)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
                .padding(.top, 14)
                .padding(.trailing, 16)
                .help("关闭设置 (Esc)")
            }
            .background(HarnessTheme.canvasBackground)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.42), radius: 34, y: 12)
    }

    private func navSection(title: String, items: [NavItem]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 10)
                .padding(.bottom, 3)

            ForEach(items) { item in
                navRow(tab: item.id, icon: item.icon, title: item.title)
            }
        }
    }

    private func navRow(tab: SettingsTab, icon: String, title: String) -> some View {
        let isSelected = viewModel.selectedSettingsTab == tab
        return Button {
            viewModel.selectedSettingsTab = tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: 16, height: 16, alignment: .center)
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if tab == .about && viewModel.updateController.availableRelease != nil {
                    Circle()
                        .fill(HarnessTheme.mintAccent)
                        .frame(width: 6, height: 6)
                        .help("有可用更新")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? HarnessTheme.selectedRowFill
                            : (ui.hoveredTab == tab ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in ui.hoveredTab = hovering ? tab : nil }
    }

    private func projectNavRow(project: SidebarProject) -> some View {
        let tab = SettingsTab.project(project.id)
        let isSelected = viewModel.selectedSettingsTab == tab
        return Button {
            viewModel.selectedSettingsTab = tab
        } label: {
            HStack(spacing: 8) {
                MaterialFolderIcon(isOpen: isSelected, size: 14)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: 16, height: 16, alignment: .center)
                Text(project.name)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? HarnessTheme.selectedRowFill
                            : (ui.hoveredTab == tab ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in ui.hoveredTab = hovering ? tab : nil }
    }
}
