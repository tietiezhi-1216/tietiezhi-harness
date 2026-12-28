import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Compact, borderless footer rendered directly beneath every User and Assistant message.
/// - User messages: timestamp, Copy, Fork.
/// - Assistant messages: actual response model, Token count, TPS, duration, timestamp, Copy, Fork.
struct MessageFooterView: View {
    let message: ChatMessage
    let fallbackModelID: String
    let onFork: () -> Void

    @StateObject private var copied = LocalState(false)

    var body: some View {
        switch message.role {
        case .user:
            userFooter
        case .assistant:
            assistantFooter
        default:
            EmptyView()
        }
    }

    private var userFooter: some View {
        HStack(spacing: 10) {
            Text(Self.formatTimestamp(message.createdAt))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .help(Self.formatFullTimestamp(message.createdAt))

            if !message.content.isEmpty {
                MessageFooterActionButton(
                    icon: copied.value ? "checkmark" : "doc.on.doc",
                    title: copied.value ? "已复制" : "复制",
                    tint: copied.value ? HarnessTheme.statusSuccess : nil,
                    helpText: "复制消息内容",
                    action: copyContent
                )
            }

            MessageFooterActionButton(
                icon: "arrow.triangle.branch",
                title: "Fork",
                tint: nil,
                helpText: "从此处 Fork 新对话",
                action: onFork
            )
        }
        .padding(.trailing, 2)
    }

    private var assistantFooter: some View {
        let actualModel = Self.resolvedModelID(message: message, fallbackModelID: fallbackModelID)
        return HStack(spacing: 6) {
            // 1. Actual response model
            if !actualModel.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "cpu")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                    Text(actualModel)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .layoutPriority(0)
                .help("实际回复模型：\(actualModel)")
            }

            // 2. Token count
            if let usage = message.usage {
                footerSeparator
                Text("\(Self.formatTokenCount(usage.totalTokens)) tok")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .help(Self.usageBreakdownHelp(usage))
            }

            // 3. TPS (tokens per second)
            if let tps = message.tokensPerSecond {
                footerSeparator
                Text(String(format: "%.1f tok/s", tps))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .help("生成速度 (TPS)")
            }

            // 4. Duration
            if let durationMs = message.durationMs, durationMs > 0 {
                footerSeparator
                Text(Self.formatDuration(durationMs))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .help("响应耗时：\(durationMs) ms")
            }

            // 5. Timestamp
            footerSeparator
            Text(Self.formatTimestamp(message.createdAt))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .help(Self.formatFullTimestamp(message.createdAt))

            Spacer(minLength: 8)

            // 6. Copy & 7. Fork actions
            HStack(spacing: 10) {
                if !message.content.isEmpty {
                    MessageFooterActionButton(
                        icon: copied.value ? "checkmark" : "doc.on.doc",
                        title: copied.value ? "已复制" : "复制",
                        tint: copied.value ? HarnessTheme.statusSuccess : nil,
                        helpText: "复制回复内容",
                        action: copyContent
                    )
                }

                MessageFooterActionButton(
                    icon: "arrow.triangle.branch",
                    title: "Fork",
                    tint: nil,
                    helpText: "从此处 Fork 新对话",
                    action: onFork
                )
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(2)
        }
        .padding(.top, 2)
    }

    private var footerSeparator: some View {
        Text("·")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.quaternary)
            .fixedSize()
    }

    private func copyContent() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.content, forType: .string)
        copied.value = true
        Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            copied.value = false
        }
    }

    // MARK: - Formatting Helpers

    private static let timeOnlyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let monthDayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private static let fullTimestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func resolvedModelID(message: ChatMessage, fallbackModelID: String) -> String {
        if let actual = message.responseModelID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !actual.isEmpty {
            return actual
        }
        return fallbackModelID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func formatTokenCount(_ count: Int) -> String {
        count.formatted(.number.grouping(.automatic))
    }

    static func formatDuration(_ ms: Int) -> String {
        if ms < 1000 {
            return "\(ms)ms"
        }
        let seconds = Double(ms) / 1000.0
        if seconds < 60 {
            return String(format: "%.1fs", seconds)
        }
        let mins = Int(seconds) / 60
        let rem = seconds.truncatingRemainder(dividingBy: 60)
        return String(format: "%dm%.0fs", mins, rem)
    }

    static func formatTimestamp(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return timeOnlyFormatter.string(from: date)
        }
        return monthDayTimeFormatter.string(from: date)
    }

    static func formatFullTimestamp(_ date: Date) -> String {
        fullTimestampFormatter.string(from: date)
    }

    static func usageBreakdownHelp(_ usage: TokenUsage) -> String {
        var parts = [
            "输入 \(formatTokenCount(usage.inputTokens))",
            "输出 \(formatTokenCount(usage.outputTokens))",
        ]
        if usage.reasoningTokens > 0 {
            parts.append("思考 \(formatTokenCount(usage.reasoningTokens))")
        }
        if usage.cachedInputTokens > 0 {
            parts.append("缓存 \(formatTokenCount(usage.cachedInputTokens))")
        }
        return parts.joined(separator: " · ")
    }
}

private struct MessageFooterActionButton: View {
    let icon: String
    let title: String
    let tint: Color?
    let helpText: String
    let action: () -> Void

    @StateObject private var isHovered = LocalState(false)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 10.5))
            }
            .foregroundStyle(foregroundColor)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered.value = $0 }
        .help(helpText)
    }

    private var foregroundColor: Color {
        if let tint { return tint }
        return isHovered.value ? .primary : Color.secondary.opacity(0.8)
    }
}
