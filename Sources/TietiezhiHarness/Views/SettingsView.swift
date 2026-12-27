import SwiftUI
import TietiezhiHarnessCore

/// Native macOS 26/27 borderless Settings window using `NavigationSplitView`.
/// Zero nested cards, zero capsules, authentic Tahoe Liquid Glass sidebar & traffic lights.
public struct SettingsView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var hoveredTab = LocalState<SettingsTab?>(nil)

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    private struct NavItem: Identifiable {
        let id: SettingsTab
        let title: String
        let icon: String
    }

    private let navItems: [NavItem] = [
        NavItem(id: .providers, title: "厂商与凭据", icon: "key.horizontal"),
        NavItem(id: .agents, title: "Agent 与技能", icon: "sparkles"),
        NavItem(id: .tools, title: "工具与 macOS", icon: "wrench.and.screwdriver"),
        NavItem(id: .diagnostics, title: "诊断与性能", icon: "gauge.with.dots.needle.67percent"),
    ]

    public var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 2) {
                    ForEach(navItems) { item in
                        let isSelected = viewModel.selectedSettingsTab == item.id
                        Button {
                            viewModel.selectedSettingsTab = item.id
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .frame(width: 18)
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? HarnessTheme.selectedRowFill
                                            : (hoveredTab.value == item.id ? HarnessTheme.hoverRowFill : Color.clear)
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in hoveredTab.value = hovering ? item.id : nil }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)

                Spacer()

                HStack(spacing: 7) {
                    AppMascotView(size: 18)
                    Text("Tietiezhi Harness")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .navigationSplitViewColumnWidth(min: 176, ideal: 188, max: 210)
        } detail: {
            Group {
                switch viewModel.selectedSettingsTab {
                case .providers:
                    ProvidersSettingsPane(viewModel: viewModel)
                case .agents:
                    AgentsSettingsPane(viewModel: viewModel)
                case .tools:
                    ToolsSettingsPane(viewModel: viewModel)
                case .diagnostics:
                    DiagnosticsSettingsPane(viewModel: viewModel)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(HarnessTheme.canvasBackground)
            .navigationTitle(titleFor(viewModel.selectedSettingsTab))
        }
        .navigationSplitViewStyle(.balanced)
        .frame(width: 860, height: 580)
    }

    private func titleFor(_ tab: SettingsTab) -> String {
        switch tab {
        case .providers: return "厂商与凭据"
        case .agents: return "Agent 与技能"
        case .tools: return "工具与 macOS"
        case .diagnostics: return "诊断与性能"
        }
    }
}

// MARK: - Borderless Tools & macOS Integration Pane

private struct ToolsSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    private var workspaceTools: [ToolSettingItem] {
        viewModel.toolSettings.filter { $0.category == .workspace }
    }

    private var macOSTools: [ToolSettingItem] {
        viewModel.toolSettings.filter { $0.category != .workspace }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("工具集与 macOS 集成")
                        .font(.system(size: 17, weight: .semibold))
                    Text("零审批弹窗直接执行，每个内置工具均可独立开关和调整参数。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                toolSection(title: "核心工作区工具", items: workspaceTools)
                toolSection(title: "macOS 原生系统能力", items: macOSTools)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("系统框架授权状态（按需懒请求）")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("检测并请求授权") {
                            Task { await viewModel.testMacOSIntegrations(requestAccessIfNeeded: true) }
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    statusRow("系统日历 (EventKit)", viewModel.macOSStatus.calendarStatus)
                    Divider().overlay(HarnessTheme.hairlineBorder)
                    statusRow("提醒事项 (EventKit)", viewModel.macOSStatus.reminderStatus)
                    Divider().overlay(HarnessTheme.hairlineBorder)
                    statusRow("本地通知 (UserNotifications)", viewModel.macOSStatus.notificationStatus)
                }
            }
            .padding(24)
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

    private func statusRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Borderless Diagnostics & Benchmarks Pane

private struct DiagnosticsSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("诊断与性能基准")
                                .font(.system(size: 17, weight: .semibold))
                            Text("纯原生 Swift · 0 Electron")
                                .font(.system(size: 11.5))
                                .foregroundStyle(HarnessTheme.statusSuccess)
                        }
                        Text("实时度量 SQLite WAL 并发读写吞吐、冷启动建库、上下文压缩延迟与内存占用。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        Task { await viewModel.runBenchmarks() }
                    } label: {
                        HStack(spacing: 6) {
                            if viewModel.isRunningBenchmark {
                                ProgressView().scaleEffect(0.55)
                            } else {
                                Image(systemName: "play.fill").font(.system(size: 10.5))
                            }
                            Text(viewModel.isRunningBenchmark ? "测试中…" : "运行基准测试")
                        }
                    }
                    .buttonStyle(HarnessPrimaryButtonStyle())
                    .disabled(viewModel.isRunningBenchmark)
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                if let report = viewModel.lastBenchmarkReport {
                    VStack(spacing: 0) {
                        metricRow("冷启动建库与初始化", String(format: "%.2f ms", report.coldOpenAndSeedMs), "SQLite WAL + Schema 建表")
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        metricRow(
                            "并发 WAL 读写吞吐",
                            String(format: "%.0f ops/s", report.concurrentReadWriteOpsPerSec),
                            "\(report.concurrentSessions) 并发会话 · \(String(format: "%.1f ms", report.concurrentWriteMs))"
                        )
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        metricRow(
                            "上下文自动压缩延迟",
                            String(format: "%.2f ms", report.compactionLatencyMs),
                            "已压缩 \(report.compactedMessagesCount) 条早期消息"
                        )
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        metricRow(
                            "进程常驻内存 (RSS)",
                            String(format: "%.1f MB", report.residentMemoryMB),
                            report.hasNodeOrElectronChildProcess ? "检测到外部运行时" : "无 Node.js / Electron 子进程"
                        )
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "speedometer")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("点击右上角「运行基准测试」实时采集原生性能指标")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
                }
            }
            .padding(24)
        }
        .scrollIndicators(.hidden)
    }

    private func metricRow(_ title: String, _ value: String, _ detail: String) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
        }
        .padding(.vertical, 14)
    }
}
