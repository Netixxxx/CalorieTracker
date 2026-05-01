import SwiftUI
import GRDB

struct DiaryView: View {
    @EnvironmentObject private var ydSync: YandexDiskSync
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedDate = Date()
    @State private var meals: [Meal] = []
    @State private var profile: Profile?
    @State private var activities: [Activity] = []
    @State private var showAddMeal = false
    @State private var deleteError: String?
    @State private var monthRefreshToken = UUID()
    @State private var weightLog: WeightLog?

    private let db = AppDatabase.shared

    // MARK: - Computed

    var totalCalories: Double { meals.reduce(0) { $0 + $1.calories } }
    var totalProtein: Double  { meals.reduce(0) { $0 + $1.protein } }
    var totalFat: Double      { meals.reduce(0) { $0 + $1.fat } }
    var totalCarbs: Double    { meals.reduce(0) { $0 + $1.carbs } }
    var activityCalories: Double { activities.reduce(0) { $0 + $1.caloriesBurned } }
    private var bmr: Double { profile?.bmr ?? 0 }
    var targetCalories: Double {
        guard let p = profile, bmr > 0 else { return activityCalories }
        // Base = BMR + explicit activity (app tracks all workouts)
        // Goal factor: cut −15%, maintain 0%, bulk +15%
        let base = bmr + activityCalories
        switch p.goal {
        case "cut":  return base * 0.85
        case "bulk": return base * 1.15
        default:     return base
        }
    }
    private var effectiveTarget: Double { targetCalories > 0 ? targetCalories : 2000 }
    var isToday: Bool { Calendar.current.isDateInToday(selectedDate) }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: CT.Spacing.md) {
                    #if os(iOS)
                    MonthRingsView(
                        selectedDate: $selectedDate,
                        targetCalories: effectiveTarget,
                        targetProtein: effectiveTarget * 0.25 / 4,
                        targetFat: effectiveTarget * 0.30 / 9,
                        refreshToken: monthRefreshToken
                    )
                    .padding(.horizontal, CT.Spacing.md)
                    .padding(.top, CT.Spacing.sm)
                    #endif

                    HeroDayCard(
                        selectedDate: $selectedDate,
                        isToday: isToday,
                        calories: totalCalories,
                        targetCalories: effectiveTarget,
                        protein: totalProtein,
                        targetProtein: effectiveTarget * 0.25 / 4,
                        fat: totalFat,
                        targetFat: effectiveTarget * 0.30 / 9,
                        carbs: totalCarbs,
                        targetCarbs: effectiveTarget * 0.45 / 4,
                        activityCalories: activityCalories
                    )
                    .padding(.horizontal, CT.Spacing.md)
                    #if os(iOS)
                    .padding(.top, 0)
                    #else
                    .padding(.top, CT.Spacing.sm)
                    #endif

                    let grouped = Dictionary(grouping: meals, by: \.mealType)
                    ForEach(["breakfast", "lunch", "dinner", "snack"], id: \.self) { type in
                        if let typeMeals = grouped[type], !typeMeals.isEmpty {
                            MealGroupSection(type: type, meals: typeMeals, onDelete: deleteMeal)
                                .padding(.horizontal, CT.Spacing.md)
                        }
                    }

                    if !activities.isEmpty {
                        ActivityListSection(activities: activities)
                            .padding(.horizontal, CT.Spacing.md)
                    }

                    if let wl = weightLog {
                        WeightSection(log: wl)
                            .padding(.horizontal, CT.Spacing.md)
                    }

                    #if os(iOS)
                    Color.clear.frame(height: 100)
                    #endif
                }
                .padding(.bottom, CT.Spacing.md)
            }
            #if os(iOS)
            .refreshable { await fullRefresh() }
            #endif

            #if os(iOS)
            Button {
                showAddMeal = true
            } label: {
                Label("Добавить еду", systemImage: "fork.knife")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 14)
                    .background(Color.ctAccent, in: Capsule())
                    .shadow(color: Color.ctAccent.opacity(0.4), radius: 12, x: 0, y: 6)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 28)
            #endif
        }
        #if os(iOS)
        .navigationTitle("Дневник")
        #endif
        .toolbar {
            #if os(macOS)
            ToolbarItem(placement: .primaryAction) {
                Button { showAddMeal = true } label: { Label("Добавить еду", systemImage: "plus") }
            }
            #endif
        }
        .sheet(isPresented: $showAddMeal) { AddMealView(date: selectedDate) { loadData() } }
        .onChange(of: selectedDate) { loadData() }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                #if os(iOS)
                async let activity: () = HealthKitService.shared.importTodayActivity()
                async let weight: () = HealthKitService.shared.importLatestWeight()
                _ = await (activity, weight)
                #endif
                loadData()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ctActivityUpdated)) { _ in
            loadData()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ctOpenAddMeal)) { _ in
            showAddMeal = true
        }
        .onChange(of: ydSync.lastDownload) { loadData() }
        .task { loadData() }
        .alert("Ошибка удаления", isPresented: Binding(
            get: { deleteError != nil },
            set: { if !$0 { deleteError = nil } }
        )) {
            Button("OK") { deleteError = nil }
        } message: { Text(deleteError ?? "") }
    }

    // MARK: - Data

    #if os(iOS)
    private func fullRefresh() async {
        let token = UserDefaults.standard.string(forKey: "yd_token") ?? ""
        if !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            await ydSync.download()
        }
        async let activity: () = HealthKitService.shared.importActivity(for: selectedDate)
        async let weight: () = HealthKitService.shared.importLatestWeight()
        _ = await (activity, weight)
        loadData()
    }
    #endif

    private func loadData() {
        let date = selectedDate
        Task {
            do {
                let (m, p, a, wl) = try await db.pool.read { db -> ([Meal], Profile?, [Activity], WeightLog?) in
                    let cal = Calendar.current
                    let start = cal.startOfDay(for: date)
                    let end = cal.date(byAdding: .day, value: 1, to: start)!
                    let meals = try Meal
                        .filter(Column("eatenAt") >= start && Column("eatenAt") < end)
                        .order(Column("eatenAt"))
                        .fetchAll(db)
                    let profile = try Profile.fetchOne(db)
                    let activities = try Activity
                        .filter(Column("performedAt") >= start && Column("performedAt") < end)
                        .fetchAll(db)
                    let weightLog = try WeightLog
                        .filter(Column("loggedAt") >= start && Column("loggedAt") < end)
                        .order(Column("loggedAt").desc)
                        .fetchOne(db)
                    return (meals, profile, activities, weightLog)
                }
                await MainActor.run {
                    self.meals = m
                    self.profile = p
                    self.activities = a
                    self.weightLog = wl
                    self.monthRefreshToken = UUID()
                }
            } catch {
                print("DiaryView loadData: \(error)")
            }
        }
    }

    private func deleteMeal(_ meal: Meal) {
        Task {
            do {
                let mealDate = meal.eatenAt
                try await db.pool.write { db in try meal.delete(db) }
                #if os(iOS)
                let cal = Calendar.current
                let dayStart = cal.startOfDay(for: mealDate)
                let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
                let remaining = (try? await db.pool.read { db in
                    try Meal
                        .filter(Column("eatenAt") >= dayStart && Column("eatenAt") < dayEnd)
                        .fetchAll(db)
                }) ?? []
                await HealthKitService.shared.syncNutrition(for: mealDate, meals: remaining)
                #endif
                loadData()
            } catch {
                await MainActor.run { deleteError = error.localizedDescription }
            }
        }
    }
}

