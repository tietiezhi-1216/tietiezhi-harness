import SwiftUI
import TietiezhiHarnessCore

/// Modern macOS sidebar-split Settings window (Linear / Codex / Claude Desktop style),
/// replacing the legacy macOS TabView icon toolbar.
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
        NavItem(id: .agents, title: "Agent 与提示词", icon: "sparkles"),
        NavItem(id: .tools, title: "工具与 macOS", icon: "wrench.and.screwdriver"),
        NavItem(id: .diagnostics, title: "诊断与性能", icon: "gauge.with.dots.needle.67percent"),
    ]

    public var body: some View {
        HStack(spacing: 0) {
            // Left Settings Navigation Sidebar
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    WindowDragArea()
                    HStack(spacing: 8) {
                        Spacer().frame(width: 68)
                        Spacer()
                    }
                }
                .frame(height: 36)

                HStack(spacing: 9) {
                    AppMascotView(size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Tietiezhi Harness")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        Text("偏好设置")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)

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
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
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

                Spacer()

                HStack(spacing: 6) {
                    Circle()
                        .fill(HarnessTheme.mintAccent)
                        .frame(width: 6, height: 6)
                    Text("纯原生 Swift · 零 Electron")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .frame(width: 196)
            .background(HarnessTheme.sidebarBackground)

            Rectangle()
                .fill(HarnessTheme.structuralDivider)
                .frame(width: 1)

            // Right Detail Area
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
        }
        .background(HarnessTheme.canvasBackground)
        .background(WindowChromeConfigurator())
        .ignoresSafeArea(.container, edges: .top)
        .frame(width: 860, height: 580)
    }
}

// MARK: - Tools & macOS Integration Pane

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
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("工具集与 macOS 集成")
                        .font(.system(size: 18, weight: .semibold))
                    Text("默认零审批弹窗直执，所有内置核心工具与系统能力均支持独立开关与参数配置。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                toolCategoryCard(title: "核心工作区工具", items: workspaceTools)
                toolCategoryCard(title: "macOS 原生系统能力", items: macOSTools)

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

                    VStack(spacing: 8) {
                        statusRow("系统日历 (EventKit)", viewModel.macOSStatus.calendarStatus)
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        statusRow("提醒事项 (EventKit)", viewModel.macOSStatus.reminderStatus)
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        statusRow("本地通知 (UserNotifications)", viewModel.macOSStatus.notificationStatus)
                    }
                }
                .harnessCard()
            }
            .padding(24)
        }
    }

    private func toolCategoryCard(title: String, items: [ToolSettingItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))

            VStack(spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.displayName)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(item.toolID)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(HarnessTheme.secondarySurface, in: Capsule())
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
                            HStack(spacing: 12) {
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
                                        .background(HarnessTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 6))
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

                    if index < items.count - 1 {
                        Divider().overlay(HarnessTheme.hairlineBorder)
                    }
                }
            }
        }
        .harnessCard()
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
    }
}

// MARK: - Diagnostics & Benchmarks Pane

private struct DiagnosticsSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("诊断与性能基准")
                                .font(.system(size: 18, weight: .semibold))
                            Text("0 Electron / Node.js")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(HarnessTheme.statusSuccess)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(HarnessTheme.statusSuccess.opacity(0.14), in: Capsule())
                        }
                        Text("实时度量原生 Swift + SQLite WAL 在冷启动、高并发读写、上下文压缩与内存占用上的真实表现。")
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

                if let report = viewModel.lastBenchmarkReport {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        kpiCard(
                            title: "冷启动建库与初始化",
                            value: String(format: "%.2f ms", report.coldOpenAndSeedMs),
                            subtitle: "SQLite WAL + Schema 建表"
                        )
                        kpiCard(
                            title: "并发 WAL 读写吞吐",
                            value: String(format: "%.0f ops/s", report.concurrentReadWriteOpsPerSec),
                            subtitle: "\(report.concurrentSessions) 个并发会话 · \(String(format: "%.1f ms", report.concurrentWriteMs))"
                        )
                        kpiCard(
                            title: "上下文自动压缩延迟",
                            value: String(format: "%.2f ms", report.compactionLatencyMs),
                            subtitle: "已压缩 \(report.compactedMessagesCount) 条历史消息"
                        )
                        kpiCard(
                            title: "常驻内存占用 (RSS)",
                            value: String(format: "%.1f MB", report.residentMemoryMB),
                            subtitle: report.hasNodeOrElectronChildProcess ? "检测到外部运行时" : "纯原生进程 · 无 Electron 子进程"
                        )
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "speedometer")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("尚未运行性能基准")
                            .font(.system(size: 14, weight: .medium))
                        Text("点击右上角「运行基准测试」即可现场实测 SQLite WAL 并发吞吐与内存占用。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
                    .harnessCard()
                }
            }
            .padding(24)
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .harnessCard(padding: 15)
    }
}
