import SwiftUI
import TietiezhiHarnessCore

public struct TokenUsageMeterView: View {
    public let metrics: UsageQuotaMetrics
    public let totalLedger: UsageLedgerSummary
    @StateObject private var isExpanded = LocalState(false)

    public init(metrics: UsageQuotaMetrics, totalLedger: UsageLedgerSummary) {
        self.metrics = metrics
        self.totalLedger = totalLedger
    }

    private var utilizationColor: Color {
        if metrics.contextUtilization >= 0.80 { return .red }
        if metrics.contextUtilization >= 0.60 { return .orange }
        return .accentColor
    }

    public var body: some View {
        Button {
            isExpanded.value.toggle()
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("\(formatTokens(metrics.currentContextTokens)) / \(formatTokens(metrics.contextWindowTokens))")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                        Text(String(format: "%.0f%%", metrics.contextUtilization * 100))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(utilizationColor)
                        if metrics.estimatedCostUSD > 0 {
                            Text(String(format: "$%.3f", metrics.estimatedCostUSD))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.secondary.opacity(0.2))
                            Capsule()
                                .fill(utilizationColor)
                                .frame(width: max(2, geo.size.width * metrics.contextUtilization))
                        }
                    }
                    .frame(width: 120, height: 4)
                }

                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isExpanded.value, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Token 用量与上下文水位")
                    .font(.headline)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("当前上下文窗口")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(metrics.currentContextTokens) / \(metrics.contextWindowTokens) tokens")
                            .font(.system(.callout, design: .monospaced))
                    }
                    ProgressView(value: metrics.contextUtilization)
                        .tint(utilizationColor)
                    Text(String(format: "占用率：%.1f%%（达到 Agent 压缩阈值时自动摘要压缩）", metrics.contextUtilization * 100))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("本会话输入").foregroundStyle(.secondary)
                        Text(formatTokens(metrics.sessionInputTokens)).font(.system(.body, design: .monospaced))
                        Text("输出").foregroundStyle(.secondary)
                        Text(formatTokens(metrics.sessionOutputTokens)).font(.system(.body, design: .monospaced))
                    }
                    GridRow {
                        Text("思考 Token").foregroundStyle(.secondary)
                        Text(formatTokens(metrics.sessionReasoningTokens)).font(.system(.body, design: .monospaced))
                        Text("请求次数").foregroundStyle(.secondary)
                        Text("\(metrics.modelRequestsCount)").font(.system(.body, design: .monospaced))
                    }
                    GridRow {
                        Text("本会话累计").foregroundStyle(.secondary)
                        Text(formatTokens(metrics.sessionTotalTokens)).font(.system(.body, design: .monospaced)).bold()
                        Text("估算费用").foregroundStyle(.secondary)
                        Text(String(format: "$%.4f", metrics.estimatedCostUSD)).font(.system(.body, design: .monospaced))
                    }
                }
                .font(.callout)

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("全局历史总计（\(totalLedger.requestCount) 次请求）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Text("总 Tokens：\(formatTokens(totalLedger.totalUsage.totalTokens))")
                        Spacer()
                        if let cost = totalLedger.totalUsage.estimatedCostUSD {
                            Text(String(format: "累计估算：$%.4f", cost))
                        }
                    }
                    .font(.system(.caption, design: .monospaced))
                }
            }
            .padding(14)
            .frame(width: 340)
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