// MARK: - HeroDayCard

private struct HeroDayCard: View {
    @Binding var selectedDate: Date
    let isToday: Bool
    let calories: Double
    let targetCalories: Double
    let protein: Double
    let targetProtein: Double
    let fat: Double
    let targetFat: Double
    let carbs: Double
    let targetCarbs: Double
    let activityCalories: Double

    @State private var animProgress: Double = 0

    private var remaining: Double { targetCalories - calories }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMMM, EEEE"
        return f
    }()

    var body: some View {
        VStack(spacing: CT.Spacing.md) {
            // Date navigation
            HStack(spacing: CT.Spacing.sm) {
                Button {
                    selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate) ?? selectedDate
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .buttonStyle(.plain)

                Spacer()

                Text(Self.formatter.string(from: selectedDate))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer()

                Button {
                    selectedDate = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate) ?? selectedDate
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isToday ? .white.opacity(0.3) : .white.opacity(0.8))
                }
                .disabled(isToday)
                .buttonStyle(.plain)
            }

            // Main content: left column + rings
            HStack(alignment: .center, spacing: CT.Spacing.md) {
                // Left column ~60%
                VStack(alignment: .leading, spacing: CT.Spacing.sm) {
                    // Balance label
                    Text(remaining >= 0 ? "Осталось" : "Превышение")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))

                    // Big calorie number
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text("\(Int(abs(remaining)))")
                            .font(.system(size: 48, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                            .animation(.spring(duration: 0.4), value: remaining)
                        Text("ккал")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                    }

                    // Progress bar
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(.white.opacity(0.15))
                                .frame(height: 4)
                            Capsule()
                                .fill(remaining >= 0 ? Color.ctDeficit : Color.ctSurplus)
                                .frame(
                                    width: geo.size.width * CGFloat(min(calories / max(targetCalories, 1), 1.0)) * animProgress,
                                    height: 4
                                )
                                .animation(.easeOut(duration: 1.0), value: animProgress)
                        }
                    }
                    .frame(height: 4)

                    // Metrics row
                    HStack(spacing: CT.Spacing.md) {
                        HeroMetric(label: "Съедено", value: "\(Int(calories))")
                        HeroMetric(label: "Цель", value: "\(Int(targetCalories))")
                        if activityCalories > 0 {
                            HeroMetric(label: "Активность", value: "+\(Int(activityCalories))", color: Color.ctActivity)
                        }
                    }

                    // Macro pills
                    HStack(spacing: CT.Spacing.xs) {
                        MacroPill(label: "Б", value: "\(Int(protein))г", color: Color.ctProtein)
                        MacroPill(label: "Ж", value: "\(Int(fat))г", color: Color.ctFat)
                        MacroPill(label: "У", value: "\(Int(carbs))г", color: Color.ctCarbs)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Right column: compact rings
                ActivityRingsView(
                    calories: calories,
                    targetCalories: targetCalories,
                    protein: protein,
                    targetProtein: targetProtein,
                    fat: fat,
                    targetFat: targetFat,
                    carbs: carbs,
                    targetCarbs: targetCarbs,
                    compact: true
                )
                .frame(width: 110)
            }
        }
        .padding(CT.Spacing.lg)
        .ctHeroCard()
        .onAppear {
            withAnimation(.easeOut(duration: 1.0)) { animProgress = 1.0 }
        }
        .onChange(of: calories) {
            animProgress = 0
            withAnimation(.easeOut(duration: 1.0)) { animProgress = 1.0 }
        }
    }
}

