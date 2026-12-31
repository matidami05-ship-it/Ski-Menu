import SwiftUI
import WebKit

@MainActor
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var title = ""
    @Published var loading = false
    @Published var canGoBack = false
    let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    private(set) var showsPDF = false

    override init() {
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    private func refresh() {
        title = webView.url?.host() ?? ""
        loading = webView.isLoading
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { refresh() }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { refresh() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { refresh() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { refresh() }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame { showsPDF = navigationResponse.response.mimeType == "application/pdf" }
        return .allow
    }

    /// Links that ask for a new tab open here instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.request.url != nil { webView.load(navigationAction.request) }
        return nil
    }
}

private struct WebPane: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// Lets the user open the menu themselves, then reads whatever page they're on.
struct MenuBrowserView: View {
    let start: URL
    let loader: MenuLoader
    let onMenu: ([ParsedSection], String) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser = BrowserModel()
    @State private var reading = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            WebPane(webView: browser.webView)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 6) {
                        Text("Open the page that shows the dishes, then tap the button.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            Task { await grab() }
                        } label: {
                            HStack(spacing: 8) {
                                if reading { ProgressView().tint(.white) }
                                Text(reading ? "Reading this page…" : "Use This Menu").fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(reading || browser.loading && browser.title.isEmpty)
                    }
                    .padding()
                    .background(.bar)
                }
                .navigationTitle(browser.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if browser.loading { ProgressView() }
                        Button { browser.webView.goBack() } label: { Image(systemName: "chevron.left") }
                            .disabled(!browser.canGoBack)
                            .accessibilityLabel("Back")
                    }
                }
                .alert("No dishes found on this page", isPresented: $failed) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Try the restaurant's menu or online ordering page. If the menu only exists on paper, scan it instead.")
                }
        }
        .interactiveDismissDisabled(reading)
        .onAppear { if browser.webView.url == nil { browser.webView.load(URLRequest(url: start)) } }
    }

    private func grab() async {
        reading = true
        let menu = await loader.grab(from: browser.webView, isFile: browser.showsPDF)
        reading = false
        guard MenuLoader.count([menu]) > 0 else {
            failed = true
            return
        }
        onMenu(menu, browser.webView.url?.absoluteString ?? "")
        dismiss()
    }
}
