import SwiftUI
import WebKit

/// Native built-in WebKit browser with an instant zero-network Start Page (no forced GitHub load).
public struct BrowserView: View {
    @Bindable var viewModel: AppViewModel
    let onClose: (() -> Void)?

    private struct QuickBookmark: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let url: String
        let icon: String
    }

    private let devBookmarks: [QuickBookmark] = [
        QuickBookmark(title: "localhost:3000", subtitle: "Next.js / React", url: "http://localhost:3000", icon: "desktopcomputer"),
        QuickBookmark(title: "localhost:5173", subtitle: "Vite Dev Server", url: "http://localhost:5173", icon: "bolt"),
        QuickBookmark(title: "localhost:8080", subtitle: "Local Backend", url: "http://localhost:8080", icon: "server.rack"),
        QuickBookmark(title: "Apple Developer", subtitle: "SwiftUI / AppKit 文档", url: "https://developer.apple.com/documentation", icon: "doc.text"),
        QuickBookmark(title: "Swift.org", subtitle: "Swift 语言文档", url: "https://www.swift.org/documentation/", icon: "swift"),
        QuickBookmark(title: "GitHub", subtitle: "代码仓库", url: "https://github.com", icon: "chevron.left.forwardslash.chevron.right"),
    ]

    public init(viewModel: AppViewModel, onClose: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onClose = onClose
    }

    private var hasActiveURL: Bool {
        !viewModel.browserURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Clearance for the unified 52pt browser tab bar in `UnifiedWorkspaceTitlebarRow`.
            // Use 53pt (52pt + 1pt) so macOS 26 `HostingScrollView` stays below the titlebar safe-area edge.
            Color.clear.frame(height: 53)

            // Full-width browser navigation & address bar inside the Browser tab
            HStack(spacing: 4) {
                Button {
                    viewModel.browserCommandToken = (UUID(), .back)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .disabled(!hasActiveURL || !viewModel.browserCanGoBack)
                .opacity(hasActiveURL && viewModel.browserCanGoBack ? 1 : 0.35)

                Button {
                    viewModel.browserCommandToken = (UUID(), .forward)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .disabled(!hasActiveURL || !viewModel.browserCanGoForward)
                .opacity(hasActiveURL && viewModel.browserCanGoForward ? 1 : 0.35)

                Button {
                    let configuredHome = viewModel.generalPreferences.defaultBrowserURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    if configuredHome.isEmpty {
                        viewModel.browserURLString = ""
                        viewModel.browserAddressDraft = ""
                        viewModel.browserIsLoading = false
                    } else {
                        viewModel.navigateBrowser(to: configuredHome)
                    }
                } label: {
                    Image(systemName: "house")
                        .font(.system(size: 11.5))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .help("返回起始页")

                if hasActiveURL {
                    Button {
                        viewModel.browserCommandToken = (UUID(), .reload)
                    } label: {
                        Image(systemName: viewModel.browserIsLoading ? "xmark" : "arrow.clockwise")
                            .font(.system(size: 11))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                }

                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    TextField("输入网址、localhost:端口 或关键词…", text: $viewModel.browserAddressDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .onSubmit { viewModel.navigateBrowser(to: viewModel.browserAddressDraft) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(HarnessTheme.subtleSurface)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                )

                if hasActiveURL {
                    Button {
                        viewModel.browserCaptureRequestID = UUID()
                    } label: {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 12))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                    .help("将当前网页标题、URL 与选中文本发送到对话输入框")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(HarnessTheme.subtleSurface.opacity(0.35))

            if hasActiveURL && viewModel.browserIsLoading {
                ProgressView(value: viewModel.browserProgress)
                    .progressViewStyle(.linear)
                    .tint(HarnessTheme.mintAccent)
            }

            if hasActiveURL {
                NativeWebView(
                    viewModel: viewModel,
                    onCapturedSummary: { url, title, selection in
                        Task {
                            await viewModel.sendBrowserSummaryToChat(url: url, title: title, selectedText: selection)
                        }
                    }
                )
            } else {
                startPageView
            }
        }
        .background(HarnessTheme.canvasBackground)
        .onAppear {
            if viewModel.browserAddressDraft.isEmpty {
                viewModel.browserAddressDraft = viewModel.browserURLString
            }
        }
        .onChange(of: viewModel.browserURLString) { _, newValue in
            viewModel.browserAddressDraft = newValue
        }
    }

    private var startPageView: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 28)

                VStack(spacing: 10) {
                    AppMascotView(size: 48)
                    Text("内置浏览器")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HarnessTheme.primaryText)
                    Text("直接预览本地开发服务或查阅技术文档，不再默认加载外部站点。")
                        .font(.system(size: 12))
                        .foregroundStyle(HarnessTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }

                // Centered Quick Search / URL Bar
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                    TextField("输入 localhost:3000、网址或搜索关键词…", text: $viewModel.browserAddressDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onSubmit { viewModel.navigateBrowser(to: viewModel.browserAddressDraft) }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(maxWidth: 380)
                .background(
                    Capsule(style: .continuous)
                        .fill(HarnessTheme.subtleSurface)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                )

                // Quick Dev & Docs Shortcuts
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)], spacing: 8) {
                    ForEach(devBookmarks) { item in
                        Button {
                            viewModel.navigateBrowser(to: item.url)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 13))
                                    .foregroundStyle(HarnessTheme.mintAccent)
                                    .frame(width: 22, height: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(HarnessTheme.primaryText)
                                        .lineLimit(1)
                                    Text(item.subtitle)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(HarnessTheme.tertiaryText)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(HarnessTheme.subtleSurface.opacity(0.55))
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 380)

                Spacer(minLength: 28)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectStyle(.none, for: .all)
    }
}

extension AppViewModel {
    public func navigateBrowser(to raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            normalized = trimmed
        } else if trimmed.hasPrefix("localhost") || trimmed.hasPrefix("127.0.0.1") {
            normalized = "http://\(trimmed)"
        } else if trimmed.contains(".") && !trimmed.contains(" ") {
            normalized = "https://\(trimmed)"
        } else {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            normalized = "https://duckduckgo.com/?q=\(encoded)"
        }
        browserURLString = normalized
        browserAddressDraft = normalized
        browserCommandToken = (UUID(), .load(normalized))
    }
}

