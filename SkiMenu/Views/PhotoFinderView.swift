import SwiftUI
import WebKit

/// Google Images inside the app: open a picture, then keep it as the dish's photo.
struct PhotoFinderView: View {
    let start: URL
    let onPhoto: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser = BrowserModel()
    @State private var saving = false
    @State private var failed = false

    /// The biggest picture on screen, which is the one the user has opened.
    private static let finder = """
    let best = null, size = 0;
    for (const im of document.images) {
      const r = im.getBoundingClientRect();
      const w = Math.min(r.right, innerWidth) - Math.max(r.left, 0), h = Math.min(r.bottom, innerHeight) - Math.max(r.top, 0);
      if (w < 100 || h < 80 || getComputedStyle(im).visibility === "hidden") continue;
      if (w * h > size) { size = w * h; best = { src: im.currentSrc || im.src, x: Math.max(r.left, 0), y: Math.max(r.top, 0), w, h }; }
    }
    return best;
    """

    var body: some View {
        NavigationStack {
            WebPane(webView: browser.webView)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 6) {
                        Text("Tap a picture to open it, then tap the button.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button { Task { await save() } } label: {
                            HStack(spacing: 8) {
                                if saving { ProgressView().tint(.white) }
                                Text(saving ? "Saving…" : "Use This Photo").fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(saving)
                    }
                    .padding()
                    .background(.bar)
                }
                .navigationTitle("Find a Photo")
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
                .alert("Couldn't use that picture", isPresented: $failed) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Tap a picture so it opens large, then try again.")
                }
        }
        .onAppear { if browser.webView.url == nil { browser.webView.load(URLRequest(url: start)) } }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let web = browser.webView
        guard let value = try? await web.callAsyncJavaScript(Self.finder, arguments: [:], in: nil, contentWorld: .defaultClient),
              let found = value as? [String: Any], let source = found["src"] as? String else {
            failed = true
            return
        }
        var data: Data?
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ",") {
            data = Data(base64Encoded: String(source[source.index(after: comma)...]), options: .ignoreUnknownCharacters)
        } else if let url = URL(string: source), url.scheme?.hasPrefix("http") == true {
            data = await PhotoFetcher.download(url, referer: web.url?.absoluteString ?? "")
        }
        if let data, PhotoFetcher.shrink(data) != nil {
            onPhoto(data)
            dismiss()
            return
        }
        // Some sites only hand their pictures to a browser, so copy it from the screen.
        let number = { (key: String) in (found[key] as? NSNumber)?.doubleValue ?? 0 }
        let area = WKSnapshotConfiguration()
        area.rect = CGRect(x: number("x"), y: number("y"), width: number("w"), height: number("h"))
        if let picture = try? await web.takeSnapshot(configuration: area), let copy = picture.jpegData(compressionQuality: 0.9) {
            onPhoto(copy)
            dismiss()
        } else {
            failed = true
        }
    }
}
