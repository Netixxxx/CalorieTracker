import SwiftUI
import GRDB

// MARK: - View State

private enum AddMealState {
    case search
    case loadingAI
    case edit
}

// MARK: - AddMealView

struct AddMealView: View {
    let date: Date
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("deepseek_api_key") private var deepseekApiKey = ""

    // State machine
    @State private var viewState: AddMealState = .search

    // Search state
    @State private var searchText = ""
    @State private var searchResults: [Product] = []
    @State private var frequentProducts: [String] = []
    @State private var recentProducts: [Product] = []
    @State private var searchTask: Task<Void, Never>?

    // Edit state
    @State private var editName = ""
    @State private var editCalories = ""
    @State private var editProtein = ""
    @State private var editFat = ""
    @State private var editCarbs = ""
    @State private var weightGrams = "100"
    @State private var mealType = ""
    @State private var aiError: String? = nil
    @State private var saveError: String?

    // Source tracking
    @State private var sourceProduct: Product? = nil
    @State private var editFieldsChanged = false
    @State private var availablePortions: [ProductPortion] = []

    private let db = AppDatabase.shared
    private let accentColor = Color(red: 0.114, green: 0.620, blue: 0.459)

    let mealTypes = ["breakfast", "lunch", "dinner", "snack"]
    let mealTypeLabels = ["Завтрак", "Обед", "Ужин", "Перекус"]

