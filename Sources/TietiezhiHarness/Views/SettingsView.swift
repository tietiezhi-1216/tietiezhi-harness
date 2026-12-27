import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class SettingsModalUIState: ObservableObject {
    @Published var searchQuery = ""
    @Published var hoveredTab: SettingsTab?
}

/// Antigravity-inspired in-app Settings modal:
/// - Fixed non-collapsible 216px left sidebar with top "搜索设置" box (ZERO sidebar toggle button, ZERO floating titlebar).
/// - Clean two-layer hierarchy: Global ("智能体": 供应商与模型 / Agent / Skills / Tools) + Per-Project ("项目": each project's folders, Skills & Tool overrides).
/// - Clean top-right `✕` close button; zero "诊断与性能" panel and zero manual TCC permission block.
public struct SettingsView: View {
    @Bindable var viewModel: AppViewModel
    let onClose: () -> Void

    @StateObject private var ui = SettingsModalUIState()

    public init(viewModel: AppViewModel, onClose: @escaping () -> Void = {}) {
        self.viewModel = viewModel
        self.onClose = onClose
    }

    private struct GlobalNavItem: Identifiable {
        let id: SettingsTab
        let title: String
        let icon: String
        let keywords: String
    }

    private let globalNavItems: [GlobalNavItem] = [
        GlobalNavItem(id: .providers, title: "供应商与模型", icon: "cpu", keywords: "provider model api key openai claude gemini ollama"),
        GlobalNavItem(id: .agents, title: "Agent", icon: "sparkles", keywords: "agent build plan prompt 提示词 角色"),
        GlobalNavItem(id: .skills, title: "Skills", icon: "book.closed", keywords: "skills 技能 规范 全局"),
        GlobalNavItem(id: .tools, title: "Tools", icon: "wrench.and.screwdriver", keywords: "tools mcp shell file calendar reminder 工具"),
    ]

    private var filteredGlobalItems: [GlobalNavItem] {
        let q = ui.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return globalNavItems }
        return globalNavItems.filter {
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
            // Fixed Non-Collapsible Left Sidebar
            VStack(alignment: .leading, spacing: 0) {
                // Top Search Box (replaces pointless sidebar collapse button!)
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
                .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Layer 1: Global Agent Settings
                        if !filteredGlobalItems.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("全局配置")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 3)

                                ForEach(filteredGlobalItems) { item in
                                    navRow(
                                        tab: item.id,
                                        icon: item.icon,
                                        title: item.title
                                    )
                                }
                            }
                        }

                        // Layer 2: Per-Project Settings (Antigravity layered model!)
                        if !filteredProjects.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("项目")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 3)

                                ForEach(filteredProjects) { project in
                                    navRow(
                                        tab: .project(project.id),
                                        icon: "folder",
                                        title: project.name
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: 216)
            .background(HarnessTheme.subtleSurface)

            Divider().overlay(HarnessTheme.hairlineBorder)

            // Right Spacious Content Area + Top-Right Close Button
            ZStack(alignment: .topTrailing) {
                Group {
                    switch viewModel.selectedSettingsTab {
                    case .providers:
                        ProvidersSettingsPane(viewModel: viewModel)
                    case .agents:
                        AgentsSettingsPane(viewModel: viewModel)
                    case .skills:
                        GlobalSkillsSettingsPane(viewModel: viewModel, onCloseSettings: onClose)
                    case .tools:
                        ToolsSettingsPane(viewModel: viewModel)
                    case .project(let projectID):
                        ProjectSettingsPane(
                            viewModel: viewModel,
                            projectID: projectID,
                            onCloseSettings: onClose
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 10)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
                .padding(.top, 12)
                .padding(.trailing, 14)
                .help("关闭设置 (Esc)")
            }
            .background(HarnessTheme.canvasBackground)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.42), radius: 32, y: 12)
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

// MARK: - Borderless Global Tools Pane (Lazy On-Demand Permissions, Zero Manual Auth Panel)

private struct ToolsSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    private var workspaceTools: [ToolSettingItem] {
        viewModel.toolSettings.filter { $0.category == .workspace || $0.category == .system }
    }

    private var nativeTools: [ToolSettingItem] {
        viewModel.toolSettings.filter { $0.category == .macosNative }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tools")
                        .font(.system(size: 18, weight: .semibold))
                    Text("全局内置工具开关与运行参数；涉及日历、提醒或通知的系统权限仅在实际调用工具时按需触发。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.trailing, 32)

                toolSection(title: "工作区与命令工具", items: workspaceTools)
                toolSection(title: "系统日程与提醒工具", items: nativeTools)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
        .scrollIndicators(.hidden)
    }

    private func toolSection(title: String, items: [ToolSettingItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))

            Divider().overlay(HarnessTheme.hairlineBorder)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(item.displayName)
                                    .font(.system(size: 13, weight: .medium))
                                Text(item.toolID)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            Text(item.description)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { item.isEnabled },
                            set: { val in
                                var updated = item
                                updated.isEnabled = val
                                Task { await viewModel.saveToolSetting(updated) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(HarnessTheme.mintAccent)
                        .controlSize(.small)
                    }

                    if !item.parameters.isEmpty {
                        HStack(spacing: 14) {
                            ForEach(item.parameters.keys.sorted(), id: \.self) { key in
                                HStack(spacing: 6) {
                                    Text(key)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    TextField(key, text: Binding(
                                        get: { item.parameters[key] ?? "" },
                                        set: { newVal in
                                            var updated = item
                                            updated.parameters[key] = newVal
                                            Task { await viewModel.saveToolSetting(updated) }
                                        }
                                    ))
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .frame(width: 130)
                                    .background(HarnessTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                                    )
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.vertical, 4)

                if index < items.count - 1 {
                    Divider().overlay(HarnessTheme.hairlineBorder)
                }
            }
        }
    }
}
