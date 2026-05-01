import SwiftUI
import GRDB

struct ProductsView: View {
    @State private var products: [Product] = []
    @State private var searchText = ""
    @State private var editingProduct: Product? = nil

    private let db = AppDatabase.shared

    var body: some View {
        List {
            ForEach(products, id: \.id) { product in
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.name).font(.headline)
                    HStack {
                        Text("\(Int(product.calories)) ккал")
                        Text("·")
                        Text("Б \(Int(product.protein))г")
                        Text("Ж \(Int(product.fat))г")
                        Text("У \(Int(product.carbs))г")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .onTapGesture { editingProduct = product }
                .swipeActions(edge: .leading) {
                    Button { editingProduct = product } label: {
                        Label("Изменить", systemImage: "pencil")
                    }
                    .tint(.orange)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) { delete(product) } label: {
                        Label("Удалить", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("Продукты")
        .searchable(text: $searchText, prompt: "Поиск продуктов")
        .onChange(of: searchText) { _, _ in loadProducts() }
        .task { loadProducts() }
        .sheet(item: $editingProduct) { product in
            ProductEditSheet(product: product, onSave: loadProducts)
        }
    }

    private func delete(_ product: Product) {
        Task {
            try? await db.pool.write { db in try product.delete(db) }
            loadProducts()
        }
    }

    private func loadProducts() {
        let query = searchText.lowercased()
        Task {
            let results = try? await db.pool.read { db in
                if query.isEmpty {
                    return try Product.order(Column("name")).limit(100).fetchAll(db)
                }
                return try Product
                    .filter(Column("normalizedName").like("%\(query)%") || Column("name").like("%\(query)%"))
                    .order(Column("name"))
                    .limit(50)
                    .fetchAll(db)
            }
            await MainActor.run { products = results ?? [] }
        }
    }
}

// MARK: - ProductEditSheet

private struct ProductEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var calories: String
    @State private var protein: String
    @State private var fat: String
    @State private var carbs: String

    @State private var portions: [ProductPortion] = []
    @State private var newPortionName = ""
    @State private var newPortionGrams = ""

    let product: Product
    let onSave: () -> Void

    private let db = AppDatabase.shared

    init(product: Product, onSave: @escaping () -> Void) {
        self.product = product
        self.onSave = onSave
        _name     = State(initialValue: product.name)
        _calories = State(initialValue: fmt(product.calories))
        _protein  = State(initialValue: fmt(product.protein))
        _fat      = State(initialValue: fmt(product.fat))
        _carbs    = State(initialValue: fmt(product.carbs))
    }

    private var canAddPortion: Bool {
        !newPortionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        dbl(newPortionGrams) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Название") {
                    TextField("Название продукта", text: $name)
                }
                Section("КБЖУ на 100 г") {
                    numRow("Калории",  value: $calories, unit: "ккал")
                    numRow("Белки",    value: $protein,  unit: "г")
                    numRow("Жиры",     value: $fat,      unit: "г")
                    numRow("Углеводы", value: $carbs,    unit: "г")
                }
                Section("Порции") {
                    ForEach(portions) { portion in
                        HStack {
                            Text(portion.name)
                            Spacer()
                            Text("\(Int(portion.grams)) г").foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { indices in
                        let toDelete = indices.map { portions[$0] }
                        Task {
                            try? await db.pool.write { db in
                                for p in toDelete { try p.delete(db) }
                            }
                            await MainActor.run {
                                portions.remove(atOffsets: indices)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("Название (напр. 1 стакан)", text: $newPortionName)
                        TextField("г", text: $newPortionGrams)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .frame(width: 60)
                            .multilineTextAlignment(.trailing)
                        Button {
                            addPortion()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(canAddPortion ? .blue : .secondary)
                        }
                        .disabled(!canAddPortion)
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Редактирование")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .task { loadPortions() }
    }

    private func numRow(_ label: String, value: Binding<String>, unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: value)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func loadPortions() {
        guard let productId = product.id else { return }
        Task {
            let result = try? await db.pool.read { db in
                try ProductPortion
                    .filter(Column("productId") == productId)
                    .fetchAll(db)
            }
            await MainActor.run { portions = result ?? [] }
        }
    }

    private func addPortion() {
        guard let productId = product.id,
              let grams = dbl(newPortionGrams),
              !newPortionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }

        let portionName = newPortionName.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            var pp = ProductPortion(productId: productId, name: portionName, grams: grams)
            try? await db.pool.write { db in try pp.insert(db) }
            await MainActor.run {
                if pp.id != nil { portions.append(pp) }
                newPortionName = ""
                newPortionGrams = ""
                loadPortions()
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let cal  = dbl(calories) ?? product.calories
        let prot = dbl(protein)  ?? product.protein
        let f    = dbl(fat)      ?? product.fat
        let c    = dbl(carbs)    ?? product.carbs

        Task {
            try? await db.pool.write { db in
                var p = product
                p.name           = trimmed
                p.normalizedName = trimmed.lowercased()
                p.calories       = cal
                p.protein        = prot
                p.fat            = f
                p.carbs          = c
                try p.update(db)
            }
            await MainActor.run { onSave(); dismiss() }
        }
    }
}

private func fmt(_ v: Double) -> String { String(format: "%.1f", v) }
private func dbl(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
