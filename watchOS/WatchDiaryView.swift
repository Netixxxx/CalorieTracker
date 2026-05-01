import SwiftUI

private let watchAccentColor: Color = Color(red: 0.114, green: 0.620, blue: 0.459)

struct WatchDiaryView: View {

    @StateObject private var connectivity = WatchConnectivityService.shared
    @State private var showAddMeal = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    calorieRingView
                    macrosRow
                    mealsSection
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle("Дневник")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        connectivity.requestDiary()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(connectivity.isLoading)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddMeal = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddMeal) {
                WatchAddMealView()
            }
            .onAppear {
                connectivity.requestDiary()
            }
        }
    }

    // MARK: - Calorie Ring

    private var calorieRingView: some View {
        ZStack {
            // Background ring
            Circle()
                .stroke(watchAccentColor.opacity(0.2), lineWidth: 10)

            // Progress ring
            Circle()
                .trim(from: 0, to: connectivity.summary.progress)
                .stroke(
                    watchAccentColor,
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.5), value: connectivity.summary.progress)

            VStack(spacing: 2) {
                if connectivity.isLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                } else {
                    Text("\(Int(connectivity.summary.remaining))")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("осталось")
                        .font(.system(size: 10))
                        .foregroundColor(.gray)
                    Text("из \(Int(connectivity.summary.target))")
                        .font(.system(size: 10))
                        .foregroundColor(.gray)
                }
            }
        }
        .frame(width: 120, height: 120)
        .padding(.top, 4)
    }

    // MARK: - Macros Row

    private var macrosRow: some View {
        HStack(spacing: 6) {
            macroChip(
                label: "Б",
                value: connectivity.summary.protein,
                color: Color(red: 0.33, green: 0.59, blue: 0.99)
            )
            macroChip(
                label: "Ж",
                value: connectivity.summary.fat,
                color: Color(red: 0.99, green: 0.62, blue: 0.33)
            )
            macroChip(
                label: "У",
                value: connectivity.summary.carbs,
                color: Color(red: 0.55, green: 0.83, blue: 0.58)
            )
        }
    }

    private func macroChip(label: String, value: Double, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(color)
            Text("\(Int(value))г")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(color.opacity(0.15))
        .cornerRadius(8)
    }

    // MARK: - Meals Section

    private var mealsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if connectivity.meals.isEmpty {
                Text("Нет приёмов пищи")
                    .font(.caption)
                    .foregroundColor(.gray)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                ForEach(connectivity.meals) { meal in
                    mealRow(meal)
                }
            }

            if let error = connectivity.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
        }
    }

    private func mealRow(_ meal: WatchMealItem) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(mealTypeLabel(meal.mealType))
                    .font(.system(size: 10))
                    .foregroundColor(.gray)
            }
            Spacer()
            Text("\(Int(meal.calories)) ккал")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(watchAccentColor)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(Color.white.opacity(0.05))
        .cornerRadius(8)
    }

    private func mealTypeLabel(_ type: String) -> String {
        switch type {
        case "breakfast": return "Завтрак"
        case "lunch": return "Обед"
        case "dinner": return "Ужин"
        case "snack": return "Перекус"
        default: return type
        }
    }
}
