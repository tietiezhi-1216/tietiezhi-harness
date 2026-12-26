import SwiftUI
import TietiezhiHarnessCore

public struct ChatView: View {
    @Bindable var viewModel: AppViewModel
    let onOpenSettingsAgents: () -> Void

    public init(viewModel: AppViewModel, onOpenSettingsAgents: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onOpenSettingsAgents = onOpenSettingsAgents
    }

    public var body: some View {
        if let conversation = viewModel.activeConversation {
            VStack(spacing: 0) {
                if let banner = viewModel.compactionBannerByConversation[conversation.id] {
                    HStack(spacing: 8) {
                        Image(systemName: "archivebox.fill")
                            .foregroundStyle(.orange)
                        Text(banner)
                            .font(.caption)
                        Spacer()
                        Button("关闭") {
                            viewModel.compactionBannerByConversation.removeValue(forKey: conversation.id)
                        }
                        .font(.caption2)
                        .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.12))
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if let summary = conversation.compactedSummary, !summary.isEmpty {
                                CompactedSummaryCard(
                                    summary: summary,
                                    compactedCount: conversation.compactedMessageCount
                                )
                            }

                            let visibleMessages = viewModel.activeMessages
                            if visibleMessages.isEmpty && !viewModel.isActiveConversationRunning {
                                EmptyChatPlaceholder(
                                    conversation: conversation,
                                    onQuickPrompt: { prompt in
                                        Task { await viewModel.sendMessage(prompt, conversationID: conversation.id) }
                                    }
                                )
                            }

                            ForEach(visibleMessages) { message in
                                MessageRowView(message: message, vendor: conversation.vendor)
                            }

                            if viewModel.isActiveConversationRunning {
                                StreamingMessageView(
                                    vendor: conversation.vendor,
                                    reasoning: viewModel.activeStreamingReasoning,
                                    text: viewModel.activeStreamingText,
                                    toolCalls: viewModel.activeToolCalls
                                )
                            }

                            if let err = viewModel.errorMessageByConversation[conversation.id] {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "exclamationmark.octagon.fill")
                                        .foregroundStyle(.red)
                                    Text(err)
                                        .font(.callout)
                                        .textSelection(.enabled)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                            }

                            Color.clear.frame(height: 1).id("chat-bottom")
                        }
                        .padding(16)
                    }
                    .onChange(of: viewModel.activeMessages.count) { _, _ in
                        proxy.scrollTo("chat-bottom", anchor: .bottom)
                    }
                    .onChange(of: viewModel.activeStreamingText) { _, _ in
                        proxy.scrollTo("chat-bottom", anchor: .bottom)
                    }
                }

                Divider()

                ChatComposerView(
                    viewModel: viewModel,
                    conversation: conversation,
                    onOpenSettingsAgents: onOpenSettingsAgents
                )
            }
        } else {
            ContentUnavailableView(
                "没有选中的对话",
                systemImage: "bubble.left.and.bubble.right",
                description: Text("点击左侧“新建对话”开始使用原生 AI 助手。")
            )
        }
    }
}

