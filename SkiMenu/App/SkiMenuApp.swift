import SwiftUI
import SwiftData

@main
struct SkiMenuApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
        }
        .modelContainer(for: [Restaurant.self, Dish.self])
    }
}