    var defaultMealType: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 6..<11: return "breakfast"
        case 11..<15: return "lunch"
        case 15..<19: return "dinner"
        default: return "snack"
        }
    }

    // MARK: - Computed

    private var weightDouble: Double? {
        Double(weightGrams.replacingOccurrences(of: ",", with: "."))
    }

    private var portionPreview: (cal: Double, p: Double, f: Double, c: Double)? {
        guard let w = weightDouble,
              let cal = Double(editCalories.replacingOccurrences(of: ",", with: ".")),
              let prot = Double(editProtein.replacingOccurrences(of: ",", with: ".")),
              let fat = Double(editFat.replacingOccurrences(of: ",", with: ".")),
              let carbs = Double(editCarbs.replacingOccurrences(of: ",", with: "."))
        else { return nil }
        let k = w / 100
        return (cal * k, prot * k, fat * k, carbs * k)
    }

    private var canSave: Bool {
        !editName.isEmpty &&
        Double(editCalories.replacingOccurrences(of: ",", with: ".")) != nil &&
        weightDouble != nil &&
        !mealType.isEmpty
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Group {
                switch viewState {
                case .search:
                    searchView
                case .loadingAI:
                    loadingAIView
                case .edit:
                    editView
                }
            }
            .navigationTitle(navigationTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                if viewState == .edit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Добавить") { saveMeal() }
                            .disabled(!canSave)
                            .fontWeight(.semibold)
                    }
                }
            }
        }
        .onAppear {
            mealType = defaultMealType
            loadFrequentAndRecent()
        }
        .alert("Ошибка сохранения", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK") { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    private var navigationTitle: String {
        switch viewState {
        case .search: return "Добавить еду"
        case .loadingAI: return "AI распознавание"
        case .edit: return "Детали"
        }
    }

    // MARK: - Search View

    private var searchView: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Search field
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 17))
                    TextField("Найти продукт...", text: $searchText)
                        .font(.system(size: 17))
                        .submitLabel(.search)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            searchResults = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .onChange(of: searchText) { _, newValue in
                    scheduleSearch(query: newValue)
                }

                if searchText.count >= 2 {
                    // Search results + AI/Manual buttons
                    searchResultsSection
                } else {
                    // Frequent + Recent
                    if !frequentProducts.isEmpty {
                        frequentSection
                    }
                    if !recentProducts.isEmpty {
                        recentSection
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var searchResultsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // AI and manual buttons
            VStack(spacing: 10) {
                Button {
                    runAIRecognition(query: searchText)
                } label: {
                    Label("Найти через AI", systemImage: "sparkles")
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(accentColor, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }

                Button {
                    openManualEdit(prefillName: searchText)
                } label: {
                    Label("Ввести КБЖУ вручную", systemImage: "pencil")
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 16)

            if !searchResults.isEmpty {
                Text("Найдено в базе")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 6)

                VStack(spacing: 0) {
                    ForEach(searchResults, id: \.id) { product in
                        ProductRow(product: product, accentColor: accentColor) {
                            selectProduct(product)
                        }
                        if product.id != searchResults.last?.id {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(.background, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
            }
        }
    }

    private var frequentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Часто добавляемые")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(frequentProducts, id: \.self) { name in
                        Button {
                            searchText = name
                            scheduleSearch(query: name)
                        } label: {
                            Text(name)
                                .font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(accentColor.opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: 20))
                                .foregroundStyle(accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Недавние")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                ForEach(recentProducts, id: \.id) { product in
                    ProductRow(product: product, accentColor: accentColor) {
                        selectProduct(product)
                    }
                    if product.id != recentProducts.last?.id {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Loading AI View

    private var loadingAIView: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressView()
                .scaleEffect(1.4)
            Text("AI распознаёт продукт...")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Edit View

    private var editView: some View {
        ScrollView {
            VStack(spacing: 16) {
                // AI error banner
                if let error = aiError {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }

                // Name field
                VStack(alignment: .leading, spacing: 8) {
                    Text("Название")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        TextField("Название продукта", text: $editName)
                            .font(.system(size: 16))
                            .onChange(of: editName) { _, _ in editFieldsChanged = true }

                        Button {
                            guard !editName.isEmpty else { return }
                            runAIRecognition(query: editName)
                        } label: {
                            Label("AI", systemImage: "sparkles")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(accentColor.opacity(0.15),
                                            in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 16)
                .padding(.top, aiError == nil ? 12 : 0)

                // КБЖУ 2x2 grid
                VStack(alignment: .leading, spacing: 8) {
                    Text("КБЖУ на 100 г")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        NutrientField(label: "Ккал", placeholder: "0", value: $editCalories,
                                      onChange: { editFieldsChanged = true })
                        NutrientField(label: "Белки (г)", placeholder: "0", value: $editProtein,
                                      onChange: { editFieldsChanged = true })
                        NutrientField(label: "Жиры (г)", placeholder: "0", value: $editFat,
                                      onChange: { editFieldsChanged = true })
                        NutrientField(label: "Углеводы (г)", placeholder: "0", value: $editCarbs,
                                      onChange: { editFieldsChanged = true })
                    }
                }
                .padding(.horizontal, 16)

                // Portion preview
                if let preview = portionPreview {
                    HStack(spacing: 0) {
                        PortionMacro(label: "ккал", value: preview.cal, color: accentColor)
                        Divider().frame(height: 36)
                        PortionMacro(label: "Б", value: preview.p, color: .blue)
                        Divider().frame(height: 36)
                        PortionMacro(label: "Ж", value: preview.f, color: .orange)
                        Divider().frame(height: 36)
                        PortionMacro(label: "У", value: preview.c, color: .purple)
                    }
                    .padding(.vertical, 10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 16)
                }

                // Portion chips (if product has saved portions)
                if !availablePortions.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Быстрый выбор порции")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(availablePortions) { portion in
                                    Button {
                                        weightGrams = String(Int(portion.grams))
                                    } label: {
                                        Text(portion.name)
                                            .font(.system(size: 14, weight: .medium))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(
                                                weightGrams == String(Int(portion.grams))
                                                    ? accentColor
                                                    : accentColor.opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: 20)
                                            )
                                            .foregroundStyle(
                                                weightGrams == String(Int(portion.grams))
                                                    ? .white
                                                    : accentColor
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // Weight field
                VStack(alignment: .leading, spacing: 8) {
                    Text("Вес порции")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)

                    HStack {
                        TextField("100", text: $weightGrams)
                            .font(.system(size: 16))
#if os(iOS)
                            .keyboardType(.decimalPad)
#endif
                        Text("г")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 16))
                    }
                    .padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 16)

                // Meal type picker
                VStack(alignment: .leading, spacing: 8) {
                    Text("Приём пищи")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)

                    Picker("", selection: $mealType) {
                        ForEach(0..<mealTypes.count, id: \.self) { i in
                            Text(mealTypeLabels[i]).tag(mealTypes[i])
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal, 16)

                // Add button
                Button {
                    saveMeal()
                } label: {
                    Text("Добавить")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(canSave ? accentColor : Color.secondary.opacity(0.3),
                                    in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(canSave ? .white : Color.secondary)
                }
                .disabled(!canSave)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    // MARK: - Actions

    private func scheduleSearch(query: String) {
        searchTask?.cancel()
        guard query.count >= 2 else {
            searchResults = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await performSearch(query: query)
        }
    }

    private func performSearch(query: String) async {
        let normalized = query.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .trimmingCharacters(in: .whitespaces)
        let results = try? await db.pool.read { db in
            try Product
                .filter(
                    Column("normalizedName").like("%\(normalized)%") ||
                    Column("name").like("%\(query)%")
                )
                .order(Column("name"))
                .limit(20)
                .fetchAll(db)
        }
        await MainActor.run {
            searchResults = results ?? []
        }
    }

    private func loadFrequentAndRecent() {
        Task {
            // Frequent: top-5 by usage count in last 30 days
            let thirtyDaysAgo = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
            let frequent = try? await db.pool.read { db -> [String] in
                let rows = try Row.fetchAll(db, sql: """
                    SELECT productNormalizedName, COUNT(*) as cnt
                    FROM meal
                    WHERE eatenAt >= ?
                    GROUP BY productNormalizedName
                    ORDER BY cnt DESC
                    LIMIT 5
                """, arguments: [thirtyDaysAgo])
                return rows.compactMap { row in
                    (row["productNormalizedName"] as? String)
                }
            }

            // Recent: last 10 unique products by eatenAt DESC
            let recent = try? await db.pool.read { db -> [Product] in
                let rows = try Row.fetchAll(db, sql: """
                    SELECT DISTINCT m.productNormalizedName
                    FROM meal m
                    ORDER BY m.eatenAt DESC
                    LIMIT 10
                """)
                let names = rows.compactMap { $0["productNormalizedName"] as? String }
                var products: [Product] = []
                for name in names {
                    if let p = try Product
                        .filter(Column("normalizedName") == name)
                        .fetchOne(db) {
                        products.append(p)
                    }
                }
                return products
            }

            await MainActor.run {
                // Show display names for frequent chips
                if let frequent = frequent {
                    // Resolve normalized names to display names
                    Task {
                        let names = try? await db.pool.read { db -> [String] in
                            var result: [String] = []
                            for norm in frequent {
                                if let p = try Product
                                    .filter(Column("normalizedName") == norm)
                                    .fetchOne(db) {
                                    result.append(p.name)
                                }
                            }
                            return result
                        }
                        await MainActor.run {
                            frequentProducts = names ?? []
                        }
                    }
                }
                recentProducts = recent ?? []
            }
        }
    }

    private func selectProduct(_ product: Product) {
        sourceProduct = product
        editFieldsChanged = false
        editName = product.name
        editCalories = formatDouble(product.calories)
        editProtein = formatDouble(product.protein)
        editFat = formatDouble(product.fat)
        editCarbs = formatDouble(product.carbs)
        weightGrams = "100"
        aiError = nil
        availablePortions = []
        viewState = .edit
        if let productId = product.id {
            Task {
                let portions = try? await db.pool.read { db in
                    try ProductPortion
                        .filter(Column("productId") == productId)
                        .fetchAll(db)
                }
                await MainActor.run { availablePortions = portions ?? [] }
            }
        }
    }

    private func openManualEdit(prefillName: String) {
        sourceProduct = nil
        editFieldsChanged = false
        editName = prefillName
        editCalories = ""
        editProtein = ""
        editFat = ""
        editCarbs = ""
        weightGrams = "100"
        aiError = nil
        availablePortions = []
        viewState = .edit
    }

    private func runAIRecognition(query: String) {
        guard !deepseekApiKey.isEmpty else {
            aiError = "API ключ DeepSeek не задан. Укажите его в настройках."
            openManualEdit(prefillName: query)
            return
        }
        viewState = .loadingAI
        Task {
            do {
                let result = try await DeepSeekService.shared.recognize(query, apiKey: deepseekApiKey)
                await MainActor.run {
                    sourceProduct = nil
                    editFieldsChanged = false
                    editName = result.name
                    editCalories = formatDouble(result.calories)
                    editProtein = formatDouble(result.protein)
                    editFat = formatDouble(result.fat)
                    editCarbs = formatDouble(result.carbs)
                    weightGrams = "100"
                    aiError = nil
                    viewState = .edit
                }
            } catch {
                await MainActor.run {
                    aiError = "AI не смог распознать продукт. Введите КБЖУ вручную."
                    openManualEdit(prefillName: query)
                }
            }
        }
    }

    private func saveMeal() {
        guard canSave,
              let grams = weightDouble,
              let cal = Double(editCalories.replacingOccurrences(of: ",", with: ".")),
              let prot = Double(editProtein.replacingOccurrences(of: ",", with: ".")),
              let fat = Double(editFat.replacingOccurrences(of: ",", with: ".")),
              let carbs = Double(editCarbs.replacingOccurrences(of: ",", with: "."))
        else { return }

        // Combine selected date with current time
        let now = Date()
        let calendar = Calendar.current
        var comps = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComps = calendar.dateComponents([.hour, .minute], from: now)
        comps.hour = timeComps.hour
        comps.minute = timeComps.minute
        let eatenAt = calendar.date(from: comps) ?? date

        let k = grams / 100
        let portionCal = cal * k
        let portionProt = prot * k
        let portionFat = fat * k
        let portionCarbs = carbs * k

        let normalized = editName.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .trimmingCharacters(in: .whitespaces)

        Task {
            do {
                try await upsertProduct(normalized: normalized, cal: cal, prot: prot, fat: fat, carbs: carbs)
                var meal = Meal(
                    productName: editName,
                    productNormalizedName: normalized,
                    weightGrams: grams,
                    mealType: mealType,
                    calories: portionCal,
                    protein: portionProt,
                    fat: portionFat,
                    carbs: portionCarbs,
                    eatenAt: eatenAt
                )
                try await db.pool.write { db in try meal.insert(db) }
                #if os(iOS)
                let dayStart = calendar.startOfDay(for: eatenAt)
                let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
                let dayMeals = (try? await db.pool.read { db in
                    try Meal
                        .filter(Column("eatenAt") >= dayStart && Column("eatenAt") < dayEnd)
                        .fetchAll(db)
                }) ?? []
                await HealthKitService.shared.syncNutrition(for: eatenAt, meals: dayMeals)
                #endif
                await MainActor.run { onSave(); dismiss() }
            } catch {
                await MainActor.run { saveError = error.localizedDescription }
            }
        }
    }

    private func upsertProduct(normalized: String, cal: Double, prot: Double, fat: Double, carbs: Double) async throws {
        // Product from DB, fields unchanged — nothing to do
        if sourceProduct != nil, !editFieldsChanged { return }
        let existing = try await db.pool.read { db in
            try Product.filter(Column("normalizedName") == normalized).fetchOne(db)
        }
        if var product = existing {
            // Update KBZHU in the catalogue if user edited the values
            if editFieldsChanged {
                product.name = editName
                product.calories = cal
                product.protein = prot
                product.fat = fat
                product.carbs = carbs
                try await db.pool.write { db in try product.update(db) }
            }
            return
        }
        var newProduct = Product(name: editName, normalizedName: normalized,
                                  calories: cal, protein: prot, fat: fat, carbs: carbs, source: "manual")
        try await db.pool.write { db in try newProduct.insert(db) }
    }

    private func formatDouble(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(value))
            : String(format: "%.1f", value)
    }
}

// MARK: - Supporting Views

private struct ProductRow: View {
    let product: Product
    let accentColor: Color
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(product.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.primary)
                    Text("\(Int(product.calories)) ккал / 100г")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(accentColor)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct NutrientField: View {
    let label: String
    let placeholder: String
    @Binding var value: String
    let onChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $value)
                .font(.system(size: 16, weight: .medium))
#if os(iOS)
                .keyboardType(.decimalPad)
#endif
                .padding(10)
                .background(.background, in: RoundedRectangle(cornerRadius: 10))
                .onChange(of: value) { _, _ in onChange() }
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct PortionMacro: View {
    let label: String
    let value: Double
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(value < 10 ? String(format: "%.1f", value) : String(Int(value)))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - MacroPreview (legacy compatibility)

struct MacroPreview: View {
    let label: String
    let value: Int

    var body: some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.headline)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Preview

#Preview {
    AddMealView(date: Date(), onSave: {})
}
