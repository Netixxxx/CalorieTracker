import SwiftUI

private let watchAccentColor: Color = Color(red: 0.114, green: 0.620, blue: 0.459)

struct WatchAddMealView: View {

    @Environment(\.dismiss) private var dismiss
    @StateObject private var connectivity = WatchConnectivityService.shared

    @State private var searchText = ""
    @State private var selectedProduct: WatchProductItem?
    @State private var selectedGrams: Double = 100
    @State private var selectedMealType: String = defaultMealType()

    private let gramsOptions: [Double] = [50, 100, 150, 200, 250, 300]

    private var filteredProducts: [WatchProductItem] {
        if searchText.isEmpty {
            return connectivity.recentProducts
        }
        return connectivity.recentProducts.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        if let product = selectedProduct {
            confirmView(product: product)
        } else {
            productListView
        }
    }

    // MARK: - Product List (Step 1)

    private var productListView: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Поиск...", text: $searchText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)

                List(filteredProducts) { product in
                    Button {
                        selectedProduct = product
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(product.name)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                            Text("\(Int(product.calories)) ккал/100г")
                                .font(.system(size: 10))
                                .foregroundColor(.gray)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Добавить")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Confirm View (Step 2)

    private func confirmView(product: WatchProductItem) -> some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Text(product.name)
                        .font(.system(size: 14, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)

                    // Grams picker
                    Picker("Граммы", selection: $selectedGrams) {
                        ForEach(gramsOptions, id: \.self) { g in
                            Text("\(Int(g))г").tag(g)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 80)

                    // Calorie preview
                    let previewCal = product.calories * selectedGrams / 100
                    Text("\(Int(previewCal)) ккал")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(watchAccentColor)

                    // Meal type picker
                    Picker("Тип", selection: $selectedMealType) {
                        Text("Завтрак").tag("breakfast")
                        Text("Обед").tag("lunch")
                        Text("Ужин").tag("dinner")
                        Text("Перекус").tag("snack")
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 80)

                    Button {
                        connectivity.addMeal(
                            product: product,
                            grams: selectedGrams,
                            mealType: selectedMealType
                        )
                        dismiss()
                    } label: {
                        Text("Добавить")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(watchAccentColor)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 8)
                }
                .padding(.horizontal, 8)
            }
            .navigationTitle("Порция")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        selectedProduct = nil
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                }
            }
        }
    }
}

// MARK: - Helpers

private func defaultMealType() -> String {
    let hour = Calendar.current.component(.hour, from: Date())
    switch hour {
    case 6..<11: return "breakfast"
    case 11..<15: return "lunch"
    case 15..<19: return "dinner"
    default: return "snack"
    }
}
