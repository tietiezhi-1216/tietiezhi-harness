import SwiftUI
import TietiezhiHarnessCore

/// General Settings pane (`常规`):
/// - Conversation title generation model (selected from configured providers, or follow active model).
/// - Message submission shortcut (`Enter` vs `⌘+Enter`).
/// - Built-in browser default home page (blank = native Start Page).
/// Uses clean divider-free surface rows matching Antigravity's calm layout.
struct GeneralSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    private var selectedTitleModelLabel: String {
        guard let vendor = viewModel.generalPreferences.titleVendor,
              let modelID = viewModel.generalPreferences.titleModelID,
              !modelID.isEmpty else {
            return "跟随当前对话模型"
        }
        let customIDs = viewModel.providerConfigs.first { $0.vendor == vendor }?.customModelIDs ?? []
        let desc = ModelCatalog.model(id: modelID, vendor: vendor, customModelIDs: customIDs)
        return "\(vendor.displayName) · \(desc.displayName)"
    }

    var body: some View {
        SettingsPageTemplate(
            title: "常规",
            subtitle: "管理标题生成模型、输入快捷键与默认行为。"
        ) {
            // Section 1: 对话标题生成
            VStack(alignment: .leading, spacing: 8) {
                Text("对话标题")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("自动生成对话标题")
                                .font(.system(size: 13, weight: .medium))
                            Text("首轮回复完成后，自动根据上下文为新对话生成简短标题。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { viewModel.generalPreferences.autoGenerateTitle },
                            set: { val in
                                viewModel.generalPreferences.autoGenerateTitle = val
                                viewModel.saveGeneralPreferences()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(HarnessTheme.mintAccent)
                        .controlSize(.small)
                    }
                }

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("标题生成模型")
                                .font(.system(size: 13, weight: .medium))
                            Text("可从已启用的供应商中指定轻量快速模型专门用于生成对话标题。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        if viewModel.availableTitleModels.isEmpty {
                            Button("前往添加供应商") {
                                viewModel.selectedSettingsTab = .providers
                            }
                            .buttonStyle(HarnessSecondaryButtonStyle())
                        } else {
                            Menu {
                                Button {
                                    viewModel.generalPreferences.titleVendor = nil
                                    viewModel.generalPreferences.titleModelID = nil
                                    viewModel.saveGeneralPreferences()
                                } label: {
                                    HStack {
                                        Text("跟随当前对话模型")
                                        if viewModel.generalPreferences.titleVendor == nil {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }

                                Divider()

                                ForEach(viewModel.enabledModelVendors) { vendor in
                                    let customIDs = viewModel.providerConfigs.first { $0.vendor == vendor }?.customModelIDs ?? []
                                    let models = ModelCatalog.models(for: vendor, customModelIDs: customIDs)
                                    Section(vendor.displayName) {
                                        ForEach(models) { model in
                                            Button {
                                                viewModel.generalPreferences.titleVendor = vendor
                                                viewModel.generalPreferences.titleModelID = model.id
                                                viewModel.saveGeneralPreferences()
                                            } label: {
                                                HStack {
                                                    Text(model.displayName)
                                                    if viewModel.generalPreferences.titleVendor == vendor
                                                        && viewModel.generalPreferences.titleModelID == model.id {
                                                        Image(systemName: "checkmark")
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if let vendor = viewModel.generalPreferences.titleVendor {
                                        VendorLogoView(vendor: vendor, size: 14)
                                    }
                                    Text(selectedTitleModelLabel)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(HarnessTheme.canvasBackground.opacity(0.8))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(!viewModel.generalPreferences.autoGenerateTitle)
                            .opacity(viewModel.generalPreferences.autoGenerateTitle ? 1.0 : 0.45)
                        }
                    }
                }
            }

            // Section 2: 对话与浏览器
            VStack(alignment: .leading, spacing: 8) {
                Text("对话与浏览器")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("工具展开详细程度")
                                .font(.system(size: 13, weight: .medium))
                            Text(viewModel.generalPreferences.toolDetailMode.description)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 2) {
                            ForEach(ToolDetailMode.allCases) { mode in
                                let active = viewModel.generalPreferences.toolDetailMode == mode
                                Button {
                                    viewModel.generalPreferences.toolDetailMode = mode
                                    viewModel.saveGeneralPreferences()
                                } label: {
                                    Text(mode.displayName)
                                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? .primary : .secondary)
                                        .padding(.horizontal, 10)
                                        .frame(height: 26)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(active ? HarnessTheme.selectedRowFill : Color.clear)
                                        )
                                }
                                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                            }
                        }
                        .padding(2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(HarnessTheme.canvasBackground.opacity(0.85))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                        )
                    }
                }

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("生成速率（t/s）计算方式")
                                .font(.system(size: 13, weight: .medium))
                            Text(viewModel.generalPreferences.tpsCalculationMode.description)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 2) {
                            ForEach(TPSCalculationMode.allCases) { mode in
                                let active = viewModel.generalPreferences.tpsCalculationMode == mode
                                Button {
                                    viewModel.generalPreferences.tpsCalculationMode = mode
                                    viewModel.saveGeneralPreferences()
                                } label: {
                                    Text(mode.displayName)
                                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? .primary : .secondary)
                                        .padding(.horizontal, 10)
                                        .frame(height: 26)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(active ? HarnessTheme.selectedRowFill : Color.clear)
                                        )
                                }
                                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                            }
                        }
                        .padding(2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(HarnessTheme.canvasBackground.opacity(0.85))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                        )
                    }
                }

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("发送消息快捷键")
                                .font(.system(size: 13, weight: .medium))
                            Text("Enter 直接发送（Shift+Enter 换行），或切换为 ⌘+Enter 发送。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 2) {
                            ForEach(SendKeyBehavior.allCases) { behavior in
                                let active = viewModel.generalPreferences.sendKeyBehavior == behavior
                                Button {
                                    viewModel.generalPreferences.sendKeyBehavior = behavior
                                    viewModel.saveGeneralPreferences()
                                } label: {
                                    Text(behavior.displayName)
                                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? .primary : .secondary)
                                        .padding(.horizontal, 10)
                                        .frame(height: 26)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(active ? HarnessTheme.selectedRowFill : Color.clear)
                                        )
                                }
                                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                            }
                        }
                        .padding(2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(HarnessTheme.canvasBackground.opacity(0.85))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                        )
                    }
                }

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("内置浏览器默认主页")
                                .font(.system(size: 13, weight: .medium))
                            Text("留空时打开清爽内置起始页（含本地开发服务快捷入口），不强制加载外部网站。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("留空使用内置起始页", text: Binding(
                            get: { viewModel.generalPreferences.defaultBrowserURL },
                            set: { val in
                                viewModel.generalPreferences.defaultBrowserURL = val
                                viewModel.saveGeneralPreferences()
                            }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(width: 200, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(HarnessTheme.canvasBackground.opacity(0.8))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                        )
                    }
                }
            }

            // Section 3: 软件更新
            VStack(alignment: .leading, spacing: 8) {
                Text("软件更新")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("当前版本 v\(viewModel.updateController.currentVersion)")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Build \(viewModel.updateController.currentBuild)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            Text(viewModel.updateController.statusSummary)
                                .font(.system(size: 11.5))
                                .foregroundStyle(updateStatusColor)
                        }
                        Spacer()
                        updateActionButton
                    }
                }

                SettingsFlatRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("启动时自动检查更新")
                                .font(.system(size: 13, weight: .medium))
                            Text("静默查询 GitHub Releases 新版本（每 6 小时最多一次），不中断当前工作。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { viewModel.generalPreferences.autoCheckForUpdates },
                            set: { val in
                                viewModel.generalPreferences.autoCheckForUpdates = val
                                viewModel.saveGeneralPreferences()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(HarnessTheme.mintAccent)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var updateStatusColor: Color {
        switch viewModel.updateController.phase {
        case .available, .readyToInstall:
            return HarnessTheme.mintAccent
        case .failed:
            return HarnessTheme.statusDanger
        default:
            return .secondary
        }
    }

    @ViewBuilder
    private var updateActionButton: some View {
        let controller = viewModel.updateController
        switch controller.phase {
        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("检查中…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .available, .downloading, .verifying, .readyToInstall, .installing:
            Button("查看更新") {
                controller.presentUpdateSheet()
            }
            .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
        case .failed:
            Button("重试检查") {
                Task { await controller.checkForUpdates(userInitiated: true) }
            }
            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
        default:
            Button("检查更新") {
                Task { await controller.checkForUpdates(userInitiated: true) }
            }
            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
        }
    }
}
