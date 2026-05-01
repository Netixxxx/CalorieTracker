import SwiftUI

struct ActivityRingsView: View {
    let calories: Double
    let targetCalories: Double
    let protein: Double
    let targetProtein: Double
    let fat: Double
    let targetFat: Double
    let carbs: Double
    let targetCarbs: Double

    var compact: Bool = false

    @State private var animationProgress: Double = 0

    private var strokeWidth: CGFloat {
        if compact {
            #if os(macOS)
            return 11
            #else
            return 9
            #endif
        } else {
            #if os(macOS)
            return 20
            #else
            return 14
            #endif
        }
    }

    private var canvasSize: CGFloat {
        if compact {
            #if os(macOS)
            return 140
            #else
            return 120
            #endif
        } else {
            #if os(macOS)
            return 340
            #else
            return 200
            #endif
        }
    }

    private var radii: [CGFloat] {
        if compact {
            #if os(macOS)
            return [56, 43, 31, 19]
            #else
            return [48, 37, 26, 16]
            #endif
        } else {
            #if os(macOS)
            return [142, 110, 79, 49]
            #else
            return [83, 65, 47, 29]
            #endif
        }
    }

    private let colors: [Color] = [
        Color.ctCalories,
        Color.ctProtein,
        Color.ctFat,
        Color.ctCarbs
    ]

    private var fractions: [Double] {
        let targets = [targetCalories, targetProtein, targetFat, targetCarbs]
        let values  = [calories, protein, fat, carbs]
        return zip(values, targets).map { val, tgt in
            guard tgt > 0 else { return 0 }
            return val / tgt
        }
    }

    var body: some View {
        if compact {
            ringsStack
        } else {
            VStack(spacing: 20) {
                ringsStack
                balanceLabel
                    .frame(maxWidth: .infinity, alignment: .center)
                legendGrid
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private var ringsStack: some View {
        ZStack {
            ForEach(0..<4) { i in
                RingShape(
                    radius: radii[i],
                    fraction: min(fractions[i], 1.0) * animationProgress,
                    overflow: max(fractions[i] - 1.0, 0) * animationProgress,
                    strokeWidth: strokeWidth,
                    color: colors[i]
                )
            }
        }
        .frame(width: canvasSize, height: canvasSize)
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) { animationProgress = 1.0 }
        }
        .onChange(of: calories) {
            animationProgress = 0
            withAnimation(.easeOut(duration: 0.8)) { animationProgress = 1.0 }
        }
    }

    private var legendGrid: some View {
        Grid(horizontalSpacing: 24, verticalSpacing: 12) {
            GridRow {
                RingLegendRow(color: Color.ctCalories, name: "Калории", current: calories, target: targetCalories, unit: "ккал")
                RingLegendRow(color: Color.ctProtein,  name: "Белки",   current: protein,  target: targetProtein,  unit: "г")
            }
            GridRow {
                RingLegendRow(color: Color.ctFat,   name: "Жиры",     current: fat,   target: targetFat,   unit: "г")
                RingLegendRow(color: Color.ctCarbs, name: "Углеводы", current: carbs, target: targetCarbs, unit: "г")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var balanceLabel: some View {
        let remaining = targetCalories - calories
        return Group {
            if remaining >= 0 {
                Text("Осталось \(Int(remaining)) ккал")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.ctAccent)
            } else {
                Text("Превышение на \(Int(-remaining)) ккал")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.red)
            }
        }
        .multilineTextAlignment(.center)
    }
}

// MARK: - RingShape

private struct RingShape: View {
    let radius: CGFloat
    let fraction: Double
    let overflow: Double
    let strokeWidth: CGFloat
    let color: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.2), lineWidth: strokeWidth)
                .frame(width: radius * 2, height: radius * 2)

            Circle()
                .trim(from: 0, to: CGFloat(fraction))
                .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
                .frame(width: radius * 2, height: radius * 2)
                .rotationEffect(.degrees(-90))

            if overflow > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(overflow, 1.0)))
                    .stroke(color.opacity(0.6), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
                    .frame(width: radius * 2, height: radius * 2)
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}

// MARK: - RingLegendRow

private struct RingLegendRow: View {
    let color: Color
    let name: String
    let current: Double
    let target: Double
    let unit: String

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 10, height: 10)
                Text(name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text("\(Int(current)) / \(Int(target)) \(unit)")
                .font(.headline)
                .fontWeight(.bold)
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }
}
