import SwiftUI
import SafariServices
import UIKit

enum ImageCache {
    static let shared: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 150
        return cache
    }()
}

/// A dish's photo. Example photos are always labeled, so they're never mistaken for the restaurant's own dish.
struct DishImage: View {
    let dish: Dish?
    var iconSize: CGFloat = 26
    var showsLabel = true
    @ObservedObject private var examples = ExamplePhotos.shared

    private var real: UIImage? {
        guard let dish, let data = dish.imageData else { return nil }
        let key = "\(dish.id.uuidString)-\(data.count)" as NSString
        if let cached = ImageCache.shared.object(forKey: key) { return cached }
        guard let image = UIImage(data: data) else { return nil }
        ImageCache.shared.setObject(image, forKey: key)
        return image
    }

    var body: some View {
        let photo = real
        let example = photo == nil ? examples.image(for: dish?.exampleTitle ?? "") : nil
        Rectangle()
            .fill(.clear)
            .overlay {
                if let image = photo ?? example {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.18)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay {
                            Image(systemName: "fork.knife")
                                .font(.system(size: iconSize, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if example != nil && showsLabel {
                    Text("Example")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(5)
                }
            }
            .accessibilityLabel(photo != nil ? "Photo of \(dish?.name ?? "dish")" : example != nil ? "Example photo, not from this restaurant" : "No photo")
    }
}

struct StarRating: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    rating = rating == star ? 0 : star
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.title2)
                        .foregroundStyle(star <= rating ? Color.yellow : Color.secondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(star) star\(star == 1 ? "" : "s")")
            }
        }
    }
}

struct WebLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct CameraView: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraView
        init(_ parent: CameraView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPhoto(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
