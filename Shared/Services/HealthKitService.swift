#if os(iOS)
import HealthKit
import GRDB

@MainActor
final class HealthKitService {
    static let shared = HealthKitService()
    private init() {}

    private let store = HKHealthStore()

    private var nutritionTypes: Set<HKSampleType> {
        var types = Set<HKSampleType>()
        for id: HKQuantityTypeIdentifier in [
            .dietaryEnergyConsumed, .dietaryProtein, .dietaryFatTotal, .dietaryCarbohydrates
        ] {
            if let t = HKObjectType.quantityType(forIdentifier: id) { types.insert(t) }
        }
        return types
    }

    private var allWriteTypes: Set<HKSampleType> {
        var types = nutritionTypes
        if let t = HKObjectType.quantityType(forIdentifier: .bodyMass) { types.insert(t) }
        return types
    }

    private var activityReadTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        if let t = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .appleExerciseTime) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .bodyMass) { types.insert(t) }
        return types
    }

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await store.requestAuthorization(toShare: allWriteTypes, read: activityReadTypes)
    }

    // MARK: - Nutrition Sync

    // Удаляет наши записи за день и пишет актуальные суточные итоги КБЖУ.
    func syncNutrition(for date: Date, meals: [Meal]) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start)!

        let dayPred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let srcPred = HKQuery.predicateForObjects(from: .default())
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [dayPred, srcPred])

        for type in nutritionTypes {
            try? await store.deleteObjects(of: type, predicate: pred)
        }

        guard !meals.isEmpty else { return }

        let totalCal   = meals.reduce(0) { $0 + $1.calories }
        let totalProt  = meals.reduce(0) { $0 + $1.protein }
        let totalFat   = meals.reduce(0) { $0 + $1.fat }
        let totalCarbs = meals.reduce(0) { $0 + $1.carbs }

        let pairs: [(HKQuantityTypeIdentifier, HKUnit, Double)] = [
            (.dietaryEnergyConsumed, .kilocalorie(), totalCal),
            (.dietaryProtein,        .gram(),         totalProt),
            (.dietaryFatTotal,       .gram(),         totalFat),
            (.dietaryCarbohydrates,  .gram(),         totalCarbs)
        ]

        var samples: [HKSample] = []
        for (id, unit, value) in pairs {
            if let type = HKObjectType.quantityType(forIdentifier: id) {
                let q = HKQuantity(unit: unit, doubleValue: value)
                samples.append(HKQuantitySample(type: type, quantity: q, start: start, end: start))
            }
        }
        try? await store.save(samples)
    }

    // MARK: - Weight

    // Читает последнюю запись веса из HealthKit и сохраняет в WeightLog если она новее.
    func importLatestWeight() async {
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKObjectType.quantityType(forIdentifier: .bodyMass) else { return }

        let kg: Double = await withCheckedContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                let value = (samples?.first as? HKQuantitySample)?
                    .quantity.doubleValue(for: .gramUnit(with: .kilo)) ?? 0
                continuation.resume(returning: value)
            }
            store.execute(query)
        }

        guard kg > 0 else { return }

        let db = AppDatabase.shared
        try? await db.pool.write { db in
            let latest = try WeightLog.order(Column("loggedAt").desc).fetchOne(db)
            if let latest, abs(latest.weight - kg) < 0.05 { return }
            var log = WeightLog(weight: kg, loggedAt: Date())
            try log.insert(db)
            if var profile = try Profile.fetchOne(db) {
                profile.weight = kg
                try profile.update(db)
            }
        }
    }

    func saveWeight(_ kg: Double, date: Date) async {
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKObjectType.quantityType(forIdentifier: .bodyMass) else { return }
        let sample = HKQuantitySample(
            type: type,
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg),
            start: date,
            end: date
        )
        try? await store.save(sample)
    }

    // MARK: - Activity Import

    func importTodayActivity() async {
        await importActivity(for: Date())
    }

    // Читает активные калории и время упражнений из HealthKit за указанный день
    // и обновляет запись «Здоровье» в базе данных.
    func importActivity(for date: Date) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)

        async let energy = querySum(.activeEnergyBurned, unit: .kilocalorie(), predicate: pred)
        async let minutes = querySum(.appleExerciseTime, unit: .minute(), predicate: pred)
        let (kcal, mins) = await (energy, minutes)

        let db = AppDatabase.shared
        try? await db.pool.write { db in
            try Activity
                .filter(Column("activityType") == "Здоровье" &&
                        Column("performedAt") >= start &&
                        Column("performedAt") < end)
                .deleteAll(db)

            guard kcal > 0 else { return }
            var activity = Activity(
                activityType: "Здоровье",
                durationMinutes: Int(mins),
                caloriesBurned: kcal,
                performedAt: start
            )
            try activity.insert(db)
        }
        NotificationCenter.default.post(name: .ctActivityUpdated, object: nil)
    }

    // MARK: - Private

    private func querySum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, predicate: NSPredicate) async -> Double {
        guard let type = HKObjectType.quantityType(forIdentifier: id) else { return 0 }
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, stats, _ in
                continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit) ?? 0)
            }
            store.execute(query)
        }
    }
}
#endif