private struct CompactedSummaryCard: View {
    let summary: String
    let compactedCount: Int
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded.value) {
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 4)
        } label: {
            Label("历史上下文已压缩（\(compactedCount) 条早期消息摘要）", systemImage: "sparkles.rectangle.stack")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct EmptyChatPlaceholder: View {
    let conversation: Conversation
    let onQuickPrompt: (String) -> Void

    private let suggestions = [
        "检查当前工作区目录结构并总结项目架构",
        "列出今天和明天的日历行程",
        "帮我创建一个 15 分钟后的测试提醒通知",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VendorLogoView(vendor: conversation.vendor, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tietiezhi Harness 原生工作区")
                        .font(.headline)
                    Text("零权限弹窗拦截 · 多模型流式推理 · macOS 日历/提醒/Shell 协同")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { prompt in
                    Button(prompt) {
                        onQuickPrompt(prompt)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct MessageRowView: View {
    let message: ChatMessage
    let vendor: VendorID

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 80)
                Text(message.content)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

        case .assistant:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    VendorLogoView(vendor: vendor, size: 16)
                    Text("助手")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if message.isCompacted {
                        Text("已压缩")
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                    Spacer()
                    if let usage = message.usage {
                        Text("\(usage.totalTokens) tok")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }

                if let reasoning = message.reasoningContent, !reasoning.isEmpty {
                    ReasoningDisclosureView(text: reasoning, isLive: false)
                }

                if !message.content.isEmpty {
                    Text(message.content)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !message.toolCalls.isEmpty {
                    ForEach(message.toolCalls) { call in
                        ToolCallInlineCard(call: call, isRunning: false)
                    }
                }
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        case .tool:
            ToolResultCard(toolName: message.toolName ?? "tool", content: message.content)

        case .system:
            Text(message.content)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private struct StreamingMessageView: View {
    let vendor: VendorID
    let reasoning: String
    let text: String
    let toolCalls: [ToolCallRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                VendorLogoView(vendor: vendor, size: 16)
                Text("正在生成…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ProgressView()
                    .scaleEffect(0.6)
            }

            if !reasoning.isEmpty {
                ReasoningDisclosureView(text: reasoning, isLive: true)
            }

            if !text.isEmpty {
                Text(text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            ForEach(toolCalls) { call in
                ToolCallInlineCard(call: call, isRunning: call.output == nil)
            }
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct ReasoningDisclosureView: View {
    let text: String
    let isLive: Bool
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded.value) {
            Text(text)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 4)
        } label: {
            Label(isLive ? "思考过程（流式）" : "思考过程", systemImage: "brain")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ToolCallInlineCard: View {
    let call: ToolCallRecord
    let isRunning: Bool
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded.value) {
            VStack(alignment: .leading, spacing: 6) {
                Text("参数：\(call.argumentsJSON)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if let output = call.output {
                    Text(output)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(call.isError ? .red : .primary)
                        .textSelection(.enabled)
                }
            }
            .padding(.top, 4)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isRunning ? "bolt.fill" : (call.isError ? "xmark.circle.fill" : "checkmark.circle.fill"))
                    .foregroundStyle(isRunning ? .orange : (call.isError ? .red : .green))
                    .font(.caption)
                Text("工具：\(call.name)")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                Text("无审批直执")
                    .font(.system(size: 9.5))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.green.opacity(0.14), in: Capsule())
                if let ms = call.durationMs {
                    Text("\(ms)ms")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ToolResultCard: View {
    let toolName: String
    let content: String
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded.value) {
            Text(content)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding(.top, 4)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("结果 · \(toolName)")
                    .font(.caption.weight(.medium))
                Text(String(content.prefix(60)).replacingOccurrences(of: "\n", with: " "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ChatComposerView: View {
    @Bindable var viewModel: AppViewModel
    let conversation: Conversation
    let onOpenSettingsAgents: () -> Void

    private var draftBinding: Binding<String> {
        Binding(
            get: { viewModel.draftByConversation[conversation.id] ?? "" },
            set: { viewModel.draftByConversation[conversation.id] = $0 }
        )
    }

    var body: some View {
        VStack(spacing: 8) {
            TextEditor(text: draftBinding)
                .font(.body)
                .frame(minHeight: 54, maxHeight: 120)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8)
                )

            HStack(spacing: 10) {
                ModelSelectorPopover(
                    viewModel: viewModel,
                    conversation: conversation,
                    onEditAgentInSettings: onOpenSettingsAgents
                )

                Text("⌘Return 发送")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                if viewModel.isActiveConversationRunning {
                    Button(role: .destructive) {
                        Task { await viewModel.stopRun(conversationID: conversation.id) }
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }

                Button {
                    let text = viewModel.draftByConversation[conversation.id] ?? ""
                    Task { await viewModel.sendMessage(text, conversationID: conversation.id) }
                } label: {
                    Label("发送", systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled((viewModel.draftByConversation[conversation.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
