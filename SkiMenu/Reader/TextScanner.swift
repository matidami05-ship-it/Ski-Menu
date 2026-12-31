import Foundation
import PDFKit
import UIKit
import Vision

/// A line of recognized text. Positions run from 0 to 1 with y going down.
struct TextBox: Codable {
    var t: String
    var x: Double
    var y: Double
    var w: Double
    var h: Double
}

/// Reads text from photographed menus and PDF menus, on the phone.
enum TextScanner {
    static func boxes(in image: UIImage) async -> [TextBox] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            try? handler.perform([request])
            return (request.results ?? []).compactMap { observation -> TextBox? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let r = observation.boundingBox
                return TextBox(t: text, x: Double(r.minX), y: Double(1 - r.maxY), w: Double(r.width), h: Double(r.height))
            }
        }.value
    }

    static func pages(inPDF data: Data) async -> [[TextBox]] {
        guard let document = PDFDocument(data: data) else { return [] }
        var result: [[TextBox]] = []
        for index in 0..<min(document.pageCount, 10) {
            if Task.isCancelled { break }
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .cropBox)
            let scale = 2400 / max(bounds.width, bounds.height, 1)
            let picture = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .cropBox)
            result.append(await boxes(in: picture))
        }
        return result
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
