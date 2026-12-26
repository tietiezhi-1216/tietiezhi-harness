import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class AutomationEditorDraft: ObservableObject {
    enum ScheduleKind: String, CaseIterable {
        case interval = "间隔", daily = "每天", weekly = "每周", cron = "Cron"
    }

    @Published var name: String
    @Published var prompt: String
    @Published var agentID: UUID
    @Published var vendor: VendorID
    @Published var modelID: String
    @Published var thinkingLevel: ThinkingLevel
    @Published var isEnabled: Bool
    @Published var scheduleKind: ScheduleKind
    @Published var intervalMinutes: Int
    @Published var hour: Int
    @Published var minute: Int
    @Published var weekday: Int
    @Published var cronExpr: String

    init(job: AutomationJob) {
        self.name = job.name
        self.prompt = job.prompt
        self.agentID = job.agentID
        self.vendor = job.vendor
        self.modelID = job.modelID
        self.thinkingLevel = job.thinkingLevel
        self.isEnabled = job.isEnabled
        switch job.schedule {
        case .interval(let sec):
            self.scheduleKind = .interval; self.intervalMinutes = max(1, sec / 60)
            self.hour = 9; self.minute = 0; self.weekday = 2; self.cronExpr = "0 9 * * 1-5"
        case .daily(let h, let m):
            self.scheduleKind = .daily; self.intervalMinutes = 30
            self.hour = h; self.minute = m; self.weekday = 2; self.cronExpr = "0 9 * * *"
        case .weekly(let w, let h, let m):
            self.scheduleKind = .weekly; self.intervalMinutes = 30
            self.hour = h; self.minute = m; self.weekday = w; self.cronExpr = "0 9 * * 1"
        case .cron(let expr):
            self.scheduleKind = .cron; self.intervalMinutes = 30
            self.hour = 9; self.minute = 0; self.weekday = 2; self.cronExpr = expr
        }
    }

    var builtSchedule: AutomationSchedule {
        switch scheduleKind {
        case .interval: return .interval(seconds: max(60, intervalMinutes * 60))
        case .daily: return .daily(hour: hour, minute: minute)
        case .weekly: return .weekly(weekday: weekday, hour: hour, minute: minute)
        case .cron: return .cron(expression: cronExpr)
        }
    }
}

