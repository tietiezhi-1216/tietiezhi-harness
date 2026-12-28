import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class AgentSelectorPopoverState: ObservableObject {
    @Published var isPresented = false
    @Published var isTriggerHovered = false
    @Published var hoveredAgentID: UUID?
    @Published var isManageHovered = false
}

/// Borderless native SwiftUI popover Agent selector (`Tietiezhi` default + `Builder` / `Planner` / `Scout` / `Keeper` / `Courier` + custom user agents).
/// Uses background-fill selection with a left-to-right sweep-light shimmer on the active agent, with no checkmarks or divider lines.
public struct AgentModeSelector: View {
    public let viewModel: AppViewModel
    public let conversation: Conversation
    public let onOpenSettings: (SettingsTab) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var state = AgentSelectorPopoverState()

    public init(
        viewModel: AppViewModel,
        conversation: Conversation,
        onOpenSettings: @escaping (SettingsTab) -> Void = { _ in }
    ) {
        self.viewModel = viewModel
        self.conversation = conversation
        self.onOpenSettings = onOpenSettings
    }

    private var activeAgent: AgentProfile {
        if let match = viewModel.agents.first(where: { $0.id == conversation.agentID }) {
            return match
        }
        return viewModel.agents.first ?? AgentProfile.builtInPresets[0]
    }

    public var body: some View {
        Button {
            state.isPresented.toggle()
        } label: {
            HStack(spacing: 5) {
                AgentAvatarView(agent: activeAgent, size: 18)

                Text(activeAgent.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Image(systemName: "chevron.up")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(state.isPresented ? 180 : 0))
                    .animation(.easeInOut(duration: 0.16), value: state.isPresented)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        state.isPresented
                            ? HarnessTheme.selectedRowFill
                            : (state.isTriggerHovered ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover { hovering in state.isTriggerHovered = hovering }
        .onChange(of: state.isPresented) { _, presented in
            if !presented {
                state.hoveredAgentID = nil
                state.isManageHovered = false
            }
        }
        .help("切换智能体（对话进行中亦可随时切换）")
        .popover(isPresented: $state.isPresented, arrowEdge: .top) {
            popoverContent
        }
    }

    private var popoverContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("智能体")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(HarnessTheme.tertiaryText)

                Spacer()

                Button {
                    state.isPresented = false
                    onOpenSettings(.agents)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(state.isManageHovered ? HarnessTheme.primaryText : HarnessTheme.tertiaryText)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(state.isManageHovered ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .onHover { hovering in state.isManageHovered = hovering }
                .help("管理智能体")
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 2)

            if viewModel.agents.count > 8 {
                ScrollView(.vertical, showsIndicators: false) {
                    agentRowsList
                }
                .frame(height: 300)
            } else {
                agentRowsList
            }
        }
        .padding(8)
        .frame(width: 192)
        .background(HarnessTheme.canvasBackground)
    }

    private var agentRowsList: some View {
        VStack(spacing: 3) {
            ForEach(viewModel.agents) { agent in
                let isSelected = agent.id == activeAgent.id
                let isHovered = state.hoveredAgentID == agent.id
                AgentSelectorRowView(
                    agent: agent,
                    isSelected: isSelected,
                    isHovered: isHovered,
                    isDark: colorScheme == .dark
                ) {
                    state.isPresented = false
                    Task {
                        await viewModel.updateActiveSelection(agentID: agent.id)
                    }
                } onHoverChanged: { hovering in
                    if hovering {
                        state.hoveredAgentID = agent.id
                    } else if state.hoveredAgentID == agent.id {
                        state.hoveredAgentID = nil
                    }
                }
            }
        }
    }
}

private struct AgentSelectorRowView: View {
    let agent: AgentProfile
    let isSelected: Bool
    let isHovered: Bool
    let isDark: Bool
    let onSelect: () -> Void
    let onHoverChanged: (Bool) -> Void

    private var accentTint: Color {
        let rgb = agent.resolvedAvatarRecipe.bodyTone.swatchRGB
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 9) {
                AgentAvatarView(agent: agent, size: 22)

                Text(agent.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected || isHovered ? HarnessTheme.primaryText : HarnessTheme.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: 34)
            .background {
                if isSelected {
                    SelectedAgentShimmerBackground(tint: accentTint, isDark: isDark)
                } else {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover(perform: onHoverChanged)
        .help(agent.summary)
    }
}

/// Tinted background selection card with a smooth left-to-right angled sweep-light shimmer.
/// Runs inside `TimelineView` only while the popover is open on the selected row (0% idle CPU when closed).
private struct SelectedAgentShimmerBackground: View {
    let tint: Color
    let isDark: Bool

    @StateObject private var startDate = LocalState(Date.now)

    private static let initialDelay: TimeInterval = 0.08
    private static let sweepDuration: TimeInterval = 1.15
    private static let cyclePeriod: TimeInterval = 2.60

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let progress = sweepProgress(at: timeline.date)
            ZStack {
                shape
                    .fill(HarnessTheme.selectedRowFill)
                shape
                    .fill(tint.opacity(isDark ? 0.16 : 0.14))

                GeometryReader { geo in
                    let width = geo.size.width
                    let height = geo.size.height
                    let beamWidth = max(56, width * 0.56)

                    if let p = progress {
                        let startX = -beamWidth * 1.15
                        let endX = width + beamWidth * 1.15
                        let currentX = startX + (endX - startX) * p

                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: tint.opacity(isDark ? 0.16 : 0.18), location: 0.28),
                                .init(color: Color.white.opacity(isDark ? 0.28 : 0.72), location: 0.50),
                                .init(color: tint.opacity(isDark ? 0.16 : 0.18), location: 0.72),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: beamWidth, height: height * 2.2)
                        .rotationEffect(.degrees(16))
                        .position(x: currentX, y: height * 0.5)
                    }
                }
                .clipShape(shape)

                shape
                    .strokeBorder(tint.opacity(isDark ? 0.34 : 0.30), lineWidth: 0.9)

                if let p = progress {
                    let center = max(0.05, min(0.95, p))
                    let leading = max(0.0, center - 0.22)
                    let trailing = min(1.0, center + 0.22)
                    shape
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .clear, location: leading),
                                    .init(color: Color.white.opacity(isDark ? 0.45 : 0.75), location: center),
                                    .init(color: .clear, location: trailing),
                                    .init(color: .clear, location: 1.0),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: 1.0
                        )
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            startDate.value = .now
        }
    }

    private func sweepProgress(at date: Date) -> CGFloat? {
        let elapsed = date.timeIntervalSince(startDate.value) - Self.initialDelay
        guard elapsed >= 0 else { return nil }
        let phase = elapsed.truncatingRemainder(dividingBy: Self.cyclePeriod)
        guard phase <= Self.sweepDuration else { return nil }
        let t = phase / Self.sweepDuration
        let eased = t < 0.5
            ? 4.0 * t * t * t
            : 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0
        return CGFloat(eased)
    }
}
