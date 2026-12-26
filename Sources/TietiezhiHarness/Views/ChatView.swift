import AppKit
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
            let visibleMessages = viewModel.activeMessages
            let isEmptyThread = visibleMessages.isEmpty
                && !viewModel.isActiveConversationRunning
                && (conversation.compactedSummary?.isEmpty ?? true)

            VStack(spacing: 0) {
                if let banner = viewModel.compactionBannerByConversation[conversation.id] {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 12))
                            .foregroundStyle(HarnessTheme.mintAccent)
                        Text(banner)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("关闭") {
                            viewModel.compactionBannerByConversation.removeValue(forKey: conversation.id)
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(HarnessTheme.elevatedSurface)

                    Rectangle().fill(HarnessTheme.hairlineBorder).frame(height: 1)
                }

                if isEmptyThread {
                    // Optically centered Codex / Claude Desktop welcome canvas
                    GeometryReader { geo in
                        ScrollView {
                            VStack(spacing: 0) {
                                Spacer(minLength: 28)

                                EmptyChatHeroView(
                                    workspaceName: URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent,
                                    onChooseWorkspace: { viewModel.chooseWorkspaceFolder() },
                                    onQuickPrompt: { prompt in
                                        Task { await viewModel.sendMessage(prompt, conversationID: conversation.id) }
                                    }
                                )
                                .frame(maxWidth: HarnessTheme.chatMaxWidth)
                                .padding(.horizontal, 28)

                                Spacer(minLength: 28)
                            }
                            .frame(minHeight: geo.size.height)
                            .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 20) {
                                if let summary = conversation.compactedSummary, !summary.isEmpty {
                                    CompactedSummaryCard(
                                        summary: summary,
                                        compactedCount: conversation.compactedMessageCount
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
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(HarnessTheme.statusDanger)
                                            .padding(.top, 1)
                                        Text(err)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(.primary)
                                            .textSelection(.enabled)
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(HarnessTheme.statusDanger.opacity(0.10))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(HarnessTheme.statusDanger.opacity(0.28), lineWidth: 1)
                                    )
                                }

                                Color.clear.frame(height: 8).id("chat-bottom")
                            }
                            .frame(maxWidth: HarnessTheme.chatMaxWidth, alignment: .leading)
                            .padding(.horizontal, 28)
                            .padding(.top, 22)
                            .padding(.bottom, 12)
                            .frame(maxWidth: .infinity)
                        }
                        .onChange(of: viewModel.activeMessages.count) { _, _ in
                            proxy.scrollTo("chat-bottom", anchor: .bottom)
                        }
                        .onChange(of: viewModel.activeStreamingText) { _, _ in
                            proxy.scrollTo("chat-bottom", anchor: .bottom)
                        }
                    }
                }

                // Centered elevated floating Composer card
                ChatComposerView(
                    viewModel: viewModel,
                    conversation: conversation,
                    onOpenSettingsAgents: onOpenSettingsAgents
                )
                .frame(maxWidth: HarnessTheme.chatMaxWidth)
                .padding(.horizontal, 24)
                .padding(.top, 6)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity)
            }
            .background(HarnessTheme.canvasBackground)
        } else {
            VStack(spacing: 14) {
                AppMascotView(size: 56)
                Text("暂无选中的对话")
                    .font(.system(size: 16, weight: .semibold))
                Button("新建对话") {
                    Task { await viewModel.createNewConversation() }
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(HarnessTheme.canvasBackground)
        }
    }
}

// MARK: - Optically Centered Welcome Hero

private struct EmptyChatHeroView: View {
    let workspaceName: String
    let onChooseWorkspace: () -> Void
    let onQuickPrompt: (String) -> Void

    private struct SuggestionItem: Identifiable {
        let id: String
        let icon: String
        let title: String
        let prompt: String
    }

