import SwiftUI
import SwiftData
import PhotosUI
import VisionKit

struct RestaurantView: View {
    @Bindable var restaurant: Restaurant
    @Environment(\.modelContext) private var context
    @StateObject private var loader = MenuLoader()

    @AppStorage("menuGrid") private var grid = false
    @State private var search = ""
    @State private var favoritesOnly = false
    @State private var openDish: Dish?
    @State private var showOrder = false
    @State private var showScanner = false
    @State private var showPicker = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var browsing: WebLink?

    private struct MenuGroup: Identifiable {
        let name: String
        let dishes: [Dish]
        var id: String { name }
    }

    private var groups: [MenuGroup] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        var names: [String] = []
        var map: [String: [Dish]] = [:]
        for dish in restaurant.sortedDishes {
            if favoritesOnly && !dish.isFavorite { continue }
            if !q.isEmpty && !dish.matches(q) { continue }
            if map[dish.section] == nil { names.append(dish.section) }
            map[dish.section, default: []].append(dish)
        }
        return names.map { MenuGroup(name: $0, dishes: map[$0] ?? []) }
    }

    var body: some View {
        content
            .navigationTitle(restaurant.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) { if restaurant.orderCount > 0 { orderBar } }
            .task(id: restaurant.id) {
                if restaurant.dishes.isEmpty {
                    await loader.load(restaurant, context: context)
                } else {
                    // Finish any photos that were still downloading last time.
                    await loader.fillPhotos(restaurant)
                }
            }
            .sheet(item: $openDish) { DishView(dish: $0) }
            .sheet(isPresented: $showOrder) { OrderView(restaurant: restaurant) }
            .fullScreenCover(isPresented: $showScanner) {
                ScannerView { images in Task { await loader.scan(images, into: restaurant, context: context) } }
                    .ignoresSafeArea()
            }
            .fullScreenCover(item: $browsing) { link in
                MenuBrowserView(start: link.url, loader: loader) { menu, source in
                    Task { await loader.add(menu, to: restaurant, source: source, context: context) }
                }
            }
            .photosPicker(isPresented: $showPicker, selection: $picked, maxSelectionCount: 10, matching: .images)
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                picked = []
                Task {
                    var images: [UIImage] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { images.append(image) }
                    }
                    await loader.scan(images, into: restaurant, context: context)
                }
            }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if restaurant.dishes.isEmpty {
            ScrollView { emptyState.padding(.top, 70).padding(.horizontal, 24).frame(maxWidth: .infinity) }
        } else {
            menu
        }
    }

    private var menu: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    header.padding(.horizontal)
                    status.padding(.horizontal)
                    let shown = groups
                    if shown.count > 1 { sectionBar(shown, proxy: proxy) }
                    if shown.isEmpty {
                        ContentUnavailableView(favoritesOnly ? "No favorites here" : "No matching dishes",
                                               systemImage: favoritesOnly ? "heart" : "magnifyingglass")
                            .padding(.top, 40)
                    }
                    ForEach(shown) { group in
                        Text(group.name)
                            .font(.title2.weight(.bold))
                            .padding(.horizontal)
                            .padding(.top, 22)
                            .padding(.bottom, 8)
                            .id(group.id)
                        if grid { photoGrid(group.dishes) } else { list(group.dishes) }
                    }
                    footer.padding()
                }
            }
        }
        .searchable(text: $search, prompt: "Search this menu")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            let place = [restaurant.address, restaurant.city].filter { !$0.isEmpty }.joined(separator: ", ")
            if !place.isEmpty { Text(place).font(.subheadline).foregroundStyle(.secondary) }
            HStack(spacing: 10) {
                Button {
                    restaurant.isSaved.toggle()
                    try? context.save()
                } label: {
                    Label(restaurant.isSaved ? "Saved" : "Save Menu", systemImage: restaurant.isSaved ? "bookmark.fill" : "bookmark")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                Button { favoritesOnly.toggle() } label: {
                    Label("Favorites", systemImage: favoritesOnly ? "heart.fill" : "heart")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var status: some View {
        switch loader.phase {
        case .working(let text):
            HStack(spacing: 10) { ProgressView(); Text(text) }.font(.subheadline).padding(.top, 12)
        case .failed(let text):
            Label(text, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.secondary).padding(.top, 12)
        case .idle:
            if loader.gettingPhotos {
                HStack(spacing: 10) { ProgressView(); Text(loader.photoStatus) }
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 12)
            }
        }
    }

    private func sectionBar(_ groups: [MenuGroup], proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(groups) { group in
                    Button { withAnimation { proxy.scrollTo(group.id, anchor: .top) } } label: {
                        Text(group.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color(.secondarySystemBackground), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
        .padding(.top, 14)
    }

    private func list(_ dishes: [Dish]) -> some View {
        ForEach(dishes) { dish in
            Button { openDish = dish } label: { DishRow(dish: dish) }
                .buttonStyle(.plain)
                .contextMenu { actions(dish) }
            Divider().padding(.leading)
        }
    }

    private func photoGrid(_ dishes: [Dish]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 14, alignment: .top)], spacing: 18) {
            ForEach(dishes) { dish in
                Button { openDish = dish } label: { DishCard(dish: dish) }
                    .buttonStyle(.plain)
                    .contextMenu { actions(dish) }
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private func actions(_ dish: Dish) -> some View {
        Button {
            dish.inOrder += 1
            restaurant.isSaved = true
        } label: { Label("Add to My Order", systemImage: "plus") }
        Button {
            dish.isFavorite.toggle()
            if dish.isFavorite { restaurant.isSaved = true }
        } label: { Label(dish.isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: dish.isFavorite ? "heart.slash" : "heart") }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let date = restaurant.menuUpdatedAt {
                Text("Menu read \(date.formatted(date: .abbreviated, time: .omitted)). Dishes and prices can change, so check with the restaurant, especially about allergies.")
            }
            Text("Photos marked “Example” come from Wikipedia and Wikimedia Commons and show that kind of dish, not this restaurant's version.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            switch loader.phase {
            case .working(let text):
                ProgressView().controlSize(.large)
                Text(text).font(.headline).multilineTextAlignment(.center)
                Text("This can take up to a minute the first time.").font(.subheadline).foregroundStyle(.secondary)
            case .idle, .failed:
                Image(systemName: "menucard").font(.system(size: 46)).foregroundStyle(Color.accentColor)
                Text("No menu yet").font(.title2.weight(.bold))
                if case .failed(let reason) = loader.phase {
                    Text(reason).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                VStack(spacing: 12) {
                    if VNDocumentCameraViewController.isSupported {
                        Button { showScanner = true } label: { Label("Scan the Printed Menu", systemImage: "camera.viewfinder").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                    }
                    Button { browse() } label: { Label("Find It Online", systemImage: "globe").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    Button { showPicker = true } label: { Label("Use Photos of the Menu", systemImage: "photo").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    if !restaurant.website.isEmpty {
                        Button("Try the Website Again") { Task { await loader.load(restaurant, context: context) } }
                            .padding(.top, 4)
                    }
                }
                .controlSize(.large)
                .frame(maxWidth: 340)
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if !restaurant.dishes.isEmpty {
                Button { grid.toggle() } label: { Image(systemName: grid ? "list.bullet" : "square.grid.2x2") }
                    .accessibilityLabel(grid ? "Show as list" : "Show as photo grid")
            }
            Menu {
                if !restaurant.website.isEmpty {
                    Button { Task { await loader.load(restaurant, context: context) } } label: { Label("Refresh Menu", systemImage: "arrow.clockwise") }
                        .disabled(loader.isWorking)
                }
                Button { browse() } label: { Label("Find Menu Online", systemImage: "globe") }
                if VNDocumentCameraViewController.isSupported {
                    Button { showScanner = true } label: { Label("Scan Printed Menu", systemImage: "camera.viewfinder") }
                }
                Button { showPicker = true } label: { Label("Use Photos of the Menu", systemImage: "photo") }
                Divider()
                if let call = URL(string: "tel:" + restaurant.phone.filter { $0.isNumber || $0 == "+" }), !restaurant.phone.isEmpty {
                    Link(destination: call) { Label("Call", systemImage: "phone") }
                }
                if restaurant.hasLocation, let maps = URL(string: "https://maps.apple.com/?daddr=\(restaurant.latitude),\(restaurant.longitude)") {
                    Link(destination: maps) { Label("Directions", systemImage: "car") }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
        }
    }

    private var orderBar: some View {
        Button { showOrder = true } label: {
            HStack {
                Text("My Order").fontWeight(.semibold)
                Spacer()
                Text("\(restaurant.orderCount) item\(restaurant.orderCount == 1 ? "" : "s")")
            }
            .padding(.horizontal, 4)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// Opens the restaurant's site, or a web search when that didn't work out.
    private func browse() {
        if restaurant.dishes.isEmpty, case .failed = loader.phase {
            browsing = searchLink
        } else {
            browsing = MenuLoader.webURL(restaurant.website).map { WebLink(url: $0) } ?? searchLink
        }
    }

    private var searchLink: WebLink? {
        var parts = URLComponents(string: "https://duckduckgo.com/")
        parts?.queryItems = [URLQueryItem(name: "q", value: "\(restaurant.name) \(restaurant.city) menu")]
        return parts?.url.map { WebLink(url: $0) }
    }
}

struct DishRow: View {
    let dish: Dish
    @ObservedObject private var examples = ExamplePhotos.shared
    private var hasPhoto: Bool { dish.imageData != nil || examples.image(for: dish.exampleTitle) != nil }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(dish.name).font(.headline)
                if !dish.details.isEmpty {
                    Text(dish.details).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                }
                DishFacts(dish: dish).padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // No photo, no empty box.
            if hasPhoto {
                DishImage(dish: dish)
                    .frame(width: 104, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

struct DishCard: View {
    let dish: Dish

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DishImage(dish: dish, iconSize: 34)
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(dish.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            DishFacts(dish: dish)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct DishFacts: View {
    let dish: Dish

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !dish.price.isEmpty {
                // Each size on its own line.
                Text(dish.price.replacingOccurrences(of: " / ", with: "\n")).font(.subheadline.weight(.medium))
            }
            if dish.isFavorite || dish.rating > 0 || dish.inOrder > 0 { marks }
        }
    }

    private var marks: some View {
        HStack(spacing: 10) {
            if dish.isFavorite { Image(systemName: "heart.fill").foregroundStyle(.red).accessibilityLabel("Favorite") }
            if dish.rating > 0 { Label("\(dish.rating)", systemImage: "star.fill").foregroundStyle(.secondary) }
            if dish.inOrder > 0 { Text("\(dish.inOrder) in order").foregroundStyle(Color.accentColor).fontWeight(.semibold) }
        }
        .font(.caption)
        .lineLimit(1)
    }
}
