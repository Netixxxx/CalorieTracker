import SwiftUI
import GRDB

// MARK: - Редактируемые поля

enum EditableField: String, Identifiable {
    case age, weight, height, targetWeight
    var id: String { rawValue }

    var title: String {
        switch self {
        case .age:          return "Возраст"
        case .weight:       return "Вес"
        case .height:       return "Рост"
        case .targetWeight: return "Целевой вес"
        }
    }

    var unit: String {
        switch self {
        case .age:          return "лет"
        case .weight:       return "кг"
        case .height:       return "см"
        case .targetWeight: return "кг"
        }
    }

    #if canImport(UIKit)
    var keyboardType: UIKeyboardType {
        switch self {
        case .age, .height: return .numberPad
        case .weight, .targetWeight: return .decimalPad
        }
    }
    #endif
}

// MARK: - Уровни активности

private struct ActivityLevel {
    let value: Double
    let label: String
}

private let activityLevels: [ActivityLevel] = [
    ActivityLevel(value: 1.2,   label: "Сидячий (офис)"),
    ActivityLevel(value: 1.375, label: "Лёгкая (1-2 р/нед)"),
    ActivityLevel(value: 1.55,  label: "Средняя (3-5 р/нед)"),
    ActivityLevel(value: 1.725, label: "Высокая (6-7 р/нед)"),
    ActivityLevel(value: 1.9,   label: "Очень высокая (спортсмен)")
]

private func activityLabel(for value: Double?) -> String {
    guard let v = value else { return "—" }
    return activityLevels.min(by: { abs($0.value - v) < abs($1.value - v) })?.label ?? "—"
}

private func nextActivityLevel(after current: Double?) -> Double {
    guard let c = current else { return activityLevels[0].value }
    let idx = activityLevels.firstIndex(where: { abs($0.value - c) < 0.001 }) ?? -1
    let next = (idx + 1) % activityLevels.count
    return activityLevels[next].value
}

// MARK: - ProfileView

struct ProfileView: View {
    @State private var profile: Profile?
    @State private var latestWeight: WeightLog?

    @State private var editingField: EditableField?
    @State private var fieldInputText = ""

    @State private var showWeightEntry = false
    @State private var showActivityEntry = false
    @State private var newWeight = ""

    private let db = AppDatabase.shared

    // MARK: Вычисляемые свойства

    private var currentWeight: Double? { latestWeight?.weight ?? profile?.weight }

    private var bmr: Double {
        guard let p = profile,
              let w = currentWeight,
              let h = p.height,
              let a = p.age else { return 0 }
        let base = 10 * w + 6.25 * h - 5 * Double(a)
        return p.gender == "m" ? base + 5 : base - 161
    }

    private var tdee: Double {
        guard let level = profile?.activityLevel, bmr > 0 else { return 0 }
        return bmr * level
    }

    private var targetCalories: Double {
        switch profile?.goal {
        case "cut":  return tdee - 500
        case "bulk": return tdee + 300
        default:     return tdee
        }
    }

    private var macros: (protein: Double, fat: Double, carbs: Double) {
        guard let p = profile,
              let w = currentWeight,
              targetCalories > 0 else { return (0, 0, 0) }

        switch p.goal {
        case "cut":
            let protein = w * 2
            let fat = targetCalories * 0.25 / 9
            let carbs = (targetCalories - protein * 4 - fat * 9) / 4
            return (protein, fat, max(0, carbs))
        case "bulk":
            let protein = w * 1.8
            let fat = targetCalories * 0.28 / 9
            let carbs = (targetCalories - protein * 4 - fat * 9) / 4
            return (protein, fat, max(0, carbs))
        default:
            let protein = w * 1.6
            let fat = targetCalories * 0.30 / 9
            let carbs = (targetCalories - protein * 4 - fat * 9) / 4
            return (protein, fat, max(0, carbs))
        }
    }