// MARK: - HeroMetric

private struct HeroMetric: View {
    let label: String
    let value: String
    var color: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}

// MARK: - MacroPill

private struct MacroPill: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
            Text(value)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(color.opacity(0.2))
        .clipShape(Capsule())
    }
}

// MARK: - MealGroupSection

public struct MealGroupSection: View {
    let type: String
    let meals: [Meal]
    let onDelete: (Meal) -> Void

    @State private var isExpanded = true

    var totalCal: Double { meals.reduce(0) { $0 + $1.calories } }

    var color: Color {
        switch type {
        case "breakfast": return Color.ctFat
        case "lunch":     return Color.ctCarbs
        case "dinner":    return Color.ctAccent
        case "snack":     return Color.ctActivity
        default:          return .secondary
        }
    }

    var icon: String {
        switch type {
        case "breakfast": return "sun.horizon.fill"
        case "lunch":     return "sun.max.fill"
        case "dinner":    return "moon.stars.fill"
        case "snack":     return "sparkles"
        default:          return "fork.knife"
        }
    }

    var title: String {
        switch type {
        case "breakfast": return "Завтрак"
        case "lunch":     return "Обед"
        case "dinner":    return "Ужин"
        case "snack":     return "Перекус"
        default:          return type
        }
    }

    var timeLabel: String {
        switch type {
        case "breakfast": return "06–11"
        case "lunch":     return "11–16"
        case "dinner":    return "16–21"
        case "snack":     return "в любое время"
        default:          return ""
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: CT.Spacing.sm) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(width: 4, height: 40)

                    Image(systemName: icon)
                        .font(.headline)
                        .foregroundStyle(color)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(timeLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(Int(totalCal))")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(color)
                        Text("ккал")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, CT.Spacing.md)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .padding(.horizontal, CT.Spacing.md)

                VStack(spacing: 0) {
                    ForEach(meals, id: \.id) { meal in
                        CompactMealRow(meal: meal)
                            .padding(.horizontal, CT.Spacing.md)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    onDelete(meal)
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                            .contextMenu {
                                Button(role: .destructive) {
                                    onDelete(meal)
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }

                        if meal.id != meals.last?.id {
                            Divider()
                                .padding(.horizontal, CT.Spacing.md)
                        }
                    }
                }
                .padding(.bottom, CT.Spacing.sm)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .ctSectionCard()
    }
}

// MARK: - CompactMealRow

private struct CompactMealRow: View {
    let meal: Meal

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.productName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(Int(meal.weightGrams)) г")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Б\(Int(meal.protein))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.ctProtein)
                    Text("Ж\(Int(meal.fat))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.ctFat)
                    Text("У\(Int(meal.carbs))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.ctCarbs)
                }
            }
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(Int(meal.calories))")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.ctCalories)
                Text("к")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
    }
}

