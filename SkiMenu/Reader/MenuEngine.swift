import Foundation
import JavaScriptCore
import WebKit

/// Runs MenuReader.js, which turns pages and text into dishes.
@MainActor
enum MenuEngine {
    static let source: String = {
        guard let url = Bundle.main.url(forResource: "MenuReader", withExtension: "js"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }()

    private static let script: JSValue? = {
        guard let context = JSContext() else { return nil }
        context.evaluateScript(source)
        return context.objectForKeyedSubscript("SkiMenu")
    }()

    private static func call(_ method: String, _ arguments: [Any]) -> String? {
        guard let value = script?.invokeMethod(method, withArguments: arguments), value.isString else { return nil }
        return value.toString()
    }

    private static func json<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func sections(_ text: String?) -> [ParsedSection] {
        guard let text else { return [] }
        return (try? JSONDecoder().decode([ParsedSection].self, from: Data(text.utf8))) ?? []
    }

    static func generic(name: String, details: String, section: String) -> String {
        call("generic", [name, details, section]) ?? ""
    }

    static func parse(pages: [[TextBox]]) -> [ParsedSection] {
        sections(call("parseBoxes", [json(pages)]))
    }

    static func merge(_ menus: [[ParsedSection]], photos: [PagePhoto]) -> [ParsedSection] {
        sections(call("mergeJSON", [json(menus), json(photos)]))
    }

    /// Reads the menu on the page a web view is showing.
    static func read(_ webView: WKWebView) async throws -> PageResult {
        let value = try await webView.callAsyncJavaScript(source + "\nreturn await globalThis.SkiMenu.readPage();",
                                                          arguments: [:], in: nil, contentWorld: .defaultClient)
        guard let text = value as? String else { throw MenuError.unreadable }
        return try JSONDecoder().decode(PageResult.self, from: Data(text.utf8))
    }
}

enum MenuError: LocalizedError {
    case unreadable
    case offline

    var errorDescription: String? {
        switch self {
        case .unreadable: return "Couldn't read a menu here."
        case .offline: return "Couldn't open that page. Check your connection."
        }
    }
}
