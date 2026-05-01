import Foundation
import WidgetKit

// MARK: - WatchSharedStore
// Used by watchOS app and widget extension only. NOT included in iOS target.

final class WatchSharedStore {

    static let shared = WatchSharedStore()

    private let defaults: UserDefaults?

    private init() {
        defaults = UserDefaults(suiteName: watchAppGroup)
    }

    // MARK: - Summary

    func save(summary: WatchSummary) {
        if let data = try? JSONEncoder().encode(summary) {
            defaults?.set(data, forKey: "watch_summary")
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    func loadSummary() -> WatchSummary {
        guard
            let data = defaults?.data(forKey: "watch_summary"),
            let summary = try? JSONDecoder().decode(WatchSummary.self, from: data)
        else {
            return .empty
        }
        return summary
    }

    // MARK: - Meals

    func save(meals: [WatchMealItem]) {
        if let data = try? JSONEncoder().encode(meals) {
            defaults?.set(data, forKey: "watch_meals")
        }
    }

    func loadMeals() -> [WatchMealItem] {
        guard
            let data = defaults?.data(forKey: "watch_meals"),
            let meals = try? JSONDecoder().decode([WatchMealItem].self, from: data)
        else {
            return []
        }
        return meals
    }

    // MARK: - Recent Products

    func save(recentProducts: [WatchProductItem]) {
        if let data = try? JSONEncoder().encode(recentProducts) {
            defaults?.set(data, forKey: "watch_recent_products")
        }
    }

    func loadRecentProducts() -> [WatchProductItem] {
        guard
            let data = defaults?.data(forKey: "watch_recent_products"),
            let products = try? JSONDecoder().decode([WatchProductItem].self, from: data)
        else {
            return []
        }
        return products
    }
}
