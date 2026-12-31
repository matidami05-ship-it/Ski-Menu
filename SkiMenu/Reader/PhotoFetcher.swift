import Foundation
import ImageIO
import UIKit

enum PhotoFetcher {
    static let agent = "SkiMenu/1.0 (https://github.com/matidami05-ship-it; iPhone app)"

    static func download(_ url: URL, referer: String = "") async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        if !referer.isEmpty { request.setValue(referer, forHTTPHeaderField: "Referer") }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        return data
    }

    /// Shrinks a picture so saved menus stay small.
    static func shrink(_ data: Data, to pixels: Int = 1100) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width >= 80, image.height >= 80 else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
    }

    static func photo(at address: String, referer: String) async -> Data? {
        guard let url = URL(string: address), let data = await download(url, referer: referer) else { return nil }
        return shrink(data)
    }

    /// Saves each dish's real photo from the restaurant's site, then fills gaps with example photos.
    @MainActor
    static func fill(_ restaurant: Restaurant) async {
        let referer = restaurant.menuSource
        let waiting = restaurant.sortedDishes.filter { $0.imageData == nil && !$0.imageURL.isEmpty }
        for start in stride(from: 0, to: waiting.count, by: 6) {
            if Task.isCancelled { return }
            let batch = Array(waiting[start..<min(start + 6, waiting.count)])
            var found: [String: Data] = [:]
            await withTaskGroup(of: (String, Data?).self) { group in
                for address in Set(batch.map(\.imageURL)) {
                    group.addTask { (address, await photo(at: address, referer: referer)) }
                }
                for await (address, data) in group { if let data { found[address] = data } }
            }
            // The menu may have been refreshed meanwhile, which deletes dishes.
            for dish in batch where !dish.isDeleted && dish.modelContext != nil {
                if let data = found[dish.imageURL] { dish.imageData = data }
            }
        }
        let titles = Set(restaurant.dishes.filter { $0.imageData == nil && !$0.exampleTitle.isEmpty }.map(\.exampleTitle))
        await ExamplePhotos.shared.load(titles)
        try? restaurant.modelContext?.save()
    }
}

/// Photos of common dishes from Wikipedia, kept once on the phone and shared by every menu.
@MainActor
final class ExamplePhotos: ObservableObject {
    static let shared = ExamplePhotos()

    @Published private(set) var version = 0
    private let folder: URL
    private var memory: [String: UIImage] = [:]

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("Examples", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ title: String) -> URL {
        let name = title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "dish"
        return folder.appendingPathComponent(name + ".jpg")
    }

    func image(for title: String) -> UIImage? {
        guard !title.isEmpty else { return nil }
        if let image = memory[title] { return image }
        guard let image = UIImage(contentsOfFile: file(title).path) else { return nil }
        memory[title] = image
        return image
    }

    static func page(for title: String) -> URL? {
        var parts = URLComponents(string: "https://en.wikipedia.org")
        parts?.path = "/wiki/" + title.replacingOccurrences(of: " ", with: "_")
        return parts?.url
    }

    private struct Reply: Decodable {
        struct Change: Decodable { var from: String; var to: String }
        struct Thumb: Decodable { var source: String }
        struct Page: Decodable { var title: String; var thumbnail: Thumb? }
        struct Query: Decodable { var normalized: [Change]?; var redirects: [Change]?; var pages: [Page]? }
        var query: Query?
    }

    func load(_ titles: Set<String>) async {
        let needed = titles.filter { !$0.isEmpty && !FileManager.default.fileExists(atPath: file($0).path) }.sorted()
        for start in stride(from: 0, to: needed.count, by: 50) {
            let batch = Array(needed[start..<min(start + 50, needed.count)])
            var parts = URLComponents(string: "https://en.wikipedia.org/w/api.php")
            parts?.queryItems = [
                .init(name: "action", value: "query"), .init(name: "format", value: "json"), .init(name: "formatversion", value: "2"),
                .init(name: "redirects", value: "1"), .init(name: "prop", value: "pageimages"), .init(name: "piprop", value: "thumbnail"),
                .init(name: "pithumbsize", value: "960"), .init(name: "pilimit", value: "50"),
                .init(name: "titles", value: batch.joined(separator: "|"))
            ]
            guard let url = parts?.url, let data = await PhotoFetcher.download(url),
                  let query = (try? JSONDecoder().decode(Reply.self, from: data))?.query else { continue }
            var moved: [String: String] = [:]
            for change in (query.normalized ?? []) + (query.redirects ?? []) { moved[change.from] = change.to }
            var pictures: [String: String] = [:]
            for page in query.pages ?? [] { if let source = page.thumbnail?.source, !source.contains(".svg") { pictures[page.title] = source } }
            for title in batch {
                if Task.isCancelled { return }
                var target = title
                for _ in 0..<3 { target = moved[target] ?? target }
                guard let source = pictures[target], let link = URL(string: source),
                      let raw = await PhotoFetcher.download(link),
                      let small = PhotoFetcher.shrink(raw, to: 900) else { continue }
                try? small.write(to: file(title))
                version += 1
            }
        }
    }
}
