import Foundation
import SwiftData
import UIKit
import WebKit

/// Opens a restaurant's website out of sight, finds its menu pages and reads them.
@MainActor
final class MenuLoader: NSObject, ObservableObject, WKNavigationDelegate {
    enum Phase: Equatable {
        case idle
        case working(String)
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published private(set) var gettingPhotos = false
    @Published private(set) var photoStatus = ""

    private enum Landing { case page, pdf(URL), image(URL) }

    private var webView: WKWebView?
    private var waiting: CheckedContinuation<Landing, Error>?
    private var navigation = 0
    private var photosAgain = false

    var isWorking: Bool { if case .working = phase { return true } else { return false } }

    // MARK: - From the website

    func load(_ restaurant: Restaurant, context: ModelContext) async {
        guard !isWorking else { return }
        guard let start = Self.webURL(restaurant.website) else {
            phase = .failed("Apple Maps doesn't list a website for this restaurant.")
            return
        }
        phase = .working("Opening the website…")
        defer { closeWebView() }

        var queue: [PageLink] = [PageLink(url: start.absoluteString, text: "", score: 99, kind: "page")]
        var visited = Set<String>()
        var menus: [[ParsedSection]] = []
        var photos: [PagePhoto] = []
        var source = ""
        var opened = false
        let deadline = Date().addingTimeInterval(150)

        while !queue.isEmpty, visited.count < 18, Date() < deadline, !Task.isCancelled {
            let link = queue.removeFirst()
            guard visited.insert(link.url).inserted, let url = URL(string: link.url) else { continue }
            let total = Self.count(menus)
            // Once there's a real menu, only open links that are clearly more of it.
            if total >= 8 && link.score < 6 { continue }
            if visited.count > 1 { phase = .working(link.text.isEmpty ? "Reading the menu…" : "Reading “\(link.text)”…") }

            var found: [ParsedSection] = []
            do {
                let landing: Landing
                switch link.kind {
                case "pdf": landing = .pdf(url)
                case "image": landing = .image(url)
                default: landing = try await open(url)
                }
                switch landing {
                case .pdf(let file): found = await readPDF(file)
                case .image(let file): found = await readPictures([file])
                case .page:
                    guard let webView else { break }
                    var page = try await MenuEngine.read(webView)
                    if page.count == 0 && page.links.isEmpty {
                        // Some ordering sites draw the menu a few seconds after loading.
                        try await Task.sleep(for: .seconds(3))
                        page = try await MenuEngine.read(webView)
                    }
                    found = page.sections
                    photos += page.photos
                    if page.count < 4, !page.pictures.isEmpty {
                        phase = .working("Reading the menu pictures…")
                        let scanned = await readPictures(page.pictures.compactMap { URL(string: $0) })
                        if Self.count([scanned]) > page.count { found = scanned }
                    }
                    for next in page.links where !visited.contains(next.url) && !queue.contains(where: { $0.url == next.url }) { queue.append(next) }
                    queue.sort { $0.score > $1.score }
                }
                opened = true
            } catch is CancellationError {
                break
            } catch {
                continue
            }
            // A stray price or two on a home page isn't a menu.
            if Self.count([found]) >= 3 {
                menus.append(found)
                if source.isEmpty { source = link.url }
            }
        }

        guard !Task.isCancelled else { phase = .idle; return }
        let menu = MenuEngine.merge(menus, photos: photos)
        guard Self.count([menu]) >= 3 else {
            phase = .failed(opened ? "The website opened, but its menu isn't in a form the app could read." : "The restaurant's website didn't open.")
            return
        }
        MenuStore.apply(menu, to: restaurant, replacing: true, source: source, context: context)
        phase = .idle
        await fillPhotos(restaurant)
    }

    // MARK: - From a page, photos or a file the user picked

    /// Adds whatever menu the visible browser is showing. Returns how many dishes it found.
    func grab(from webView: WKWebView, isFile: Bool) async -> [ParsedSection] {
        guard let url = webView.url else { return [] }
        if isFile || url.pathExtension.lowercased() == "pdf" { return await readPDF(url) }
        if ["jpg", "jpeg", "png", "webp"].contains(url.pathExtension.lowercased()) { return await readPictures([url]) }
        guard let page = try? await MenuEngine.read(webView) else { return [] }
        if page.count < 4, !page.pictures.isEmpty {
            let scanned = await readPictures(page.pictures.compactMap { URL(string: $0) })
            if Self.count([scanned]) > page.count { return scanned }
        }
        return MenuEngine.merge([page.sections], photos: page.photos)
    }

