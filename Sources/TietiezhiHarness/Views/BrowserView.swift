import SwiftUI
import WebKit

public struct BrowserView: View {
    @Bindable var viewModel: AppViewModel
    let onClose: (() -> Void)?
    @StateObject private var addressInput = LocalState("")

    public init(viewModel: AppViewModel, onClose: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    viewModel.browserCommandToken = (UUID(), .back)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(HarnessIconToggleStyle())
                .disabled(!viewModel.browserCanGoBack)
                .opacity(viewModel.browserCanGoBack ? 1 : 0.35)

                Button {
                    viewModel.browserCommandToken = (UUID(), .forward)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(HarnessIconToggleStyle())
                .disabled(!viewModel.browserCanGoForward)
                .opacity(viewModel.browserCanGoForward ? 1 : 0.35)

                Button {
                    viewModel.browserCommandToken = (UUID(), .reload)
                } label: {
                    Image(systemName: viewModel.browserIsLoading ? "xmark" : "arrow.clockwise")
                }
                .buttonStyle(HarnessIconToggleStyle())

                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    TextField("输入网址或搜索…", text: $addressInput.value)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .onSubmit { navigate(to: addressInput.value) }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(HarnessTheme.secondarySurface.opacity(0.75))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                )

                Button {
                    viewModel.browserCaptureRequestID = UUID()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 11))
                        Text("引用")
                    }
                }
                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                .help("将当前网页标题、URL 与选中文本发送到对话输入框")

                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(HarnessIconToggleStyle())
                    .help("关闭内置浏览器")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(HarnessTheme.sidebarBackground)

            if viewModel.browserIsLoading {
                ProgressView(value: viewModel.browserProgress)
                    .progressViewStyle(.linear)
                    .tint(HarnessTheme.mintAccent)
            }

            Rectangle().fill(HarnessTheme.hairlineBorder).frame(height: 1)

            NativeWebView(
                viewModel: viewModel,
                onCapturedSummary: { url, title, selection in
                    Task {
                        await viewModel.sendBrowserSummaryToChat(url: url, title: title, selectedText: selection)
                    }
                }
            )
        }
        .onAppear {
            if addressInput.value.isEmpty {
                addressInput.value = viewModel.browserURLString
            }
        }
        .onChange(of: viewModel.browserURLString) { _, newValue in
            addressInput.value = newValue
        }
    }

    private func navigate(to raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            normalized = trimmed
        } else if trimmed.contains(".") && !trimmed.contains(" ") {
            normalized = "https://\(trimmed)"
        } else {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            normalized = "https://duckduckgo.com/?q=\(encoded)"
        }
        viewModel.browserURLString = normalized
        viewModel.browserCommandToken = (UUID(), .load(normalized))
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
        if let url = URL(string: viewModel.browserURLString) {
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
    }
}
