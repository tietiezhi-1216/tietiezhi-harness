import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Antigravity-inspired compact, borderless message footer:
/// - User bubble: right-aligned relative time + icon-only Copy & Fork, revealed only on bubble hover.
/// - Assistant turn: left-aligned icon-only Copy & Fork + relative time + quiet compact telemetry
///   (clickable for a divider-free detail popover); latest turn visible at rest, earlier turns on hover.
struct MessageFooterView: View {
    let message: ChatMessage
    let fallbackModelID: String
    var isParentHovered: Bool = false
    var isLatestTurn: Bool = false
    let onFork: () -> Void

    @StateObject private var copied = LocalState(false)
    @StateObject private var showMetricsPopover = LocalState(false)
    @StateObject private var isMetricsHovered = LocalState(false)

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
        let isVisible = isParentHovered || copied.value
        return HStack(spacing: 4) {
            Text(Self.formatRelativeTimestamp(message.createdAt))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.trailing, 3)
                .help(Self.formatFullTimestamp(message.createdAt))

            if !message.content.isEmpty {
                MessageFooterIconButton(
                    icon: copied.value ? "checkmark" : "doc.on.doc",
                    tint: copied.value ? HarnessTheme.statusSuccess : nil,
                    helpText: copied.value ? "已复制" : "复制消息内容",
                    action: copyContent
                )
            }

            MessageFooterIconButton(
                icon: "arrow.triangle.branch",
                tint: nil,
                helpText: "从此处 Fork 新对话",
                action: onFork
            )
        }
        .frame(height: 22)
        .padding(.trailing, 2)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .animation(.easeOut(duration: 0.14), value: isVisible)
    }

    private var assistantFooter: some View {
        let actualModel = Self.resolvedModelID(message: message, fallbackModelID: fallbackModelID)
        let isVisible = isLatestTurn || isParentHovered || copied.value || showMetricsPopover.value
        let hasTelemetry = !actualModel.isEmpty || message.usage != nil || (message.durationMs ?? 0) > 0

        return HStack(spacing: 4) {
            // Left-aligned compact icon actions (matching Antigravity)
            if !message.content.isEmpty {
                MessageFooterIconButton(
                    icon: copied.value ? "checkmark" : "doc.on.doc",
                    tint: copied.value ? HarnessTheme.statusSuccess : nil,
                    helpText: copied.value ? "已复制" : "复制回复内容",
                    action: copyContent
                )
            }

            MessageFooterIconButton(
                icon: "arrow.triangle.branch",
                tint: nil,
                helpText: "从此处 Fork 新对话",
                action: onFork
            )

            Text(Self.formatRelativeTimestamp(message.createdAt))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.leading, 4)
                .fixedSize(horizontal: true, vertical: false)
                .help(Self.formatFullTimestamp(message.createdAt))

            if hasTelemetry {
                Text("·")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.quaternary)
                    .padding(.horizontal, 2)

                Button {
                    showMetricsPopover.value.toggle()
                } label: {
                    HStack(spacing: 5) {
                        if !actualModel.isEmpty {
                            Text(actualModel)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if let usage = message.usage {
                            Text(Self.formatCompactTokens(usage.totalTokens) + " tok")
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        if let tps = message.tokensPerSecond {
                            Text(String(format: "%.1f t/s", tps))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        if let durationMs = message.durationMs, durationMs > 0 {
                            Text(Self.formatDuration(durationMs))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(
                        isMetricsHovered.value || showMetricsPopover.value
                            ? .secondary
                            : (isParentHovered ? Color.secondary.opacity(0.75) : Color.secondary.opacity(0.55))
                    )
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(
                                showMetricsPopover.value
                                    ? HarnessTheme.selectedRowFill
                                    : (isMetricsHovered.value ? HarnessTheme.hoverRowFill : Color.clear)
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .onHover { isMetricsHovered.value = $0 }
                .help("点击查看本次回复模型与 Token 明细")
                .popover(isPresented: $showMetricsPopover.value, arrowEdge: .top) {
                    telemetryDetailPopover(actualModel: actualModel)
                }
            }

            Spacer(minLength: 0)
        }
        .frame(height: 24)
        .padding(.top, 2)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .animation(.easeOut(duration: 0.14), value: isVisible)
    }

    private func telemetryDetailPopover(actualModel: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("回复详情")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(Self.formatFullTimestamp(message.createdAt))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            if !actualModel.isEmpty {
                HStack(spacing: 6) {
                    Text("模型")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Text(actualModel)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if let usage = message.usage {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        detailMetric("输入", Self.formatTokenCount(usage.inputTokens))
                        detailMetric("输出", Self.formatTokenCount(usage.outputTokens))
                        detailMetric("思考", Self.formatTokenCount(usage.reasoningTokens))
                    }
                    if usage.cachedInputTokens > 0 || message.tokensPerSecond != nil || (message.durationMs ?? 0) > 0 {
                        HStack(spacing: 12) {
                            if usage.cachedInputTokens > 0 {
                                Text("缓存 \(Self.formatTokenCount(usage.cachedInputTokens))")
                            }
                            if let tps = message.tokensPerSecond {
                                Text(String(format: "%.1f tok/s", tps))
                            }
                            if let durationMs = message.durationMs, durationMs > 0 {
                                Text("耗时 \(Self.formatDuration(durationMs))")
                            }
                            Spacer()
                        }
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HarnessTheme.subtleSurface)
                )
            }
        }
        .padding(14)
        .frame(width: 280)
        .background(HarnessTheme.canvasBackground)
    }

    private func detailMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    static func formatCompactTokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fK", Double(count) / 1_000.0)
        }
        return "\(count)"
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

    static func formatRelativeTimestamp(_ date: Date) -> String {
        let sec = Int(Date().timeIntervalSince(date))
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(sec / 60)m ago" }
        if sec < 86_400 { return "\(sec / 3600)h ago" }
        if sec < 86_400 * 7 { return "\(sec / 86_400)d ago" }
        return monthDayTimeFormatter.string(from: date)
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

private struct MessageFooterIconButton: View {
    let icon: String
    let tint: Color?
    let helpText: String
    let action: () -> Void

    @StateObject private var isHovered = LocalState(false)

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(foregroundColor)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered.value ? HarnessTheme.hoverRowFill : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover { isHovered.value = $0 }
        .help(helpText)
    }

    private var foregroundColor: Color {
        if let tint { return tint }
        return isHovered.value ? .primary : Color.secondary.opacity(0.75)
    }
}
