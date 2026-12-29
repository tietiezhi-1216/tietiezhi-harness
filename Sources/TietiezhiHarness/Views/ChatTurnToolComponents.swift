import AppKit
import SwiftUI
import TietiezhiHarnessCore

// MARK: - Activity Group Rail (Consecutive Tool Calls)

struct ToolCallGroupContainer<Content: View>: View {
    let count: Int
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            content()
        }
        .padding(.leading, count >= 2 ? 9 : 0)
        .overlay(alignment: .leading) {
            if count >= 2 {
                Rectangle()
                    .fill(HarnessTheme.hairlineBorder)
                    .frame(width: 1.5)
                    .padding(.vertical, 4)
            }
        }
    }
}

// MARK: - Settled Turn Reasoning Disclosure (Shown Only in Detailed Mode)

struct ReasoningDisclosureView: View {
    let text: String
    var segmentCount: Int = 1

    @StateObject private var isExpanded = LocalState(false)
    @StateObject private var isHovered = LocalState(false)

    private var needsScrollCap: Bool {
        text.count > 420 || text.filter({ $0 == "\n" }).count > 7
    }

    private var headerTitle: String {
        segmentCount > 1 ? "已思考 · \(segmentCount) 段推理" : "已思考"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isExpanded.value.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded.value ? 90 : 0))

                    Image(systemName: "sparkles")
                        .font(.system(size: 10.5))
                        .foregroundStyle(HarnessTheme.tertiaryText)

                    Text(headerTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered.value ? HarnessTheme.hoverRowFill : Color.clear)
                )
                .padding(.horizontal, -6)
                .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .onHover { isHovered.value = $0 }

            if isExpanded.value {
                HStack(alignment: .top, spacing: 10) {
                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1.5)
                    if needsScrollCap {
                        ScrollView(.vertical, showsIndicators: true) {
                            reasoningProse
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 300)
                    } else {
                        reasoningProse
                    }
                }
                .padding(.leading, 4)
            }
        }
    }

    private var reasoningProse: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineSpacing(4)
            .textSelection(.enabled)
    }
}

struct ToolCallInlineRow: View {
    let call: ToolCallRecord
    let mergedOutput: String?
    let isRunning: Bool
    let mode: ToolDetailMode

    @StateObject private var userOverride = LocalState<Bool?>(nil)
    @StateObject private var isHovered = LocalState(false)
    @StateObject private var copiedFeedback = LocalState(false)

    private var resolvedOutput: String? {
        if let direct = call.output, !direct.isEmpty { return direct }
        return mergedOutput
    }

    private var autoExpanded: Bool {
        switch mode {
        case .detailed: return true
        case .standard: return call.isError
        case .compact, .minimal: return false
        }
    }

    private var isExpanded: Bool {
        userOverride.value ?? autoExpanded
    }

    private var hasDetails: Bool {
        let hasArgs = !call.argumentsJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasOut = !(resolvedOutput?.isEmpty ?? true)
        return hasArgs || hasOut
    }