    private let suggestions: [SuggestionItem] = [
        SuggestionItem(
            id: "arch",
            icon: "folder.badge.questionmark",
            title: "梳理项目架构",
            prompt: "检查当前工作区目录结构并总结项目架构"
        ),
        SuggestionItem(
            id: "cal",
            icon: "calendar",
            title: "查看近期行程",
            prompt: "列出今天和明天的日历行程"
        ),
        SuggestionItem(
            id: "remind",
            icon: "bell",
            title: "创建测试提醒",
            prompt: "帮我创建一个 15 分钟后的测试提醒通知"
        ),
    ]

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 12) {
                AppMascotView(size: 58)
                    .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)

                Text("今天想构建什么？")
                    .font(.system(size: 25, weight: .medium, design: .default))
                    .foregroundStyle(.primary)

                Button(action: onChooseWorkspace) {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5))
                        Text(workspaceName)
                            .font(.system(size: 13, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(HarnessTheme.elevatedSurface)
                    )
                    .overlay(
                        Capsule().strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("切换当前工作区文件夹")
            }

            HStack(spacing: 10) {
                ForEach(suggestions) { item in
                    Button {
                        onQuickPrompt(item.prompt)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: item.icon)
                                .font(.system(size: 13))
                                .foregroundStyle(HarnessTheme.mintAccent)
                            Text(item.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.primary)
                            Text(item.prompt)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(HarnessTheme.elevatedSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 640)
        }
    }
}

// MARK: - Compacted Context Banner

private struct CompactedSummaryCard: View {
    let summary: String
    let compactedCount: Int
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isExpanded.value.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HarnessTheme.mintAccent)
                    Text("已自动压缩 \(compactedCount) 条早期对话上下文")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                Divider().overlay(HarnessTheme.hairlineBorder)
                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .padding(12)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HarnessTheme.elevatedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
        )
    }
}

// MARK: - Editorial Chat Messages

private struct MessageRowView: View {
    let message: ChatMessage
    let vendor: VendorID
    @StateObject private var copied = LocalState(false)

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 96)
                Text(message.content)
                    .font(.system(size: 13.5))
                    .lineSpacing(4)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(HarnessTheme.userBubbleFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.9)
                    )
            }

        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    VendorLogoView(vendor: vendor, size: 16, showBadgeBackground: false)
                    Text(vendor.shortName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if message.isCompacted {
                        Text("已归档摘要")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(HarnessTheme.secondarySurface, in: Capsule())
                    }
                    Spacer()
                    if let usage = message.usage {
                        Text("\(usage.totalTokens) tok")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    if !message.content.isEmpty {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(message.content, forType: .string)
                            copied.value = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_400_000_000)
                                copied.value = false
                            }
                        } label: {
                            Image(systemName: copied.value ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundStyle(copied.value ? HarnessTheme.statusSuccess : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("复制回复")
                    }
                }

                if let reasoning = message.reasoningContent, !reasoning.isEmpty {
                    ReasoningDisclosureView(text: reasoning, isLive: false)
                }

                if !message.toolCalls.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(message.toolCalls) { call in
                            ToolCallInlineCard(call: call, isRunning: false)
                        }
                    }
                }

                if !message.content.isEmpty {
                    MarkdownContentView(markdown: message.content)
                }
            }
            .padding(.vertical, 2)

        case .tool:
            ToolResultCard(toolName: message.toolName ?? "tool", content: message.content)

        case .system:
            Text(message.content)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HarnessTheme.elevatedSurface)
                )
        }
    }
}

private struct StreamingMessageView: View {
    let vendor: VendorID
    let reasoning: String
    let text: String
    let toolCalls: [ToolCallRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                VendorLogoView(vendor: vendor, size: 16, showBadgeBackground: false)
                Text(vendor.shortName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                ProgressView()
                    .scaleEffect(0.48)
                    .frame(width: 14, height: 14)
            }

            if !reasoning.isEmpty {
                ReasoningDisclosureView(text: reasoning, isLive: true)
            }

            if !toolCalls.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(toolCalls) { call in
                        ToolCallInlineCard(call: call, isRunning: call.output == nil)
                    }
                }
            }

            if !text.isEmpty {
                MarkdownContentView(markdown: text)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct ReasoningDisclosureView: View {
    let text: String
    let isLive: Bool
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isExpanded.value.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text(isLive ? "思考中…" : "已思考")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 2)
                    Text(text)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                }
                .padding(.leading, 4)
            }
        }
    }
}