    func add(_ sections: [ParsedSection], to restaurant: Restaurant, source: String, context: ModelContext) async {
        MenuStore.apply(sections, to: restaurant, replacing: false, source: source, context: context)
        phase = .idle
        await fillPhotos(restaurant)
    }

    func scan(_ images: [UIImage], into restaurant: Restaurant, context: ModelContext) async {
        guard !images.isEmpty else { return }
        phase = .working("Reading the printed menu…")
        var pages: [[TextBox]] = []
        for image in images { pages.append(await TextScanner.boxes(in: image)) }
        let menu = MenuEngine.parse(pages: pages)
        guard Self.count([menu]) > 0 else {
            phase = .failed("No dishes with prices showed up in that photo. Try again closer up, one page at a time, in good light.")
            return
        }
        await add(menu, to: restaurant, source: "", context: context)
    }

    func fillPhotos(_ restaurant: Restaurant) async {
        // A menu refreshed while photos are loading has new dishes to look up afterwards.
        guard !gettingPhotos else { photosAgain = true; return }
        gettingPhotos = true
        repeat {
            photosAgain = false
            photoStatus = "Getting photos…"
            await PhotoFetcher.fill(restaurant) { self.photoStatus = $0 }
        } while photosAgain && !Task.isCancelled
        gettingPhotos = false
    }

    private func readPDF(_ url: URL) async -> [ParsedSection] {
        guard let data = await PhotoFetcher.download(url) else { return [] }
        return MenuEngine.parse(pages: await TextScanner.pages(inPDF: data))
    }

    private func readPictures(_ urls: [URL]) async -> [ParsedSection] {
        var pages: [[TextBox]] = []
        for url in urls.prefix(6) {
            if let data = await PhotoFetcher.download(url), let image = UIImage(data: data) {
                pages.append(await TextScanner.boxes(in: image))
            }
        }
        return MenuEngine.parse(pages: pages)
    }

    static func count(_ menus: [[ParsedSection]]) -> Int {
        menus.reduce(0) { $0 + $1.reduce(0) { $0 + $1.items.count } }
    }

    static func webURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let full = trimmed.lowercased().hasPrefix("http") ? trimmed : "https://" + trimmed
        guard let url = URL(string: full), url.host() != nil else { return nil }
        return url
    }

    // MARK: - Hidden web view

    private func open(_ url: URL) async throws -> Landing {
        let view = webView ?? makeWebView()
        navigation += 1
        let mine = navigation
        let landing: Landing = try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            view.load(URLRequest(url: url, timeoutInterval: 25))
            Task { [weak self] in
                // Ads and trackers can keep a page "loading" forever, so read what's there after 15 seconds.
                try? await Task.sleep(for: .seconds(15))
                if self?.navigation == mine { self?.finish(.success(.page)) }
            }
        }
        if case .page = landing { try await Task.sleep(for: .seconds(1.2)) }
        return landing
    }

    private func finish(_ result: Result<Landing, Error>) {
        let continuation = waiting
        waiting = nil
        continuation?.resume(with: result)
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 430, height: 900), configuration: configuration)
        view.navigationDelegate = self
        view.isUserInteractionEnabled = false
        // Pages only finish drawing when they're in a window, so it sits behind the app.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows.first?.insertSubview(view, at: 0)
        webView = view
        return view
    }

    private func closeWebView() {
        finish(.failure(CancellationError()))
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(.success(.page))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { finish(.failure(MenuError.offline)) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { finish(.failure(MenuError.offline)) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard navigationResponse.isForMainFrame, let url = navigationResponse.response.url else { return .allow }
        let type = navigationResponse.response.mimeType ?? ""
        if type == "application/pdf" { finish(.success(.pdf(url))); return .cancel }
        if type.hasPrefix("image/") { finish(.success(.image(url))); return .cancel }
        return .allow
    }
}