private struct NativeWebView: NSViewRepresentable {
    @Bindable var viewModel: AppViewModel
    let onCapturedSummary: (String, String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel, onCapturedSummary: onCapturedSummary)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.bind(webView)
        if let url = URL(string: viewModel.browserURLString), !viewModel.browserURLString.isEmpty {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if let token = viewModel.browserCommandToken,
           token.id != context.coordinator.lastHandledCommandID {
            context.coordinator.lastHandledCommandID = token.id
            switch token.action {
            case .load(let urlStr):
                if let url = URL(string: urlStr) {
                    webView.load(URLRequest(url: url))
                }
            case .back:
                webView.goBack()
            case .forward:
                webView.goForward()
            case .reload:
                if webView.isLoading { webView.stopLoading() } else { webView.reload() }
            }
        }

        if let capID = viewModel.browserCaptureRequestID,
           capID != context.coordinator.lastCaptureID {
            context.coordinator.lastCaptureID = capID
            let js = "window.getSelection ? window.getSelection().toString() : ''"
            webView.evaluateJavaScript(js) { result, _ in
                let selected = (result as? String) ?? ""
                let url = webView.url?.absoluteString ?? viewModel.browserURLString
                let title = webView.title ?? viewModel.browserTitle
                Task { @MainActor in
                    onCapturedSummary(url, title, selected)
                }
            }
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let viewModel: AppViewModel
        let onCapturedSummary: (String, String, String) -> Void
        var lastHandledCommandID: UUID?
        var lastCaptureID: UUID?
        private var observations: [NSKeyValueObservation] = []

        init(viewModel: AppViewModel, onCapturedSummary: @escaping (String, String, String) -> Void) {
            self.viewModel = viewModel
            self.onCapturedSummary = onCapturedSummary
        }

        func bind(_ webView: WKWebView) {
            observations = [
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                    Task { @MainActor in self?.viewModel.browserProgress = wv.estimatedProgress }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                    Task { @MainActor in self?.viewModel.browserIsLoading = wv.isLoading }
                },
                webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                    Task { @MainActor in self?.viewModel.browserCanGoBack = wv.canGoBack }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                    Task { @MainActor in self?.viewModel.browserCanGoForward = wv.canGoForward }
                },
                webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                    Task { @MainActor in
                        if let t = wv.title, !t.isEmpty { self?.viewModel.browserTitle = t }
                    }
                },
                webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                    Task { @MainActor in
                        if let u = wv.url?.absoluteString { self?.viewModel.browserURLString = u }
                    }
                },
            ]
        }

        func teardown() {
            observations.forEach { $0.invalidate() }
            observations.removeAll()
        }
    }
}
