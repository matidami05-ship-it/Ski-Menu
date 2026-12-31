import Foundation
import SwiftData
import CoreLocation

@Model
final class Restaurant {
    var id: UUID = UUID()
    var name: String = ""
    var address: String = ""
    var city: String = ""
    var phone: String = ""
    var website: String = ""
    var latitude: Double = 0
    var longitude: Double = 0
    var notes: String = ""
    /// Saved by the user. Restaurants that were only looked at stay under Recent for two weeks.
    var isSaved: Bool = false
    var openedAt: Date = Date()
    var lastVisitAt: Date?
    var visits: Int = 0
    var menuUpdatedAt: Date?
    var menuSource: String = ""
    @Relationship(deleteRule: .cascade, inverse: \Dish.restaurant) var dishes: [Dish] = []

    init() {}

    convenience init(place: Place) {
        self.init()
        name = place.name
        address = place.address
        city = place.city
        phone = place.phone
        website = place.website
        latitude = place.latitude
        longitude = place.longitude
    }

    var sortedDishes: [Dish] { dishes.sorted { $0.order < $1.order } }

    var orderCount: Int { dishes.reduce(0) { $0 + $1.inOrder } }

    var hasLocation: Bool { latitude != 0 || longitude != 0 }

    /// The dish whose photo stands for the restaurant in lists.
    var coverDish: Dish? {
        let list = sortedDishes
        return list.first { $0.isFavorite && $0.imageData != nil }
            ?? list.first { $0.imageData != nil }
            ?? list.first { !$0.exampleTitle.isEmpty }
    }

    func isSame(as place: Place) -> Bool {
        guard TextKey.make(name) == TextKey.make(place.name) else { return false }
        guard hasLocation else { return true }
        let here = CLLocation(latitude: latitude, longitude: longitude)
        return here.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude)) < 200
    }
}

@Model
final class Dish {
    var id: UUID = UUID()
    var name: String = ""
    var details: String = ""
    var price: String = ""
    var section: String = ""
    var order: Int = 0
    /// A photo from the restaurant's own menu, or one the user added.
    @Attribute(.externalStorage) var imageData: Data?
    var photoIsMine: Bool = false
    var imageURL: String = ""
    /// Wikipedia article whose photo shows this kind of dish, used when there's no real photo.
    /// Or "File:…" for a photo of this dish found on Wikimedia Commons.
    var exampleTitle: String = ""
    var exampleCredit: String = ""
    var exampleSearched: Bool = false
    var isFavorite: Bool = false
    var rating: Int = 0
    var notes: String = ""
    var inOrder: Int = 0
    var timesOrdered: Int = 0
    var lastOrderedAt: Date?
    var restaurant: Restaurant?

    init() {}

    /// True when the user has added something of their own that a menu refresh mustn't lose.
    var hasHistory: Bool {
        isFavorite || rating > 0 || !notes.isEmpty || timesOrdered > 0 || photoIsMine || inOrder > 0
    }

    var amount: Double {
        // "6-Piece $12.99 / 12-Piece $20.95" counts as 12.99.
        guard let sign = price.firstIndex(where: { "$€£".contains($0) }) else { return 0 }
        let digits = price[price.index(after: sign)...].drop { $0 == " " }.prefix { $0.isNumber || $0 == "." }
        return Double(String(digits)) ?? 0
    }

    func matches(_ query: String) -> Bool {
        name.lowercased().contains(query) || details.lowercased().contains(query) || section.lowercased().contains(query)
    }
}

enum TextKey {
    static func make(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct ParsedDish: Codable, Hashable {
    var name: String
    var desc: String
    var price: String
    var image: String
}

struct ParsedSection: Codable, Hashable {
    var name: String
    var items: [ParsedDish]
}

struct PageLink: Codable, Hashable {
    var url: String
    var text: String
    var score: Int
    var kind: String
}

/// A picture on the page whose caption names the dish.
struct PagePhoto: Codable, Hashable {
    var name: String
    var url: String
}

struct PageResult: Codable {
    var url: String
    var title: String
    var sections: [ParsedSection]
    var count: Int
    var links: [PageLink]
    var photos: [PagePhoto]
    var pictures: [String]
}

@MainActor
enum MenuStore {
    static let retiredSection = "Not on the current menu"

    /// Puts a freshly read menu into a restaurant. Ratings, notes and favorites stay with their dishes.
    static func apply(_ sections: [ParsedSection], to restaurant: Restaurant, replacing: Bool, source: String, context: ModelContext) {
        var existing: [String: Dish] = [:]
        // Two sections can list the same name (thin crust and Sicilian "Hawaiian"), so match on the section first.
        for dish in restaurant.sortedDishes {
            for key in [dish.section + "|" + TextKey.make(dish.name), TextKey.make(dish.name)] where existing[key] == nil { existing[key] = dish }
        }
        var used = Set<UUID>()
        var order = replacing ? 0 : (restaurant.dishes.map(\.order).max() ?? -1) + 1

        for section in sections {
            for item in section.items {
                let dish: Dish
                let name = TextKey.make(item.name)
                if let old = [existing[section.name + "|" + name], existing[name]].compactMap({ $0 }).first(where: { !used.contains($0.id) }) {
                    dish = old
                    if replacing { dish.order = order }
                } else {
                    dish = Dish()
                    dish.name = item.name
                    dish.order = order
                    context.insert(dish)
                    dish.restaurant = restaurant
                }
                order += 1
                used.insert(dish.id)
                dish.section = section.name
                if !item.desc.isEmpty { dish.details = item.desc }
                if !item.price.isEmpty { dish.price = item.price }
                if !item.image.isEmpty, item.image != dish.imageURL, !dish.photoIsMine {
                    dish.imageURL = item.image
                    dish.imageData = nil
                }
                if !dish.exampleSearched { dish.exampleTitle = MenuEngine.generic(name: dish.name, details: dish.details, section: dish.section) }
            }
        }

        if replacing {
            for dish in restaurant.dishes where !used.contains(dish.id) {
                if dish.hasHistory {
                    dish.section = retiredSection
                    dish.order = order
                    order += 1
                } else {
                    context.delete(dish)
                }
            }
        }
        restaurant.menuUpdatedAt = Date()
        if !source.isEmpty { restaurant.menuSource = source }
        try? context.save()
    }

    /// Forgets restaurants that were opened but never saved.
    static func pruneRecents(_ restaurants: [Restaurant], context: ModelContext) {
        let cutoff = Date().addingTimeInterval(-14 * 86_400)
        for restaurant in restaurants where !restaurant.isSaved && restaurant.openedAt < cutoff {
            context.delete(restaurant)
        }
        try? context.save()
    }
}
