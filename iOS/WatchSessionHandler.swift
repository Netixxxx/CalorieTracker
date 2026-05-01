#if os(iOS)
import WatchConnectivity
import GRDB

@MainActor
final class WatchSessionHandler: NSObject, WCSessionDelegate {

    static let shared = WatchSessionHandler()

    private let db = AppDatabase.shared

    private override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: - WCSessionDelegate

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {}

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let action = message["action"] as? String ?? ""
        Task { @MainActor in
            switch action {
            case "getDiary":
                let reply = await self.buildDiaryReply(for: Date())
                replyHandler(reply)
            case "addMeal":
                await self.handleAddMeal(message)
                let reply = await self.buildDiaryReply(for: Date())
                replyHandler(reply)
            default:
                replyHandler([:])
            }
        }
    }

    // MARK: - Build Diary Reply

    private func buildDiaryReply(for date: Date) async -> [String: Any] {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!

        do {
            let result = try await db.pool.read { dbConn -> [String: Any] in
                // Profile
                let profile = try Profile.fetchOne(dbConn)

                // Meals for today
                let meals = try Meal
                    .filter(Column("eatenAt") >= startOfDay && Column("eatenAt") < endOfDay)
                    .fetchAll(dbConn)

                // Activities for today
                let activities = try Activity
                    .filter(Column("performedAt") >= startOfDay && Column("performedAt") < endOfDay)
                    .fetchAll(dbConn)

                // Compute calories consumed
                let caloriesConsumed = meals.reduce(0.0) { $0 + $1.calories }
                let protein = meals.reduce(0.0) { $0 + $1.protein }
                let fat = meals.reduce(0.0) { $0 + $1.fat }
                let carbs = meals.reduce(0.0) { $0 + $1.carbs }

                // Compute activity calories
                let actCal = activities.reduce(0.0) { $0 + $1.caloriesBurned }

                // Compute target
                let bmr = profile?.bmr ?? 1800.0
                let goalFactor: Double
                switch profile?.goal ?? "maintain" {
                case "cut": goalFactor = 0.85
                case "bulk": goalFactor = 1.15
                default: goalFactor = 1.0
                }
                let target = max(2000.0, (bmr + actCal) * goalFactor)

                // Build WatchSummary
                let summary = WatchSummary(
                    calories: caloriesConsumed,
                    target: target,
                    protein: protein,
                    fat: fat,
                    carbs: carbs,
                    updatedAt: Date()
                )

                // Build WatchMealItems
                let mealItems = meals.map { meal in
                    WatchMealItem(
                        id: meal.id ?? 0,
                        name: meal.productName,
                        calories: meal.calories,
                        mealType: meal.mealType
                    )
                }

                // Recent products: last 8 distinct normalized names
                let allMealsSorted = try Meal
                    .order(Column("eatenAt").desc)
                    .fetchAll(dbConn)

                var seenNames = Set<String>()
                var recentProductItems: [WatchProductItem] = []
                for meal in allMealsSorted {
                    guard !seenNames.contains(meal.productNormalizedName) else { continue }
                    seenNames.insert(meal.productNormalizedName)

                    // Try to find matching product for full macro data
                    let product = try Product
                        .filter(Column("normalizedName") == meal.productNormalizedName)
                        .fetchOne(dbConn)

                    if let p = product, let pid = p.id {
                        recentProductItems.append(WatchProductItem(
                            id: pid,
                            name: p.name,
                            calories: p.calories,
                            protein: p.protein,
                            fat: p.fat,
                            carbs: p.carbs
                        ))
                    }

                    if recentProductItems.count >= 8 { break }
                }

                // Encode to Data
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .secondsSince1970

                var reply: [String: Any] = [:]
                if let summaryData = try? encoder.encode(summary) {
                    reply["summary"] = summaryData
                }
                if let mealsData = try? encoder.encode(mealItems) {
                    reply["meals"] = mealsData
                }
                if let productsData = try? encoder.encode(recentProductItems) {
                    reply["recentProducts"] = productsData
                }
                return reply
            }
            return result
        } catch {
            return [:]
        }
    }

    // MARK: - Handle Add Meal

    private func handleAddMeal(_ message: [String: Any]) async {
        guard
            let productIdAny = message["productId"],
            let grams = message["grams"] as? Double,
            let mealType = message["mealType"] as? String
        else { return }

        // productId may come as Int, Int64, or NSNumber
        let productId: Int64
        if let pid = productIdAny as? Int64 {
            productId = pid
        } else if let pid = productIdAny as? Int {
            productId = Int64(pid)
        } else if let pid = productIdAny as? NSNumber {
            productId = pid.int64Value
        } else {
            return
        }

        do {
            try await db.pool.write { dbConn in
                guard let product = try Product.fetchOne(dbConn, key: productId) else { return }

                let k = grams / 100.0
                var meal = Meal(
                    productName: product.name,
                    productNormalizedName: product.normalizedName,
                    weightGrams: grams,
                    mealType: mealType,
                    calories: product.calories * k,
                    protein: product.protein * k,
                    fat: product.fat * k,
                    carbs: product.carbs * k,
                    eatenAt: Date()
                )
                try meal.insert(dbConn)
            }
        } catch {
            // Silently ignore DB errors on watch side
        }
    }
}
#endif
