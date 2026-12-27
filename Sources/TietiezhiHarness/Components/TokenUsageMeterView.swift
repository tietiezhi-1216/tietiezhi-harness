import SwiftUI
import TietiezhiHarnessCore

/// Ultra-minimal borderless inline context gauge displayed inside the Composer bar
/// ONLY once a conversation has started (hidden on empty threads; zero capsules).
public struct TokenUsageMeterView: View {
    public let metrics: UsageQuotaMetrics
    public let totalLedger: UsageLedgerSummary
    @StateObject private var isExpanded = LocalState(false)

    public init(metrics: UsageQuotaMetrics, totalLedger: UsageLedgerSummary) {
        self.metrics = metrics
        self.totalLedger = totalLedger
    }

    private var utilizationColor: Color {
        if metrics.contextUtilization >= 0.80 { return HarnessTheme.statusDanger }
        if metrics.contextUtilization >= 0.60 { return HarnessTheme.statusWarning }
        return HarnessTheme.mintAccent
    }

    public var body: some View {
        Button {
            isExpanded.value.toggle()
        } label: {
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .stroke(HarnessTheme.hairlineBorder, lineWidth: 1.8)
                    Circle()
                        .trim(from: 0, to: max(0.03, min(1.0, metrics.contextUtilization)))
                        .stroke(utilizationColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 12, height: 12)

                Text(compactLabel)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isExpanded.value ? HarnessTheme.selectedRowFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("查看当前对话上下文水位与 Token 用量")
        .popover(isPresented: $isExpanded.value, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("上下文与 Token 用量")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.0f%%", metrics.contextUtilization * 100))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(utilizationColor)
                }

                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2).fill(HarnessTheme.subtleSurface)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(utilizationColor)
                                .frame(width: max(3, geo.size.width * min(1.0, metrics.contextUtilization)))
                        }
                    }
                    .frame(height: 4)

                    HStack {
                        Text("\(formatTokens(metrics.currentContextTokens)) / \(formatTokens(metrics.contextWindowTokens)) tokens")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("触达阈值自动压缩")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                HStack(spacing: 16) {
                    metricItem("输入", formatTokens(metrics.sessionInputTokens))
                    metricItem("输出", formatTokens(metrics.sessionOutputTokens))
                    metricItem("思考", formatTokens(metrics.sessionReasoningTokens))
                    Spacer()
                }

                HStack {
                    Text("当前会话：\(formatTokens(metrics.sessionTotalTokens)) tokens · \(metrics.modelRequestsCount) 次请求")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if metrics.estimatedCostUSD > 0 {
                        Text(String(format: "$%.4f", metrics.estimatedCostUSD))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    }
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                HStack {
                    Text("历史总计（\(totalLedger.requestCount) 次请求）")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(formatTokens(totalLedger.totalUsage.totalTokens))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let cost = totalLedger.totalUsage.estimatedCostUSD, cost > 0 {
                        Text(String(format: "· $%.4f", cost))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(width: 320)
            .background(HarnessTheme.canvasBackground)
        }
    }

    private var compactLabel: String {
        let pct = String(format: "%.0f%%", metrics.contextUtilization * 100)
        if metrics.currentContextTokens > 0 {
            return "\(formatTokens(metrics.currentContextTokens)) · \(pct)"
        }
        return pct
    }

    private func metricItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
        }
    }

    private func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fK", Double(count) / 1_000.0)
        }
        return "\(count)"
    }
}