// MARK: - MealRowView (kept for compatibility)

struct MealRowView: View {
    let meal: Meal

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.productName)
                    .font(.subheadline)
                    .fontWeight(.medium)
                HStack(spacing: 8) {
                    Text("\(Int(meal.weightGrams)) г")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Б \(Int(meal.protein))г")
                        .font(.caption2)
                        .foregroundStyle(Color.ctProtein)
                    Text("Ж \(Int(meal.fat))г")
                        .font(.caption2)
                        .foregroundStyle(Color.ctFat)
                    Text("У \(Int(meal.carbs))г")
                        .font(.caption2)
                        .foregroundStyle(Color.ctCarbs)
                }
            }
            Spacer()
            Text("\(Int(meal.calories)) ккал")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.ctCalories)
        }
        .padding(.vertical, 6)
    }
}

// MARK: - ActivityListSection

private struct ActivityListSection: View {
    let activities: [Activity]
    var total: Double { activities.reduce(0) { $0 + $1.caloriesBurned } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "flame.fill")
                    .font(.headline)
                    .foregroundStyle(Color.ctActivity)
                Text("Активность")
                    .font(.headline)
                Spacer()
                Text("+\(Int(total)) ккал")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.ctActivity)
            }
            .padding(.horizontal, CT.Spacing.md)
            .padding(.top, CT.Spacing.md)

            Divider()
                .padding(.horizontal, CT.Spacing.md)
                .padding(.top, CT.Spacing.sm)

            ForEach(activities, id: \.id) { a in
                HStack {
                    Text(a.activityType)
                        .font(.subheadline)
                    Spacer()
                    Text("\(a.durationMinutes) мин · +\(Int(a.caloriesBurned)) ккал")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, CT.Spacing.md)
                .padding(.vertical, CT.Spacing.xs)
            }
            .padding(.bottom, CT.Spacing.sm)
        }
        .ctSectionCard()
    }
}

