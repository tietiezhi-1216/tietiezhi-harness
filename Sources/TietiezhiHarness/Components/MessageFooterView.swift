import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Antigravity-inspired compact, borderless message footer:
/// - User bubble: right-aligned relative time + icon-only Copy, Edit & Recall, revealed only on bubble hover.
/// - Assistant turn: left-aligned icon-only Copy & Fork + relative time + quiet compact telemetry
///   (optically flush with prose, clickable for a divider-free detail popover);
///   latest turn visible at rest, earlier turns on hover.
struct MessageFooterView: View {
    let message: ChatMessage
    let fallbackModelID: String
    var tpsCalculationMode: TPSCalculationMode = .excludeFirstToken
    var isParentHovered: Bool = false
    var isLatestTurn: Bool = false
    var onFork: () -> Void = {}
    var onEdit: (() -> Void)? = nil
    var onRecall: (() -> Void)? = nil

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
        return HStack(spacing: 2) {
            Text(Self.formatRelativeTimestamp(message.createdAt))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.trailing, 4)
                .help(Self.formatFullTimestamp(message.createdAt))

            if !message.content.isEmpty {
                MessageFooterIconButton(
                    icon: copied.value ? "checkmark" : "doc.on.doc",
                    iconSize: 11,
                    tint: copied.value ? HarnessTheme.statusSuccess : nil,
                    helpText: copied.value ? "已复制" : "复制消息内容",
                    action: copyContent
                )
            }

            if let onEdit {
                MessageFooterIconButton(
                    icon: "pencil",
                    iconSize: 11.5,
                    tint: nil,
                    helpText: "编辑并重新发送",
                    action: onEdit
                )
            }

