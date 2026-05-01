import Foundation
import GRDB

// MARK: - Profile

struct Profile: Codable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "profile"
    var id: Int64?
    var gender: String?
    var age: Int?
    var weight: Double?
    var height: Double?
    var activityLevel: Double?
    var targetWeight: Double?
    var bmr: Double?
    var tdee: Double?
    var goal: String = "maintain"
    var timezone: String = "Europe/Moscow"
    var reminderMorning: String?
    var reminderBreakfast: String?
    var reminderLunch: String?
    var reminderDinner: String?
    var reminderEvening: String?
    var createdAt: Date?

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    var genderLabel: String { gender == "m" ? "Мужской" : "Женский" }
    var goalLabel: String {
        switch goal {
        case "cut": return "Похудение"
        case "bulk": return "Набор массы"
        default: return "Поддержание"
        }
    }
}

// MARK: - Meal

struct Meal: Codable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "meal"
    var id: Int64?
    var productName: String
    var productNormalizedName: String
    var weightGrams: Double
    var mealType: String
    var calories: Double
    var protein: Double
    var fat: Double
    var carbs: Double
    var eatenAt: Date

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    var mealTypeLabel: String {
        switch mealType {
        case "breakfast": return "Завтрак"
        case "lunch": return "Обед"
        case "dinner": return "Ужин"
        case "snack": return "Перекус"
        default: return mealType
        }
    }
}

// MARK: - Product

struct Product: Codable, FetchableRecord, MutablePersistableRecord, Identifiable {
    static let databaseTableName = "product"
    var id: Int64?
    var name: String
    var normalizedName: String
    var calories: Double
    var protein: Double
    var fat: Double
    var carbs: Double
    var source: String = "manual"

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    func kbzhu(for grams: Double) -> (cal: Double, p: Double, f: Double, c: Double) {
        let k = grams / 100
        return (calories * k, protein * k, fat * k, carbs * k)
    }
}

// MARK: - Activity

struct Activity: Codable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "activity"
    var id: Int64?
    var activityType: String
    var durationMinutes: Int
    var caloriesBurned: Double
    var performedAt: Date

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

// MARK: - WeightLog

struct WeightLog: Codable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "weightLog"
    var id: Int64?
    var weight: Double
    var loggedAt: Date

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

// MARK: - ProductPortion

struct ProductPortion: Codable, FetchableRecord, MutablePersistableRecord, Identifiable {
    static let databaseTableName = "productPortion"
    var id: Int64?
    var productId: Int64
    var name: String    // например "300 мл", "1 стакан"
    var grams: Double   // эквивалентный вес в граммах

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

// MARK: - Reminder

struct Reminder: Codable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "reminder"
    var id: Int64?
    var title: String
    var time: String
    var active: Bool = true

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}