public struct AutomationsView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var editingJob = LocalState<AutomationJob?>(nil)
    @StateObject private var isPresentingEditor = LocalState(false)

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("定时自动化")
                            .font(.system(size: 20, weight: .semibold))
                        Text("按 Cron 或周期计划自动调度指定 Agent 与模型执行任务，并自动归档执行记录。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await viewModel.refreshAutomations() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(HarnessIconToggleStyle())

                    Button {
                        editingJob.value = newBlankJob()
                        isPresentingEditor.value = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                            Text("新建任务")
                        }
                    }
                    .buttonStyle(HarnessPrimaryButtonStyle())
                }

                if viewModel.automationJobs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("暂无定时自动化任务")
                            .font(.system(size: 14, weight: .medium))
                        Text("创建一个每日项目巡检、日程汇总或代码监控任务，应用将在后台准时执行。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 340)
                        Button("新建首个任务") {
                            editingJob.value = newBlankJob()
                            isPresentingEditor.value = true
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle())
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .harnessCard()
                } else {
                    VStack(spacing: 10) {
                        ForEach(viewModel.automationJobs) { job in
                            AutomationJobCard(
                                job: job,
                                onToggleEnabled: { enabled in
                                    var copy = job
                                    copy.isEnabled = enabled
                                    copy.nextRunAt = enabled ? (try? CronParser.nextDate(after: Date(), schedule: copy.schedule)) : nil
                                    Task { await viewModel.saveAutomationJob(copy) }
                                },
                                onRunNow: { Task { await viewModel.triggerAutomationNow(jobID: job.id) } },
                                onEdit: { editingJob.value = job; isPresentingEditor.value = true },
                                onDelete: { Task { await viewModel.deleteAutomationJob(id: job.id) } }
                            )
                        }
                    }
                }

                // Execution Logs
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("最近执行记录")
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Text("\(viewModel.automationRuns.count) 条")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }

                    if viewModel.automationRuns.isEmpty {
                        Text("尚无执行日志。")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 18)
                            .frame(maxWidth: .infinity)
                            .harnessCard(padding: 12)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(viewModel.automationRuns) { run in
                                HStack(alignment: .top, spacing: 10) {
                                    statusBadge(run.status)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(jobName(for: run.jobID))
                                                .font(.system(size: 12.5, weight: .semibold))
                                            Spacer()
                                            Text(run.startedAt.formatted(date: .abbreviated, time: .shortened))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.tertiary)
                                        }
                                        Text(run.summary)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                        HStack {
                                            Text("\(run.tokensUsed) tokens")
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.tertiary)
                                            Spacer()
                                            if let convID = run.conversationID {
                                                Button("打开关联对话 →") {
                                                    Task { await viewModel.selectConversation(convID) }
                                                }
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(HarnessTheme.mintAccent)
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                                .harnessCard(padding: 12)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .background(HarnessTheme.canvasBackground)
        .sheet(isPresented: $isPresentingEditor.value) {
            if let job = editingJob.value {
                AutomationJobEditorSheet(
                    viewModel: viewModel,
                    initialJob: job,
                    onSave: { saved in
                        Task { await viewModel.saveAutomationJob(saved) }
                        isPresentingEditor.value = false
                    },
                    onCancel: { isPresentingEditor.value = false }
                )
            }
        }
    }

    private func newBlankJob() -> AutomationJob {
        let agent = viewModel.agents.first ?? AgentProfile.builtInPresets[0]
        return AutomationJob(
            name: "每日工作区巡检",
            prompt: "检查工作区状态并总结待办事项。",
            agentID: agent.id,
            vendor: agent.defaultVendor,
            modelID: agent.defaultModelID,
            thinkingLevel: agent.defaultThinkingLevel,
            workspacePath: viewModel.workspacePath,
            schedule: .daily(hour: 9, minute: 0),
            isEnabled: true
        )
    }

    private func jobName(for jobID: UUID) -> String {
        viewModel.automationJobs.first { $0.id == jobID }?.name ?? "已删除任务"
    }

    @ViewBuilder
    private func statusBadge(_ status: AutomationRunStatus) -> some View {
        let (label, color): (String, Color) = switch status {
        case .running: ("运行中", HarnessTheme.statusWarning)
        case .succeeded: ("成功", HarnessTheme.statusSuccess)
        case .failed: ("失败", HarnessTheme.statusDanger)
        }
        Text(label)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

private struct AutomationJobCard: View {
    let job: AutomationJob
    let onToggleEnabled: (Bool) -> Void
    let onRunNow: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VendorLogoView(vendor: job.vendor, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(job.name)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(job.schedule.displayDescription)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(HarnessTheme.mintAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(HarnessTheme.mintAccent.opacity(0.14), in: Capsule())
                    }
                    Text("\(job.vendor.shortName) · \(job.modelID) · 思考 \(job.thinkingLevel.displayName)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { job.isEnabled }, set: { onToggleEnabled($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            Text(job.prompt)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack(spacing: 8) {
                if let next = job.nextRunAt {
                    Text("下次执行：\(next.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button("立即运行", action: onRunNow).buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                Button("编辑", action: onEdit).buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                Button("删除", action: onDelete).buttonStyle(HarnessSecondaryButtonStyle(compact: true))
            }
        }
        .harnessCard(padding: 15)
    }
}

private struct AutomationJobEditorSheet: View {
    let viewModel: AppViewModel
    let initialJob: AutomationJob
    let onSave: (AutomationJob) -> Void
    let onCancel: () -> Void
    @StateObject private var draft: AutomationEditorDraft

    init(
        viewModel: AppViewModel,
        initialJob: AutomationJob,
        onSave: @escaping (AutomationJob) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.viewModel = viewModel; self.initialJob = initialJob
        self.onSave = onSave; self.onCancel = onCancel
        _draft = StateObject(wrappedValue: AutomationEditorDraft(job: initialJob))
    }

    private var scheduleValidationError: String? {
        do { try CronParser.validate(schedule: draft.builtSchedule); return nil }
        catch { return error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("配置定时自动化任务")
                .font(.system(size: 15, weight: .semibold))

            Form {
                TextField("任务名称", text: $draft.name)
                VStack(alignment: .leading, spacing: 4) {
                    Text("执行提示词（Prompt）").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $draft.prompt)
                        .font(.system(size: 12.5))
                        .frame(height: 82)
                        .padding(6)
                        .background(HarnessTheme.codeBlockBackground, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.9))
                }
                Picker("Agent", selection: $draft.agentID) {
                    ForEach(viewModel.agents) { agent in Text(agent.name).tag(agent.id) }
                }
                Picker("厂商", selection: Binding(
                    get: { draft.vendor },
                    set: { newVendor in
                        draft.vendor = newVendor
                        let customs = viewModel.providerConfigs.first { $0.vendor == newVendor }?.customModelIDs ?? []
                        let models = ModelCatalog.models(for: newVendor, customModelIDs: customs)
                        if !models.contains(where: { $0.id == draft.modelID }) {
                            draft.modelID = models.first?.id ?? ModelCatalog.defaultModel(for: newVendor).id
                        }
                    }
                )) {
                    ForEach(VendorID.allCases) { v in Text(v.displayName).tag(v) }
                }
                let jobCustoms = viewModel.providerConfigs.first { $0.vendor == draft.vendor }?.customModelIDs ?? []
                Picker("模型", selection: $draft.modelID) {
                    ForEach(ModelCatalog.models(for: draft.vendor, customModelIDs: jobCustoms)) { m in Text(m.displayName).tag(m.id) }
                }
                Picker("思考等级", selection: $draft.thinkingLevel) {
                    ForEach(ThinkingLevel.allCases) { level in Text(level.displayName).tag(level) }
                }
                Picker("计划类型", selection: $draft.scheduleKind) {
                    ForEach(AutomationEditorDraft.ScheduleKind.allCases, id: \.self) { kind in Text(kind.rawValue).tag(kind) }
                }
                .pickerStyle(.segmented)

                switch draft.scheduleKind {
                case .interval:
                    Stepper("每 \(draft.intervalMinutes) 分钟执行", value: $draft.intervalMinutes, in: 1...1440)
                case .daily:
                    HStack {
                        Stepper("时：\(draft.hour)", value: $draft.hour, in: 0...23)
                        Stepper("分：\(draft.minute)", value: $draft.minute, in: 0...59)
                    }
                case .weekly:
                    Picker("星期", selection: $draft.weekday) {
                        Text("周日").tag(1); Text("周一").tag(2); Text("周二").tag(3)
                        Text("周三").tag(4); Text("周四").tag(5); Text("周五").tag(6); Text("周六").tag(7)
                    }
                    HStack {
                        Stepper("时：\(draft.hour)", value: $draft.hour, in: 0...23)
                        Stepper("分：\(draft.minute)", value: $draft.minute, in: 0...59)
                    }
                case .cron:
                    TextField("5段 Cron 表达式（如 0 9 * * 1-5）", text: $draft.cronExpr)
                        .font(.system(.body, design: .monospaced))
                }

                if let err = scheduleValidationError {
                    Text(err).font(.caption).foregroundStyle(HarnessTheme.statusDanger)
                } else if let next = try? CronParser.nextDate(after: Date(), schedule: draft.builtSchedule) {
                    Text("下次预计执行：\(next.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("启用该定时任务", isOn: $draft.isEnabled)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消", action: onCancel).buttonStyle(HarnessSecondaryButtonStyle())
                Button("保存任务") {
                    var updated = initialJob
                    updated.name = draft.name; updated.prompt = draft.prompt
                    updated.agentID = draft.agentID; updated.vendor = draft.vendor
                    updated.modelID = draft.modelID; updated.thinkingLevel = draft.thinkingLevel
                    updated.workspacePath = viewModel.workspacePath
                    let schedule = draft.builtSchedule
                    updated.schedule = schedule; updated.isEnabled = draft.isEnabled
                    updated.nextRunAt = draft.isEnabled ? (try? CronParser.nextDate(after: Date(), schedule: schedule)) : nil
                    onSave(updated)
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
                .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || draft.prompt.trimmingCharacters(in: .whitespaces).isEmpty || scheduleValidationError != nil)
            }
        }
        .padding(20)
        .frame(width: 500)
        .background(HarnessTheme.elevatedSurface)
    }
}