            if let onRecall {
                MessageFooterIconButton(
                    icon: "arrow.uturn.backward",
                    iconSize: 11.5,
                    tint: nil,
                    helpText: "撤回消息并放回输入框",
                    action: onRecall
                )
            }
        }
        .frame(height: 22)
        .padding(.trailing, -3)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .animation(.easeOut(duration: 0.14), value: isVisible)
    }

    private var assistantFooter: some View {
        let actualModel = Self.resolvedModelID(message: message, fallbackModelID: fallbackModelID)
        let isVisible = isLatestTurn || isParentHovered || copied.value || showMetricsPopover.value
        let segments = telemetrySegments(actualModel: actualModel)

        return HStack(spacing: 0) {
            // Left-aligned compact icon actions, compensated by -5pt so the first glyph sits flush with prose.
            HStack(spacing: 2) {
                if !message.content.isEmpty {
                    MessageFooterIconButton(
                        icon: copied.value ? "checkmark" : "doc.on.doc",
                        iconSize: 11,
                        tint: copied.value ? HarnessTheme.statusSuccess : nil,
                        helpText: copied.value ? "已复制" : "复制回复内容",
                        action: copyContent
                    )
                }

                MessageFooterIconButton(
                    icon: "arrow.triangle.branch",
                    iconSize: 11.5,
                    tint: nil,
                    helpText: "从此处 Fork 新对话",
                    action: onFork
                )
            }
            .padding(.leading, -5)

            Text(Self.formatRelativeTimestamp(message.createdAt))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.leading, 6)
                .fixedSize(horizontal: true, vertical: false)
                .help(Self.formatFullTimestamp(message.createdAt))

            if !segments.isEmpty {
                Text("·")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.quaternary)
                    .padding(.leading, 6)

                Button {
                    showMetricsPopover.value.toggle()
                } label: {
                    HStack(spacing: 4) {
                        ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                            if index > 0 {
                                Text("·")
                                    .foregroundStyle(.quaternary)
                            }
                            if segment.truncatable {
                                Text(segment.text)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            } else {
                                Text(segment.text)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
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
                .help(telemetryHelpText(actualModel: actualModel))
                .popover(isPresented: $showMetricsPopover.value, arrowEdge: .top) {
                    telemetryDetailPopover(actualModel: actualModel)
                }
            }

            Spacer(minLength: 0)
        }
        .frame(height: 22)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .animation(.easeOut(duration: 0.14), value: isVisible)
    }

    private func telemetrySegments(actualModel: String) -> [(text: String, truncatable: Bool)] {
        var items: [(text: String, truncatable: Bool)] = []
        let compactModel = Self.displayModelName(actualModel)
        if !compactModel.isEmpty {
            items.append((compactModel, true))
        }
        if let usage = message.usage {
            items.append((Self.formatCompactTokens(usage.totalTokens), false))
        }
        if let firstTokenMs = message.firstTokenMs, firstTokenMs > 0 {
            items.append(("首字 \(Self.formatDuration(firstTokenMs))", false))
        }
        if let tps = message.tokensPerSecond(mode: tpsCalculationMode) {
            items.append((String(format: "%.1f t/s", tps), false))
        }
        if let durationMs = message.durationMs, durationMs > 0 {
            items.append((Self.formatDuration(durationMs), false))
        }
        return items
    }

    private func telemetryHelpText(actualModel: String) -> String {
        var lines: [String] = []
        if !actualModel.isEmpty {
            lines.append(actualModel)
        }
        if let usage = message.usage {
            lines.append(Self.usageBreakdownHelp(usage))
        }
        if let firstTokenMs = message.firstTokenMs, firstTokenMs > 0 {
            var timing = "首字 \(Self.formatDuration(firstTokenMs))"
            if let genMs = message.generationDurationMs, genMs != message.durationMs {
                timing += " · 生成 \(Self.formatDuration(genMs))"
            }
            if let totalMs = message.durationMs, totalMs > 0 {
                timing += " · 总耗时 \(Self.formatDuration(totalMs))"
            }
            lines.append(timing)
        }
        lines.append("点击查看本次回复模型与 Token 明细")
        return lines.joined(separator: "\n")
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
                let resolvedTPS = message.tokensPerSecond(mode: tpsCalculationMode)
                let showPerfRow = (message.firstTokenMs ?? 0) > 0
                    || resolvedTPS != nil
                    || (message.durationMs ?? 0) > 0
                let showGenDuration = (message.firstTokenMs ?? 0) > 0
                    && message.generationDurationMs != nil
                    && message.generationDurationMs != message.durationMs

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        detailMetric("输入", Self.formatTokenCount(usage.inputTokens))
                        detailMetric("输出", Self.formatTokenCount(usage.outputTokens))
                        detailMetric("思考", Self.formatTokenCount(usage.reasoningTokens))
                    }
                    if showPerfRow {
                        HStack(spacing: 8) {
                            detailMetric(
                                "首字",
                                (message.firstTokenMs ?? 0) > 0
                                    ? Self.formatDuration(message.firstTokenMs ?? 0)
                                    : "—"
                            )
                            detailMetric(
                                tpsCalculationMode == .excludeFirstToken ? "速率（首字起）" : "速率（全程）",
                                resolvedTPS.map { String(format: "%.1f tok/s", $0) } ?? "—"
                            )
                            detailMetric(
                                "耗时",
                                (message.durationMs ?? 0) > 0
                                    ? Self.formatDuration(message.durationMs ?? 0)
                                    : "—"
                            )
                        }
                    }
                    if usage.cachedInputTokens > 0 || showGenDuration {
                        HStack(spacing: 10) {
                            if usage.cachedInputTokens > 0 {
                                Text("缓存 \(Self.formatTokenCount(usage.cachedInputTokens))")
                            }
                            if showGenDuration, let genMs = message.generationDurationMs {
                                Text("生成 \(Self.formatDuration(genMs))")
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
        .frame(width: 312)
        .background(HarnessTheme.canvasBackground)
    }

    private func detailMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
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

    static func displayModelName(_ modelID: String) -> String {
        let trimmed = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let last = trimmed.split(separator: "/").last, !last.isEmpty {
            return String(last)
        }
        return trimmed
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
        let sec = max(0, Int(Date().timeIntervalSince(date)))
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(sec / 60)m" }
        if sec < 86_400 { return "\(sec / 3600)h" }
        if sec < 86_400 * 7 { return "\(sec / 86_400)d" }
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
    var iconSize: CGFloat = 11.5
    let tint: Color?
    let helpText: String
    let action: () -> Void

    @StateObject private var isHovered = LocalState(false)

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .regular))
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

/// Borderless inline editor rendered in place of a user message bubble while editing.
struct UserMessageInlineEditor: View {
    @Binding var text: String
    let onCancel: () -> Void
    let onSubmit: () -> Void

    private var canSubmit: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var estimatedEditorHeight: CGFloat {
        let lines = max(2, text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count)
        let wrappedEstimate = max(lines, Int(ceil(Double(max(1, text.count)) / 36.0)))
        return min(220, max(54, CGFloat(wrappedEstimate) * 20 + 18))
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextEditor(text: $text)
                .font(.system(size: 13.5))
                .lineSpacing(4)
                .foregroundStyle(HarnessTheme.primaryText)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(minWidth: 320, maxWidth: 580, minHeight: estimatedEditorHeight, maxHeight: 220)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(HarnessTheme.userBubbleFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(HarnessTheme.mintAccent.opacity(0.55), lineWidth: 1)
                )

            HStack(spacing: 8) {
                Text("保存后将从此条重新生成回复")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                Button("取消", action: onCancel)
                    .buttonStyle(HarnessGhostButtonStyle())
                    .keyboardShortcut(.escape, modifiers: [])

                Button("保存并发送", action: onSubmit)
                    .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSubmit)
            }
        }
    }
}
