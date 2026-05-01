import Foundation

// MARK: - App Group

let watchAppGroup = "group.com.grunskiy.calorietracker.watch"

// MARK: - WatchSummary

struct WatchSummary: Codable {
    var calories: Double
    var target: Double
    var protein: Double
    var fat: Double
    var carbs: Double
    var updatedAt: Date

    var remaining: Double {
        max(0, target - calories)
    }

    var progress: Double {
        guard target > 0 else { return 0 }
        return min(calories / target, 1.0)
    }

    static var empty: WatchSummary {
        WatchSummary(
            calories: 0,
            target: 2000,
            protein: 0,
            fat: 0,
            carbs: 0,
            updatedAt: Date()
        )
    }
}

// MARK: - WatchMealItem

struct WatchMealItem: Codable, Identifiable {
    var id: Int64
    var name: String
    var calories: Double
    var mealType: String
}

// MARK: - WatchProductItem

struct WatchProductItem: Codable, Identifiable {
    var id: Int64
    var name: String
    var calories: Double
    var protein: Double
    var fat: Double
    var carbs: Double
}
