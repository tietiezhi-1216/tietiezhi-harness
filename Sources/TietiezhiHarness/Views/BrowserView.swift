import SwiftUI
import WebKit

public struct BrowserView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var addressInput = LocalState("")

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Browser toolbar
            HStack(spacing: 8) {
                Button {
                    viewModel.browserCommandToken = (UUID(), .back)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!viewModel.browserCanGoBack)

                Button {
                    viewModel.browserCommandToken = (UUID(), .forward)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!viewModel.browserCanGoForward)

                Button {
                    viewModel.browserCommandToken = (UUID(), .reload)
                } label: {
                    Image(systemName: viewModel.browserIsLoading ? "xmark" : "arrow.clockwise")
                }

                TextField("输入网址或搜索内容…", text: $addressInput.value)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit {
                        navigate(to: addressInput.value)
                    }

                Button("前往") {
                    navigate(to: addressInput.value)
                }
                .controlSize(.small)

                Button {
                    viewModel.browserCaptureRequestID = UUID()
                } label: {
                    Label("发送页面摘要到对话", systemImage: "text.bubble")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            if viewModel.browserIsLoading {
                ProgressView(value: viewModel.browserProgress)
                    .progressViewStyle(.linear)
            }

            Divider()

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
