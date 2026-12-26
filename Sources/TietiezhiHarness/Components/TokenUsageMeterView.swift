import SwiftUI
import TietiezhiHarnessCore

/// Compact circular context gauge for the header bar (never clips or truncates),
/// expanding into a rich Token & Cost ledger popover on click.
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
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(HarnessTheme.hairlineBorder, lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: max(0.03, min(1.0, metrics.contextUtilization)))
                        .stroke(utilizationColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 13, height: 13)

                Text(compactLabel)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(isExpanded.value ? HarnessTheme.selectedRowFill : HarnessTheme.secondarySurface.opacity(0.7))
            )
            .overlay(
                Capsule()
                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
        .help("查看上下文水位、Token 用量与估算费用")
        .popover(isPresented: $isExpanded.value, arrowEdge: .bottom) {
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
                            Capsule().fill(HarnessTheme.secondarySurface)
                            Capsule()
                                .fill(utilizationColor)
                                .frame(width: max(4, geo.size.width * min(1.0, metrics.contextUtilization)))
                        }
                    }
                    .frame(height: 5)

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

                HStack(spacing: 10) {
                    metricTile("输入", formatTokens(metrics.sessionInputTokens))
                    metricTile("输出", formatTokens(metrics.sessionOutputTokens))
                    metricTile("思考", formatTokens(metrics.sessionReasoningTokens))
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前会话累计")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text("\(formatTokens(metrics.sessionTotalTokens)) tokens · \(metrics.modelRequestsCount) 次请求")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    }
                    Spacer()
                    if metrics.estimatedCostUSD > 0 {
                        Text(String(format: "$%.4f", metrics.estimatedCostUSD))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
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
            .background(HarnessTheme.elevatedSurface)
        }
    }

    private var compactLabel: String {
        let pct = String(format: "%.0f%%", metrics.contextUtilization * 100)
        if metrics.currentContextTokens > 0 {
            return "\(formatTokens(metrics.currentContextTokens)) · \(pct)"
        }
        return "\(pct) · \(formatTokens(metrics.contextWindowTokens))"
    }

    private func metricTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(HarnessTheme.secondarySurface.opacity(0.65))
        )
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
