import SwiftUI
import PhotosUI

struct DishView: View {
    @Bindable var dish: Dish
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @ObservedObject private var examples = ExamplePhotos.shared

    @State private var picked: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var web: WebLink?

    private var showsExample: Bool { dish.imageData == nil && examples.image(for: dish.exampleTitle) != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DishImage(dish: dish, iconSize: 60)
                        .frame(height: 300)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    if showsExample { exampleNote }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(dish.name).font(.title.weight(.bold))
                        if !dish.price.isEmpty { Text(dish.price.replacingOccurrences(of: " / ", with: "\n")).font(.title3) }
                        if !dish.details.isEmpty { Text(dish.details).foregroundStyle(.secondary) }
                    }

                    order

                    Button { web = photoSearch } label: {
                        Label("Find a Photo on Google", systemImage: "photo.on.rectangle.angled").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your rating").font(.headline)
                        StarRating(rating: Binding(get: { dish.rating }, set: { dish.rating = $0; keep() }))
                        if let last = dish.lastOrderedAt {
                            Text("Ordered \(dish.timesOrdered) time\(dish.timesOrdered == 1 ? "" : "s"), last on \(last.formatted(date: .abbreviated, time: .omitted))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Notes").font(.headline)
                        TextField("Get it without onions…", text: $dish.notes, axis: .vertical)
                            .lineLimit(2...6)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    photoMenu
                    Button { dish.isFavorite.toggle(); keep() } label: {
                        Image(systemName: dish.isFavorite ? "heart.fill" : "heart").foregroundStyle(.red)
                    }
                    .accessibilityLabel(dish.isFavorite ? "Remove from favorites" : "Add to favorites")
                }
            }
        }
        .onDisappear {
            if !dish.notes.isEmpty { keep() }
            try? context.save()
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { setPhoto(data) }
                picked = nil
            }
        }
        .photosPicker(isPresented: $showLibrary, selection: $picked, matching: .images)
        .fullScreenCover(isPresented: $showCamera) {
            CameraView { image in if let data = image.jpegData(compressionQuality: 0.9) { setPhoto(data) } }
                .ignoresSafeArea()
        }
        .fullScreenCover(item: $web) { link in
            PhotoFinderView(start: link.url) { data in setPhoto(data) }
        }
    }

    private var exampleNote: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("This is an example of the dish. It isn't this restaurant's photo.")
            if let page = ExamplePhotos.page(for: dish.exampleTitle) {
                if dish.exampleTitle.hasPrefix("File:") {
                    Link("Photo: \(dish.exampleCredit.isEmpty ? "see details" : dish.exampleCredit), Wikimedia Commons", destination: page)
                } else {
                    Link("Photo from Wikipedia: \(dish.exampleTitle)", destination: page)
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var order: some View {
        if dish.inOrder == 0 {
            Button { dish.inOrder = 1; keep() } label: {
                Text("Add to My Order").fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else {
            Stepper("\(dish.inOrder) in My Order", value: $dish.inOrder, in: 0...20)
                .font(.headline)
        }
    }

    private var photoMenu: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { showCamera = true } label: { Label("Take a Photo", systemImage: "camera") }
            }
            Button { showLibrary = true } label: { Label("Choose a Photo", systemImage: "photo") }
            if showsExample {
                Button(role: .destructive) {
                    dish.exampleTitle = ""
                    dish.exampleSearched = true
                    try? context.save()
                } label: { Label("Wrong Dish? Hide Photo", systemImage: "eye.slash") }
            }
            if dish.imageData != nil {
                Button(role: .destructive) {
                    dish.imageData = nil
                    dish.photoIsMine = false
                    dish.imageURL = ""
                    Task { await ExamplePhotos.shared.load([dish.exampleTitle]) }
                } label: { Label("Remove Photo", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "camera")
        }
        .accessibilityLabel("Change photo")
    }

    private var photoSearch: WebLink? {
        var parts = URLComponents(string: "https://www.google.com/search")
        let place = [dish.restaurant?.name, dish.restaurant?.city].compactMap { $0 }.joined(separator: " ")
        parts?.queryItems = [URLQueryItem(name: "udm", value: "2"), URLQueryItem(name: "q", value: "\(place) \(dish.name)")]
        return parts?.url.map { WebLink(url: $0) }
    }

    private func setPhoto(_ data: Data) {
        guard let small = PhotoFetcher.shrink(data) else { return }
        dish.imageData = small
        dish.photoIsMine = true
        keep()
    }

    /// Anything the user adds to a dish also saves the restaurant.
    private func keep() {
        dish.restaurant?.isSaved = true
        try? context.save()
    }
}
