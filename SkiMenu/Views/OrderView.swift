import SwiftUI

/// What you've picked, in one list to read to the server.
struct OrderView: View {
    @Bindable var restaurant: Restaurant
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private var picked: [Dish] { restaurant.sortedDishes.filter { $0.inOrder > 0 } }
    private var total: Double { picked.reduce(0) { $0 + $1.amount * Double($1.inOrder) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(picked) { dish in OrderRow(dish: dish) }
                } footer: {
                    if total > 0 { Text("About \(total.formatted(.currency(code: "USD"))) before tax and tip. Dishes with sizes count the first price.") }
                }
                Section {
                    Button("Mark as Ordered") { markOrdered() }.fontWeight(.semibold)
                    Button("Clear", role: .destructive) { clear() }
                } footer: {
                    Text("Marking it as ordered remembers these dishes, so you can see what you had last time.")
                }
            }
            .navigationTitle("My Order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: picked.isEmpty) { _, empty in if empty { dismiss() } }
        }
    }

    private func markOrdered() {
        for dish in picked {
            dish.timesOrdered += dish.inOrder
            dish.lastOrderedAt = Date()
            dish.inOrder = 0
        }
        restaurant.visits += 1
        restaurant.lastVisitAt = Date()
        restaurant.isSaved = true
        try? context.save()
    }

    private func clear() {
        for dish in picked { dish.inOrder = 0 }
        try? context.save()
    }
}

private struct OrderRow: View {
    @Bindable var dish: Dish

    var body: some View {
        Stepper(value: $dish.inOrder, in: 0...20) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(dish.inOrder) × \(dish.name)").font(.title3.weight(.semibold))
                if !dish.notes.isEmpty { Text(dish.notes).font(.subheadline) }
                if !dish.price.isEmpty { Text(dish.price).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }
}