    var body: some View {
        let summary = ToolCallDisplayFormatter.summarize(call)
        let targetTruncation: Text.TruncationMode = (summary.isMonospaceTarget && summary.category != .command) ? .middle : .tail

        VStack(alignment: .leading, spacing: 4) {
            Button {
                guard hasDetails else { return }
                withAnimation(.easeInOut(duration: 0.14)) {
                    userOverride.value = !isExpanded
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .opacity(hasDetails ? 1.0 : 0.35)

                    statusIcon(summary: summary)
                        .frame(width: 14, height: 14)

                    if isRunning {
                        ShimmerActionText(
                            verb: summary.activeVerb,
                            target: summary.target,
                            detailBadge: summary.detailBadge,
                            targetMonospace: summary.isMonospaceTarget,
                            truncationMode: targetTruncation
                        )
                    } else {
                        HStack(spacing: 5) {
                            Text(summary.verb(isRunning: false, isError: call.isError))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(call.isError ? HarnessTheme.statusDanger : HarnessTheme.secondaryText)
                                .fixedSize(horizontal: true, vertical: false)

                            if let target = summary.target, !target.isEmpty {
                                Text(target)
                                    .font(.system(size: 12, weight: .regular, design: summary.isMonospaceTarget ? .monospaced : .default))
                                    .foregroundStyle(call.isError ? HarnessTheme.statusDanger.opacity(0.9) : HarnessTheme.primaryText.opacity(0.84))
                                    .lineLimit(1)
                                    .truncationMode(targetTruncation)
                            }

                            if let badge = summary.detailBadge, !badge.isEmpty {
                                Text(badge)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    if let ms = call.durationMs {
                        Text(ToolCallDisplayFormatter.formatDuration(ms: ms))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered.value ? HarnessTheme.hoverRowFill : Color.clear)
                )
                .padding(.horizontal, -6)
                .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .onHover { isHovered.value = $0 }

            if isExpanded && hasDetails {
                expandedDetailsPanel
            }
        }
        .onChange(of: mode) { _, _ in
            userOverride.value = nil
        }
    }

    @ViewBuilder
    private func statusIcon(summary: ToolCallDisplaySummary) -> some View {
        if call.isError && !isRunning {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(HarnessTheme.statusDanger)
        } else {
            Image(systemName: summary.symbolName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isRunning ? HarnessTheme.secondaryText : HarnessTheme.tertiaryText)
        }
    }

    private var expandedDetailsPanel: some View {
        let trimmedArgs = call.argumentsJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        let outputText = resolvedOutput ?? ""

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(call.name)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    let payload = !outputText.isEmpty ? outputText : trimmedArgs
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(payload, forType: .string)
                    copiedFeedback.value = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        copiedFeedback.value = false
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: copiedFeedback.value ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5, weight: .medium))
                        Text(copiedFeedback.value ? "已复制" : "复制")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(copiedFeedback.value ? HarnessTheme.statusSuccess : HarnessTheme.tertiaryText)
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            }

            if !trimmedArgs.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("参数")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                    cappedMonospaceBlock(trimmedArgs, color: HarnessTheme.secondaryText, maxHeight: 120)
                }
            }

            if !outputText.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(call.isError ? "错误输出" : "输出")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(call.isError ? HarnessTheme.statusDanger.opacity(0.85) : HarnessTheme.tertiaryText)
                    cappedMonospaceBlock(
                        outputText,
                        color: call.isError ? HarnessTheme.statusDanger : HarnessTheme.primaryText,
                        maxHeight: 220
                    )
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(HarnessTheme.codeBlockBackground)
        )
    }

    @ViewBuilder
    private func cappedMonospaceBlock(_ content: String, color: Color, maxHeight: CGFloat) -> some View {
        let isLong = content.count > 360 || content.filter({ $0 == "\n" }).count > 6
        if isLong {
            ScrollView(.vertical, showsIndicators: true) {
                Text(content)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(color)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: maxHeight)
        } else {
            Text(content)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(color)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ToolResultRow: View {
    let toolName: String
    let content: String
    let mode: ToolDetailMode

    @StateObject private var userOverride = LocalState<Bool?>(nil)
    @StateObject private var isHovered = LocalState(false)

    private var isExpanded: Bool {
        userOverride.value ?? (mode == .detailed)
    }

    var body: some View {
        let summary = ToolCallDisplayFormatter.summarize(name: toolName, argumentsJSON: "{}")
        let isLong = content.count > 360 || content.filter({ $0 == "\n" }).count > 6

        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    userOverride.value = !isExpanded
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Image(systemName: summary.symbolName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .frame(width: 14, height: 14)
                    Text(summary.completedVerb)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(String(content.prefix(72)).replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered.value ? HarnessTheme.hoverRowFill : Color.clear)
                )
                .padding(.horizontal, -6)
                .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .onHover { isHovered.value = $0 }

            if isExpanded {
                Group {
                    if isLong {
                        ScrollView(.vertical, showsIndicators: true) {
                            Text(content)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 220)
                    } else {
                        Text(content)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HarnessTheme.codeBlockBackground)
                )
            }
        }
        .onChange(of: mode) { _, _ in
            userOverride.value = nil
        }
    }
}