private struct ToolCallInlineCard: View {
    let call: ToolCallRecord
    let isRunning: Bool
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isExpanded.value.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    if isRunning {
                        ProgressView().scaleEffect(0.42).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: call.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(call.isError ? HarnessTheme.statusDanger : HarnessTheme.statusSuccess)
                    }
                    Text(call.name)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                    Spacer()
                    if let ms = call.durationMs {
                        Text("\(ms) ms")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                Divider().overlay(HarnessTheme.hairlineBorder)
                VStack(alignment: .leading, spacing: 6) {
                    Text(call.argumentsJSON)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    if let output = call.output {
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        Text(output)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(call.isError ? HarnessTheme.statusDanger : .primary)
                            .textSelection(.enabled)
                    }
                }
                .padding(10)
                .background(HarnessTheme.codeBlockBackground)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(HarnessTheme.elevatedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.9)
        )
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct ToolResultCard: View {
    let toolName: String
    let content: String
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isExpanded.value.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Image(systemName: "terminal")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text(toolName)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(content.prefix(72)).replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                Divider().overlay(HarnessTheme.hairlineBorder)
                Text(content)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(HarnessTheme.codeBlockBackground)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(HarnessTheme.elevatedSurface.opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Centered Floating Composer Card

private struct ChatComposerView: View {
    @Bindable var viewModel: AppViewModel
    let conversation: Conversation
    let onOpenSettingsAgents: () -> Void

    private var draftText: String {
        viewModel.draftByConversation[conversation.id] ?? ""
    }

    private var canSend: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var draftBinding: Binding<String> {
        Binding(
            get: { viewModel.draftByConversation[conversation.id] ?? "" },
            set: { viewModel.draftByConversation[conversation.id] = $0 }
        )
    }

    private var editorHeight: CGFloat {
        let lines = draftText.isEmpty ? 1 : max(1, min(7, draftText.components(separatedBy: "\n").count))
        return CGFloat(lines) * 20 + 26
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if draftText.isEmpty {
                    Text("向 Tietiezhi 提问、编辑文件或运行任务…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 16)
                        .padding(.top, 13)
                        .allowsHitTesting(false)
                }

                TextEditor(text: draftBinding)
                    .font(.system(size: 13.5))
                    .lineSpacing(3.5)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 11)
                    .padding(.top, 9)
                    .padding(.bottom, 4)
                    .frame(height: editorHeight)
            }

            // Integrated bottom controls inside the floating card
            HStack(spacing: 8) {
                ModelSelectorPopover(
                    viewModel: viewModel,
                    conversation: conversation,
                    onEditAgentInSettings: onOpenSettingsAgents
                )

                Spacer()

                Text("⌘↵")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)

                if viewModel.isActiveConversationRunning {
                    Button {
                        Task { await viewModel.stopRun(conversationID: conversation.id) }
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(HarnessTheme.statusDanger))
                    }
                    .buttonStyle(.plain)
                    .help("停止生成")
                }

                Button {
                    let text = draftText
                    Task { await viewModel.sendMessage(text, conversationID: conversation.id) }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canSend ? HarnessTheme.primaryActionForeground : Color.secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle()
                                .fill(canSend ? HarnessTheme.primaryActionBackground : HarnessTheme.secondarySurface)
                        )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSend)
                .help("发送消息 (⌘Return)")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .padding(.top, 2)
        }
        .background(
            RoundedRectangle(cornerRadius: HarnessTheme.composerCornerRadius, style: .continuous)
                .fill(HarnessTheme.elevatedSurface)
                .shadow(color: Color.black.opacity(0.18), radius: 14, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: HarnessTheme.composerCornerRadius, style: .continuous)
                .strokeBorder(HarnessTheme.strongBorder, lineWidth: 1)
        )
    }
}