    private var weightProgressFraction: Double {
        guard let p = profile,
              let target = p.targetWeight,
              let initial = p.weight,
              let current = currentWeight,
              abs(initial - target) > 0.01 else { return 0 }
        let total = abs(initial - target)
        let done = abs(current - initial)
        return min(done / total, 1.0)
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(spacing: CT.Spacing.md) {
                if profile != nil {
                    profilePassportCard
                        .padding(.horizontal, CT.Spacing.md)
                        .padding(.top, CT.Spacing.sm)

                    parametersSection
                    macrosSection
                    weightEntryButton
                    activityEntryButton
                } else {
                    ContentUnavailableView(
                        "Нет данных профиля",
                        systemImage: "person.crop.circle.badge.exclamationmark",
                        description: Text("Заполните параметры ниже")
                    )
                    createProfileButton
                }
            }
            .padding(.bottom, CT.Spacing.md)
        }
        .navigationTitle("Профиль")
        .task { loadProfile() }
        .sheet(item: $editingField) { field in
            fieldEditSheet(field: field)
        }
        .sheet(isPresented: $showWeightEntry) {
            weightEntrySheet
        }
        .sheet(isPresented: $showActivityEntry) {
            ActivitySheet { }
        }
    }

    // MARK: - ProfilePassportCard (hero)

    private var profilePassportCard: some View {
        VStack(alignment: .leading, spacing: CT.Spacing.md) {
            // Current weight — large
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(currentWeight.map { String(format: "%.1f", $0) } ?? "—")
                    .font(.system(size: 52, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text("кг")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }

            // 3 metrics: BMR / TDEE / Цель
            HStack(spacing: 0) {
                PassportMetric(value: bmr > 0 ? "\(Int(bmr))" : "—", label: "BMR")
                Divider().frame(height: 30).opacity(0.3)
                PassportMetric(value: tdee > 0 ? "\(Int(tdee))" : "—", label: "TDEE")
                Divider().frame(height: 30).opacity(0.3)
                PassportMetric(
                    value: targetCalories > 0 ? "\(Int(targetCalories))" : "—",
                    label: "Цель",
                    color: Color.ctAccent
                )
            }

            // Progress to target weight
            if let target = profile?.targetWeight, currentWeight != nil {
                VStack(alignment: .leading, spacing: CT.Spacing.xs) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(.white.opacity(0.15))
                                .frame(height: 4)
                            Capsule()
                                .fill(Color.ctDeficit)
                                .frame(width: geo.size.width * CGFloat(weightProgressFraction), height: 4)
                        }
                    }
                    .frame(height: 4)

                    Text("цель: \(String(format: "%.1f", target)) кг")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }

            // Update weight pill button
            Button {
                newWeight = ""
                showWeightEntry = true
            } label: {
                Text("Обновить вес")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, CT.Spacing.md)
                    .padding(.vertical, CT.Spacing.xs)
                    .background(.white.opacity(0.18))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(CT.Spacing.lg)
        .ctHeroCard()
    }

    // MARK: - Секция параметров

    private var parametersSection: some View {
        VStack(spacing: 0) {
            sectionHeader("Параметры")

            Group {
                genderRow
                Divider().padding(.leading, CT.Spacing.md)
                editableRow(field: .age,
                            label: "Возраст",
                            value: profile?.age.map { "\($0) лет" } ?? "—")
                Divider().padding(.leading, CT.Spacing.md)
                editableRow(field: .height,
                            label: "Рост",
                            value: profile?.height.map { "\(Int($0)) см" } ?? "—")
                Divider().padding(.leading, CT.Spacing.md)
                editableRow(field: .weight,
                            label: "Вес",
                            value: currentWeight.map {
                                String(format: "%.1f кг", $0)
                            } ?? "—")
                Divider().padding(.leading, CT.Spacing.md)
                editableRow(field: .targetWeight,
                            label: "Целевой вес",
                            value: profile?.targetWeight.map {
                                String(format: "%.1f кг", $0)
                            } ?? "—")
                Divider().padding(.leading, CT.Spacing.md)
                activityRow
                Divider().padding(.leading, CT.Spacing.md)
                goalRow
            }
        }
        .ctSectionCard()
        .padding(.horizontal, CT.Spacing.md)
    }

    private var genderRow: some View {
        Button {
            guard var p = profile else { return }
            p.gender = (p.gender == "m") ? "f" : "m"
            saveProfile(p)
        } label: {
            HStack {
                Text("Пол")
                    .foregroundStyle(.primary)
                Spacer()
                Text(profile?.genderLabel ?? "—")
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.left.arrow.right")
                    .font(.caption)
                    .foregroundStyle(Color.ctAccent)
            }
            .padding(.horizontal, CT.Spacing.md)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    private var activityRow: some View {
        Button {
            guard var p = profile else { return }
            p.activityLevel = nextActivityLevel(after: p.activityLevel)
            saveProfile(p)
        } label: {
            HStack {
                Text("Активность")
                    .foregroundStyle(.primary)
                Spacer()
                Text(activityLabel(for: profile?.activityLevel))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(Color.ctAccent)
            }
            .padding(.horizontal, CT.Spacing.md)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    private var goalRow: some View {
        VStack(alignment: .leading, spacing: CT.Spacing.sm) {
            Text("Цель")
                .padding(.horizontal, CT.Spacing.md)
                .padding(.top, 12)
                .font(.body)

            Picker("Цель", selection: Binding(
                get: { profile?.goal ?? "maintain" },
                set: { newGoal in
                    guard var p = profile else { return }
                    p.goal = newGoal
                    saveProfile(p)
                }
            )) {
                Text("Похудение").tag("cut")
                Text("Поддержание").tag("maintain")
                Text("Набор").tag("bulk")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, CT.Spacing.md)
            .padding(.bottom, 12)
        }
    }

    private func editableRow(field: EditableField, label: String, value: String) -> some View {
        Button {
            fieldInputText = ""
            editingField = field
        } label: {
            HStack {
                Text(label)
                    .foregroundStyle(.primary)
                Spacer()
                Text(value)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(Color.ctAccent)
            }
            .padding(.horizontal, CT.Spacing.md)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Секция макросов

    private var macrosSection: some View {
        VStack(spacing: 0) {
            sectionHeader("Целевые макросы")

            HStack(spacing: CT.Spacing.sm) {
                MacroCard(label: "Белки",
                          grams: macros.protein,
                          color: Color.ctProtein)
                MacroCard(label: "Жиры",
                          grams: macros.fat,
                          color: Color.ctFat)
                MacroCard(label: "Углеводы",
                          grams: macros.carbs,
                          color: Color.ctCarbs)
            }
            .padding(.horizontal, CT.Spacing.md)
            .padding(.bottom, CT.Spacing.md)
        }
        .ctSectionCard()
        .padding(.horizontal, CT.Spacing.md)
    }

    // MARK: - Кнопка записи веса

    private var weightEntryButton: some View {
        Button {
            newWeight = ""
            showWeightEntry = true
        } label: {
            Label("Записать вес сегодня", systemImage: "scalemass.fill")
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.ctAccent.opacity(0.12))
                .foregroundStyle(Color.ctAccent)
                .clipShape(RoundedRectangle(cornerRadius: CT.Corner.section))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, CT.Spacing.md)
    }

    private var activityEntryButton: some View {
        Button {
            showActivityEntry = true
        } label: {
            Label("Записать активность", systemImage: "flame.fill")
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.ctActivity.opacity(0.12))
                .foregroundStyle(Color.ctActivity)
                .clipShape(RoundedRectangle(cornerRadius: CT.Corner.section))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, CT.Spacing.md)
    }

    private var createProfileButton: some View {
        Button {
            var empty = Profile()
            empty.gender = "m"
            empty.age = 25
            empty.weight = 70
            empty.height = 175
            empty.activityLevel = 1.2
            empty.targetWeight = 65
            empty.goal = "maintain"
            empty.createdAt = Date()
            saveProfile(empty)
        } label: {
            Label("Создать профиль", systemImage: "plus.circle.fill")
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.ctAccent.opacity(0.12))
                .foregroundStyle(Color.ctAccent)
                .clipShape(RoundedRectangle(cornerRadius: CT.Corner.section))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, CT.Spacing.md)
    }

    // MARK: - Sheet: редактирование числового поля

    private func fieldEditSheet(field: EditableField) -> some View {
        NavigationStack {
            Form {
                Section(field.title) {
                    HStack {
                        TextField("0", text: $fieldInputText)
                        #if os(iOS)
                            .keyboardType(field.keyboardType)
                        #endif
                            .onAppear {
                                switch field {
                                case .age:
                                    fieldInputText = profile?.age.map { "\($0)" } ?? ""
                                case .weight:
                                    if let w = currentWeight {
                                        fieldInputText = String(format: "%.1f", w)
                                    }
                                case .height:
                                    if let h = profile?.height {
                                        fieldInputText = "\(Int(h))"
                                    }
                                case .targetWeight:
                                    if let t = profile?.targetWeight {
                                        fieldInputText = String(format: "%.1f", t)
                                    }
                                }
                            }
                        Text(field.unit)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(field.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { editingField = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        applyFieldEdit(field: field)
                        editingField = nil
                    }
                    .disabled(fieldInputText.isEmpty)
                }
            }
        }
    }

    // MARK: - Sheet: запись веса

    private var weightEntrySheet: some View {
        NavigationStack {
            Form {
                Section("Введите вес") {
                    HStack {
                        TextField("0.0", text: $newWeight)
                        #if os(iOS)
                            .keyboardType(.decimalPad)
                        #endif
                        Text("кг")
                    }
                }
            }
            .navigationTitle("Записать вес")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { showWeightEntry = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { saveWeight() }
                        .disabled(newWeight.isEmpty)
                }
            }
        }
    }

    // MARK: - Хедер секции

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.footnote)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer()
        }
        .padding(.horizontal, CT.Spacing.md)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    // MARK: - Логика сохранения

    private func applyFieldEdit(field: EditableField) {
        guard var p = profile else { return }
        let raw = fieldInputText.replacingOccurrences(of: ",", with: ".")

        switch field {
        case .age:
            if let v = Int(raw) { p.age = v }
        case .weight:
            if let v = Double(raw) {
                p.weight = v
                Task {
                    do {
                        var log = WeightLog(weight: v, loggedAt: Date())
                        try await db.pool.write { db in try log.insert(db) }
                    } catch {
                        print("WeightLog insert failed: \(error)")
                    }
                }
            }
        case .height:
            if let v = Double(raw) { p.height = v }
        case .targetWeight:
            if let v = Double(raw) { p.targetWeight = v }
        }

        saveProfile(p)
    }

    private func saveProfile(_ p: Profile) {
        var updated = p
        if let w = currentWeight ?? updated.weight,
           let h = updated.height,
           let a = updated.age {
            let base = 10 * w + 6.25 * h - 5 * Double(a)
            updated.bmr = updated.gender == "m" ? base + 5 : base - 161
            if let level = updated.activityLevel {
                updated.tdee = (updated.bmr ?? 0) * level
            }
        }

        Task {
            do {
                try await db.pool.write { db in
                    if updated.id != nil {
                        try updated.update(db)
                    } else {
                        var insert = updated
                        insert.createdAt = Date()
                        try insert.insert(db)
                    }
                }
                await MainActor.run { loadProfile() }
            } catch {
                print("ProfileView saveProfile error: \(error)")
            }
        }
    }

    private func saveWeight() {
        guard let kg = Double(newWeight.replacingOccurrences(of: ",", with: ".")) else { return }
        Task {
            do {
                var log = WeightLog(weight: kg, loggedAt: Date())
                try await db.pool.write { db in try log.insert(db) }
            } catch {
                print("saveWeight WeightLog insert failed: \(error)")
            }
            if var p = profile {
                p.weight = kg
                saveProfile(p)
            }
            await MainActor.run {
                showWeightEntry = false
                loadProfile()
            }
        }
    }

    private func loadProfile() {
        Task {
            do {
                let (p, w) = try await db.pool.read { db in
                    let prof = try Profile.fetchOne(db)
                    let weight = try WeightLog.order(Column("loggedAt").desc).fetchOne(db)
                    return (prof, weight)
                }
                await MainActor.run {
                    profile = p
                    latestWeight = w
                }
            } catch {
                print("ProfileView loadProfile error: \(error)")
            }
        }
    }
}

// MARK: - PassportMetric

private struct PassportMetric: View {
    let value: String
    let label: String
    var color: Color = .white

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Вспомогательные компоненты (shared)

struct StatCell: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.headline)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct CalorieCell: View {
    let title: String
    let value: Double
    let color: Color
    let subtitle: String

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(Int(value))")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(color)
            Text("ккал")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

struct MacroCard: View {
    let label: String
    let grams: Double
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Text("\(Int(grams)) г")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(color.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
