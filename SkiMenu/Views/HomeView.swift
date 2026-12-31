import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Restaurant.openedAt, order: .reverse) private var restaurants: [Restaurant]

    @StateObject private var finder = PlaceFinder()
    @State private var path: [Restaurant] = []
    @State private var selected: Restaurant?
    @State private var search = ""
    @State private var toDelete: Restaurant?
    @State private var addingByName = false
    @State private var newName = ""
    @State private var newWebsite = ""

    private var isWide: Bool { widthClass == .regular }
    private var saved: [Restaurant] { restaurants.filter(\.isSaved) }
    private var recent: [Restaurant] { Array(restaurants.filter { !$0.isSaved }.prefix(5)) }
    private var query: String { search.trimmingCharacters(in: .whitespaces).lowercased() }

    var body: some View {
        Group {
            if isWide {
                // iPhone Duo inner display: restaurants on one side of the fold, the open menu on the other.
                GeometryReader { geo in
                    NavigationSplitView(columnVisibility: .constant(.all)) {
                        browser.navigationSplitViewColumnWidth(geo.size.width / 2)
                    } detail: {
                        NavigationStack {
                            if let selected {
                                RestaurantView(restaurant: selected).id(selected.id)
                            } else {
                                ContentUnavailableView("Pick a restaurant", systemImage: "fork.knife",
                                                       description: Text("Its menu opens here."))
                            }
                        }
                    }
                    .navigationSplitViewStyle(.balanced)
                }
            } else {
                NavigationStack(path: $path) {
                    browser.navigationDestination(for: Restaurant.self) { RestaurantView(restaurant: $0) }
                }
            }
        }
        // Keep the open menu when the phone is folded or unfolded.
        .onChange(of: isWide) { _, wide in
            if wide {
                if let last = path.last { selected = last }
                path = []
            } else if let selected {
                path = [selected]
            }
        }
        .onAppear { MenuStore.pruneRecents(restaurants, context: context) }
        .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { finder.locate() } }
        .onChange(of: search) { _, text in finder.search(text) }
        .confirmationDialog("Delete this menu?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deletePending() }
        } message: {
            Text("\(toDelete?.name ?? "This restaurant")'s menu, photos and your ratings will be removed from this iPhone.")
        }
        .alert("Add a restaurant", isPresented: $addingByName) {
            TextField("Name", text: $newName)
            TextField("Website (optional)", text: $newWebsite)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
            Button("Cancel", role: .cancel) {}
            Button("Add") { addByName() }
        } message: {
            Text("Leave the website empty if you'll scan the printed menu.")
        }
    }

    // MARK: - List

    private var browser: some View {
        List {
            if query.isEmpty { home } else { searchResults }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Ski Menu")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Restaurant or saved dish")
        .autocorrectionDisabled()
        .refreshable { finder.locate() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { startAdding("") } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a restaurant by name")
            }
        }
    }

    @ViewBuilder
    private var home: some View {
        if let current = finder.current {
            Section("You're probably at") {
                Button { open(current) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(current.name).font(.title3.weight(.bold)).foregroundStyle(Color.primary)
                            Text(current.address).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("See Menu")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.accentColor, in: Capsule())
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        if !saved.isEmpty {
            Section("Saved menus") { ForEach(saved) { row($0) } }
        }
        Section("Nearby") {
            if finder.denied {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Location is off, so nearby restaurants can't show here. You can still search by name.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let settings = URL(string: UIApplication.openSettingsURLString) {
                        Link("Turn On in Settings", destination: settings).font(.subheadline.weight(.semibold))
                    }
                }
            } else if finder.nearby.isEmpty {
                if finder.lookingNearby {
                    HStack(spacing: 10) { ProgressView(); Text("Looking around you…").foregroundStyle(.secondary) }
                } else {
                    Text("No restaurants found close by. Search by name above.").foregroundStyle(.secondary)
                }
            } else {
                ForEach(finder.nearby.filter { $0 != finder.current }) { place in placeRow(place) }
            }
        }
        if !recent.isEmpty {
            Section("Recently viewed") { ForEach(recent) { row($0) } }
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        let mine = saved.filter { $0.name.lowercased().contains(query) }
        let dishes = saved.flatMap(\.sortedDishes).filter { $0.name.lowercased().contains(query) }.prefix(12)
        if !mine.isEmpty { Section("Saved menus") { ForEach(mine) { row($0) } } }
        if !dishes.isEmpty {
            Section("Saved dishes") {
                ForEach(Array(dishes)) { dish in
                    Button { if let place = dish.restaurant { show(place) } } label: {
                        HStack(spacing: 12) {
                            DishImage(dish: dish, iconSize: 16, showsLabel: false)
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dish.name).foregroundStyle(Color.primary)
                                Text(dish.restaurant?.name ?? "").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        Section("Restaurants") {
            if finder.results.isEmpty {
                if finder.searching {
                    HStack(spacing: 10) { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }
                } else {
                    Text(finder.searchFailed ? "Search didn't work. Check your connection." : "No match. Try adding the city.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(finder.results) { place in placeRow(place) }
            Button { startAdding(search) } label: { Label("Add “\(search)” myself", systemImage: "plus") }
        }
    }

    private func row(_ restaurant: Restaurant) -> some View {
        Button { show(restaurant) } label: {
            HStack(spacing: 12) {
                DishImage(dish: restaurant.coverDish, iconSize: 20, showsLabel: false)
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(restaurant.name).font(.headline).foregroundStyle(Color.primary)
                    Text(detail(restaurant)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .listRowBackground(isWide && selected?.id == restaurant.id ? Color.accentColor.opacity(0.15) : nil)
        .swipeActions { Button("Delete", role: .destructive) { toDelete = restaurant }.tint(.red) }
    }

    private func detail(_ restaurant: Restaurant) -> String {
        var parts: [String] = []
        if !restaurant.city.isEmpty { parts.append(restaurant.city) }
        parts.append(restaurant.dishes.isEmpty ? "No menu yet" : "\(restaurant.dishes.count) dishes")
        return parts.joined(separator: " · ")
    }

    private func placeRow(_ place: Place) -> some View {
        Button { open(place) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name).font(.body.weight(.medium)).foregroundStyle(Color.primary)
                    Text([place.address, place.city].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(place.distanceText).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private func open(_ place: Place) {
        if let known = restaurants.first(where: { $0.isSame(as: place) }) {
            if known.website.isEmpty { known.website = place.website }
            show(known)
            return
        }
        let restaurant = Restaurant(place: place)
        context.insert(restaurant)
        try? context.save()
        show(restaurant)
    }

    private func show(_ restaurant: Restaurant) {
        restaurant.openedAt = Date()
        if isWide { selected = restaurant } else { path = [restaurant] }
    }

    private func startAdding(_ name: String) {
        newName = name.trimmingCharacters(in: .whitespaces)
        newWebsite = ""
        addingByName = true
    }

    private func addByName() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var place = Place(name: name)
        place.website = newWebsite.trimmingCharacters(in: .whitespaces)
        let restaurant = Restaurant(place: place)
        restaurant.isSaved = true
        context.insert(restaurant)
        try? context.save()
        show(restaurant)
    }

    private func deletePending() {
        guard let restaurant = toDelete else { return }
        if selected?.id == restaurant.id { selected = nil }
        path.removeAll { $0.id == restaurant.id }
        context.delete(restaurant)
        try? context.save()
        toDelete = nil
    }
}