// MARK: - WeightSection

private struct WeightSection: View {
    let log: WeightLog

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "scalemass.fill")
                    .font(.headline)
                    .foregroundStyle(Color.ctAccent)
                Text("Вес")
                    .font(.headline)
                Spacer()
                Text(String(format: "%.1f кг", log.weight))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.ctAccent)
            }
            .padding(.horizontal, CT.Spacing.md)
            .padding(.vertical, CT.Spacing.md)

            Divider()
                .padding(.horizontal, CT.Spacing.md)

            HStack {
                Text("Взвешивание")
                    .font(.subheadline)
                Spacer()
                Text(Self.timeFormatter.string(from: log.loggedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, CT.Spacing.md)
            .padding(.vertical, CT.Spacing.xs)
            .padding(.bottom, CT.Spacing.sm)
        }
        .ctSectionCard()
    }
}

// MARK: - ActivitySheet

public struct ActivitySheet: View {
    public let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var activityType = ""
    @State private var caloriesBurned = ""
    @State private var durationMinutes = ""

    private let db = AppDatabase.shared

    var canSave: Bool {
        !activityType.isEmpty && !caloriesBurned.isEmpty
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Активность") {
                    TextField("Тип активности (напр. Бег)", text: $activityType)

                    HStack {
                        TextField("Длительность", text: $durationMinutes)
                        #if os(iOS)
                            .keyboardType(.numberPad)
                        #endif
                        Text("мин")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        TextField("Потрачено калорий", text: $caloriesBurned)
                        #if os(iOS)
                            .keyboardType(.decimalPad)
                        #endif
                        Text("ккал")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Добавить активность")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { saveActivity() }
                        .disabled(!canSave)
                }
            }
        }
    }

    private func saveActivity() {
        let cal = Double(caloriesBurned.replacingOccurrences(of: ",", with: ".")) ?? 0
        let dur = Int(durationMinutes) ?? 0

        Task {
            var activity = Activity(
                activityType: activityType,
                durationMinutes: dur,
                caloriesBurned: cal,
                performedAt: Date()
            )
            try? await db.pool.write { db in try activity.insert(db) }
            await MainActor.run {
                onSave()
                dismiss()
            }
        }
    }
}

// MARK: - WeightEntrySheet

public struct WeightEntrySheet: View {
    public let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var weightText = ""

    private let db = AppDatabase.shared

    public var body: some View {
        NavigationStack {
            Form {
                Section("Введите вес") {
                    HStack {
                        TextField("Вес", text: $weightText)
                        #if os(iOS)
                            .keyboardType(.decimalPad)
                        #endif
                        Text("кг")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Вес")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { saveWeight() }
                        .disabled(weightText.isEmpty)
                }
            }
        }
    }

    private func saveWeight() {
        guard let w = Double(weightText.replacingOccurrences(of: ",", with: ".")) else { return }
        Task {
            var log = WeightLog(weight: w, loggedAt: Date())
            try? await db.pool.write { db in try log.insert(db) }
            #if os(iOS)
            await HealthKitService.shared.saveWeight(w, date: Date())
            #endif
            await MainActor.run {
                onSave()
                dismiss()
            }
        }
    }
}

// MARK: - MacroLabel (kept for compatibility)

public struct MacroLabel: View {
    public let name: String
    public let value: Double
    public let color: Color

    public var body: some View {
        VStack(spacing: 2) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            Text("\(Int(value))г").font(.callout).fontWeight(.semibold).foregroundStyle(color)
        }
    }
}
