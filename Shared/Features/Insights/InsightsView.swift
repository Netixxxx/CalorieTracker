import SwiftUI
import GRDB

private let ctAccent   = Color.ctAccent
private let ctCalories = Color.ctCalories
private let ctProtein  = Color.ctProtein
private let ctFat      = Color.ctFat
private let ctCarbs    = Color.ctCarbs

// MARK: - Analytics data

private struct DayStats {
    let date: Date
    let calories: Double
    let activity: Double
    let balance: Double
    let weight: Double?
}

private struct TopProduct: Identifiable {
    let id = UUID()
    let name: String
    let calories: Double
    let fraction: Double
}

private struct CorrelationResult {
    let r: Double
    let label: String
}

// MARK: - Pearson correlation

private func pearsonR(_ xs: [Double], _ ys: [Double]) -> Double? {
    guard xs.count == ys.count, xs.count > 1 else { return nil }
    let n = Double(xs.count)
    let meanX = xs.reduce(0, +) / n
    let meanY = ys.reduce(0, +) / n
    let num = zip(xs, ys).reduce(0.0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
    let denX = sqrt(xs.reduce(0.0) { $0 + pow($1 - meanX, 2) })
    let denY = sqrt(ys.reduce(0.0) { $0 + pow($1 - meanY, 2) })
    let den = denX * denY
    guard den > 0 else { return nil }
    return num / den
}

private func correlationLabel(_ r: Double) -> String {
    switch abs(r) {
    case 0.7...: return r > 0 ? "сильная прямая" : "сильная обратная"
    case 0.4...: return r > 0 ? "средняя прямая" : "средняя обратная"
    default:     return "слабая"
    }
}

// MARK: - InsightCard

private struct InsightCard: View {
    let title: String
    let value: String
    let subtitle: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title)
                .fontWeight(.bold)
                .foregroundStyle(color)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .ctCard()
    }
}

// MARK: - LineChart

private struct LineChart: View {
    let points: [Double?]
    let target: Double
    let labels: [String]
    let height: CGFloat

    private var maxVal: Double {
        let vals = points.compactMap { $0 }
        return max((vals.max() ?? 0) * 1.1, target * 1.2, 100)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = points.count

            ZStack(alignment: .topLeading) {
                if count > 0 {
                    let ty = h * CGFloat(1 - target / maxVal)
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: ty))
                        p.addLine(to: CGPoint(x: w, y: ty))
                    }
                    .stroke(Color.secondary.opacity(0.5),
                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                }

                // Line breaks at nil (no-data) days
                if count > 1 {
                    Path { p in
                        var inSegment = false
                        for (i, val) in points.enumerated() {
                            let x = w * CGFloat(i) / CGFloat(count - 1)
                            if let v = val {
                                let y = h * CGFloat(1 - v / maxVal)
                                if !inSegment { p.move(to: CGPoint(x: x, y: y)); inSegment = true }
                                else          { p.addLine(to: CGPoint(x: x, y: y)) }
                            } else {
                                inSegment = false
                            }
                        }
                    }
                    .stroke(ctCalories, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }

                if count > 0 {
                    ForEach(0..<count, id: \.self) { i in
                        let x = count > 1 ? w * CGFloat(i) / CGFloat(count - 1) : w / 2
                        if let v = points[i] {
                            let y = h * CGFloat(1 - v / maxVal)
                            Circle()
                                .fill(ctCalories)
                                .frame(width: 6, height: 6)
                                .position(x: x, y: y)
                        } else {
                            Text("–")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.secondary.opacity(0.4))
                                .position(x: x, y: h / 2)
                        }
                    }
                }

                if count > 0 {
                    ForEach(0..<count, id: \.self) { i in
                        let x = count > 1 ? w * CGFloat(i) / CGFloat(count - 1) : w / 2
                        if i < labels.count {
                            Text(labels[i])
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .position(x: x, y: h + 14)
                        }
                    }
                }
            }
        }
        .frame(height: height + 24)
        .padding(.bottom, 8)
    }
}

// MARK: - BalanceChart

private struct BalanceChart: View {
    let balances: [Double?]
    let labels: [String]
    let height: CGFloat

    private var maxAbs: Double {
        let vals = balances.compactMap { $0 }
        return (vals.map { abs($0) }.max() ?? 1) * 1.1
    }

    var body: some View {
        if balances.isEmpty {
            EmptyView()
        } else {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let count = balances.count
                let barW = (w / CGFloat(count)) * 0.6
                let midY = h / 2
                ZStack(alignment: .topLeading) {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: midY))
                        p.addLine(to: CGPoint(x: w, y: midY))
                    }
                    .stroke(Color.secondary.opacity(0.4), lineWidth: 1)
                    ForEach(0..<count, id: \.self) { i in
                        let slotW = w / CGFloat(count)
                        let centerX = slotW * CGFloat(i) + slotW / 2
                        let x = centerX - barW / 2

                        if let val = balances[i] {
                            let barH = midY * CGFloat(abs(val) / maxAbs)
                            let isDeficit = val < 0
                            Rectangle()
                                .fill(isDeficit ? ctProtein.opacity(0.85) : Color.red.opacity(0.7))
                                .frame(width: barW, height: max(barH, 2))
                                .position(
                                    x: x + barW / 2,
                                    y: isDeficit ? midY + barH / 2 : midY - barH / 2
                                )
                        } else {
                            // No-data day — thin dashed tick on the center line
                            Path { p in
                                p.move(to: CGPoint(x: centerX, y: midY - 6))
                                p.addLine(to: CGPoint(x: centerX, y: midY + 6))
                            }
                            .stroke(Color.secondary.opacity(0.3),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                        }

                        if i < labels.count {
                            Text(labels[i])
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .position(x: x + barW / 2, y: h + 14)
                        }
                    }
                }
            }
            .frame(height: height + 24)
            .padding(.bottom, 8)
        }
    }
}

// MARK: - WeightLineChart

private struct WeightLineChart: View {
    let logs: [WeightLog]
    let height: CGFloat

    private var minW: Double { (logs.map(\.weight).min() ?? 0) - 0.5 }
    private var maxW: Double { (logs.map(\.weight).max() ?? 100) + 0.5 }
    private var range: Double { max(maxW - minW, 0.5) }

    var body: some View {
        if logs.count < 2 {
            EmptyView()
        } else {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let count = logs.count
                ZStack {
                    Path { p in
                        for (i, log) in logs.enumerated() {
                            let x = w * CGFloat(i) / CGFloat(count - 1)
                            let y = h * CGFloat(1 - (log.weight - minW) / range)
                            if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                            else       { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(ctAccent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    ForEach(0..<count, id: \.self) { i in
                        let x = w * CGFloat(i) / CGFloat(count - 1)
                        let y = h * CGFloat(1 - (logs[i].weight - minW) / range)
                        Circle()
                            .fill(ctAccent)
                            .frame(width: 5, height: 5)
                            .position(x: x, y: y)
                    }
                }
            }
            .frame(height: height)
        }
    }
}

// MARK: - CorrelationRow

private struct CorrelationRow: View {
    let title: String
    let r: Double

    private var barColor: Color { r >= 0 ? .red : ctProtein }
    private var rText: String { String(format: "r: %.2f", r) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(rText)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(barColor)
                Text("(\(correlationLabel(r)))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.15))
                        .frame(height: 6)
                    Capsule()
                        .fill(barColor.opacity(0.8))
                        .frame(width: geo.size.width * CGFloat(abs(r)), height: 6)
                }
            }
            .frame(height: 6)
        }
    }
}

// MARK: - PeriodPicker

private struct PeriodPicker: View {
    @Binding var period: Int

    private let options = [(7, "7 дн"), (14, "14 дн"), (30, "30 дн")]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { days, label in
                Button {
                    period = days
                } label: {
                    Text(label)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(period == days ? ctAccent : Color.clear)
                        .foregroundStyle(period == days ? .white : .secondary)
                }
            }
        }
        .background(Color.secondary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - InsightsView

struct InsightsView: View {
    @State private var period: Int = 7
    @State private var dayStats: [DayStats] = []
    @State private var topProducts: [TopProduct] = []
    @State private var weightLogs: [WeightLog] = []
    @State private var profile: Profile?
    @State private var isLoading = false

    @AppStorage("deepseek_api_key") private var deepseekApiKey = ""
    @State private var aiInsight: String? = nil
    @State private var isAILoading = false
    @State private var aiError: String? = nil

    private let db = AppDatabase.shared

    // MARK: Computed stats

    private var daysWithData: Int { dayStats.filter { $0.calories > 0 }.count }
    // BMR-based target: apps that track activity explicitly use BMR as the resting base
    private var tdee: Double { profile?.bmr ?? 2000 }

    private var avgCalories: Double {
        guard daysWithData > 0 else { return 0 }
        return dayStats.filter { $0.calories > 0 }.reduce(0) { $0 + $1.calories } / Double(daysWithData)
    }

    private var avgBalance: Double {
        guard daysWithData > 0 else { return 0 }
        return dayStats.filter { $0.calories > 0 }.reduce(0) { $0 + $1.balance } / Double(daysWithData)
    }

    private var goalDays: Int { dayStats.filter { $0.calories > 0 && $0.calories <= tdee }.count }

    private var goalFraction: Double {
        guard daysWithData > 0 else { return 0 }
        return Double(goalDays) / Double(daysWithData)
    }

    private var weightForecast30: Double {
        (avgBalance / 7700) * 30
    }

    private var caloriesPoints: [Double?] { dayStats.map { $0.calories > 0 ? $0.calories : nil } }
    private var balancePoints: [Double?] { dayStats.map { $0.calories > 0 ? $0.balance : nil } }

    private var axisLabels: [String] {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "ru_RU")
        switch period {
        case 7:
            fmt.dateFormat = "EE"
        default:
            fmt.dateFormat = "d"
        }
        let step = period <= 7 ? 1 : period <= 14 ? 2 : 5
        return dayStats.enumerated().map { i, stat in
            i % step == 0 ? fmt.string(from: stat.date) : ""
        }
    }

    private var corWeightCalories: CorrelationResult? {
        let paired: [(Double, Double)] = dayStats.compactMap { d in
            guard d.calories > 0, let w = d.weight else { return nil }
            return (w, d.calories)
        }
        guard paired.count >= 4 else { return nil }
        guard let r = pearsonR(paired.map(\.0), paired.map(\.1)) else { return nil }
        return CorrelationResult(r: r, label: correlationLabel(r))
    }

    private var corActivityBalance: CorrelationResult? {
        let paired: [(Double, Double)] = dayStats.compactMap { d in
            guard d.calories > 0 else { return nil }
            return (d.activity, d.balance)
        }
        guard paired.count >= 4 else { return nil }
        guard let r = pearsonR(paired.map(\.0), paired.map(\.1)) else { return nil }
        return CorrelationResult(r: r, label: correlationLabel(r))
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(spacing: CT.Spacing.md) {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    performanceSummaryCard
                        .padding(.horizontal, CT.Spacing.md)
                        .padding(.top, CT.Spacing.sm)

                    PeriodPicker(period: $period)
                        .padding(.horizontal, CT.Spacing.md)

                    caloriesChartSection
                    balanceChartSection
                    weightChartSection
                    topProductsSection
                    correlationsSection
                    aiInsightCard
                }
            }
            .padding(.vertical, CT.Spacing.sm)
        }
        .navigationTitle("Аналитика")
        .task(id: period) { await loadData() }
    }

    // MARK: - Performance summary card (hero)

    @ViewBuilder
    private var performanceSummaryCard: some View {
        let balanceColor: Color = avgBalance < -50 ? Color.ctDeficit : avgBalance > 50 ? Color.ctSurplus : .white
        let forecastColor: Color = weightForecast30 < 0 ? Color.ctDeficit : weightForecast30 > 0 ? Color.ctSurplus : .white
        let isDeficitState = avgBalance < -50

        VStack(alignment: .leading, spacing: CT.Spacing.md) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Performance")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("за \(period) дней")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                // Deficit/surplus badge
                if avgBalance < -50 || avgBalance > 50 {
                    Text(isDeficitState ? "Дефицит" : "Профицит")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, CT.Spacing.sm)
                        .padding(.vertical, CT.Spacing.xs)
                        .background(isDeficitState ? Color.ctDeficit.opacity(0.3) : Color.ctSurplus.opacity(0.3))
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(isDeficitState ? Color.ctDeficit.opacity(0.6) : Color.ctSurplus.opacity(0.6), lineWidth: 0.5))
                }
            }

            // Big calories number
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Int(avgCalories))")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text("ср. ккал · день")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }

            // 3 mini metrics
            HStack(spacing: 0) {
                PerformanceMetric(
                    value: "\(avgBalance >= 0 ? "+" : "")\(Int(avgBalance))",
                    label: "ср. баланс",
                    color: balanceColor
                )
                Divider()
                    .frame(height: 32)
                    .opacity(0.3)
                PerformanceMetric(
                    value: "\(Int(goalFraction * 100))%",
                    label: "в цели",
                    color: goalFraction >= 0.7 ? Color.ctDeficit : Color.ctFat
                )
                Divider()
                    .frame(height: 32)
                    .opacity(0.3)
                PerformanceMetric(
                    value: "\(weightForecast30 >= 0 ? "+" : "")\(String(format: "%.1f", weightForecast30)) кг",
                    label: "прогноз 30д",
                    color: forecastColor
                )
            }
        }
        .padding(CT.Spacing.lg)
        .ctHeroCard()
    }

    // MARK: - Chart sections

    @ViewBuilder
    private var caloriesChartSection: some View {
        if !dayStats.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Калории по дням")
                        .font(.headline)
                    Spacer()
                    HStack(spacing: 6) {
                        Circle().fill(ctCalories).frame(width: 8, height: 8)
                        Text("факт").font(.caption2).foregroundStyle(.secondary)
                        Rectangle()
                            .fill(Color.secondary.opacity(0.5))
                            .frame(width: 14, height: 2)
                        Text("цель").font(.caption2).foregroundStyle(.secondary)
                    }
                }

                LineChart(
                    points: caloriesPoints,
                    target: tdee,
                    labels: axisLabels,
                    height: 160
                )
            }
            .padding()
            .ctCard()
            .padding(.horizontal, CT.Spacing.md)
        }
    }

    @ViewBuilder
    private var balanceChartSection: some View {
        if !dayStats.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Баланс по дням")
                        .font(.headline)
                    Spacer()
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(ctProtein.opacity(0.85)).frame(width: 10, height: 10)
                        Text("дефицит").font(.caption2).foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 2).fill(Color.red.opacity(0.7)).frame(width: 10, height: 10)
                        Text("профицит").font(.caption2).foregroundStyle(.secondary)
                    }
                }

                BalanceChart(
                    balances: balancePoints,
                    labels: axisLabels,
                    height: 100
                )
            }
            .padding()
            .ctCard()
            .padding(.horizontal, CT.Spacing.md)
        }
    }

    @ViewBuilder
    private var weightChartSection: some View {
        if weightLogs.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Динамика веса")
                        .font(.headline)
                    Spacer()
                    let diff = weightLogs.last!.weight - weightLogs.first!.weight
                    Text("\(diff >= 0 ? "+" : "")\(String(format: "%.1f", diff)) кг")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(diff <= 0 ? ctAccent : .red)
                }

                WeightLineChart(logs: weightLogs, height: 140)

                HStack {
                    Text(weightLogs.first!.loggedAt, format: .dateTime.day().month())
                    Spacer()
                    Text(weightLogs.last!.loggedAt, format: .dateTime.day().month())
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding()
            .ctCard()
            .padding(.horizontal, CT.Spacing.md)
        }
    }

    @ViewBuilder
    private var topProductsSection: some View {
        if !topProducts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Топ продуктов")
                    .font(.headline)

                ForEach(topProducts) { product in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(product.name)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Text("\(Int(product.calories)) ккал")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("(\(Int(product.fraction * 100))%)")
                                .font(.caption)
                                .foregroundStyle(ctAccent)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.secondary.opacity(0.15))
                                    .frame(height: 5)
                                Capsule()
                                    .fill(ctAccent.opacity(0.8))
                                    .frame(width: geo.size.width * CGFloat(product.fraction), height: 5)
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
            .padding()
            .ctCard()
            .padding(.horizontal, CT.Spacing.md)
        }
    }

    @ViewBuilder
    private var correlationsSection: some View {
        if daysWithData >= 7 {
            let hasAny = corWeightCalories != nil || corActivityBalance != nil
            if hasAny {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Корреляции")
                            .font(.headline)
                        Text("r: −1 (сильная обратная) … +1 (сильная прямая)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if let c = corWeightCalories {
                        CorrelationRow(title: "Вес ↔ Калории", r: c.r)
                    }
                    if let c = corActivityBalance {
                        CorrelationRow(title: "Активность ↔ Баланс", r: c.r)
                    }
                }
                .padding()
                .ctCard()
                .padding(.horizontal, CT.Spacing.md)
            }
        }
    }

    // MARK: - AI insight card

    @ViewBuilder
    private var aiInsightCard: some View {
        VStack(spacing: CT.Spacing.sm) {
            if let insight = aiInsight {
                VStack(alignment: .leading, spacing: CT.Spacing.sm) {
                    HStack {
                        Text("✦ AI Инсайт")
                            .font(.headline.weight(.bold))
                        Spacer()
                        Button {
                            aiInsight = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(insight)
                        .font(.body)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: CT.Corner.card))
                .overlay(
                    RoundedRectangle(cornerRadius: CT.Corner.card)
                        .fill(
                            LinearGradient(
                                colors: [Color.ctAccent.opacity(0.3), Color.ctCarbs.opacity(0.3)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .allowsHitTesting(false)
                )
                .padding(.horizontal, CT.Spacing.md)
            }

            if let error = aiError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, CT.Spacing.md)
            }

            Button {
                Task { await generateAIInsight() }
            } label: {
                HStack(spacing: CT.Spacing.sm) {
                    if isAILoading {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.85)
                        Text("AI анализирует...")
                    } else {
                        Image(systemName: "sparkles")
                        Text("Сгенерировать AI инсайт")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .font(.subheadline.weight(.semibold))
            }
            .disabled(isAILoading)
            .ctHeroCard()
            .padding(.horizontal, CT.Spacing.md)
        }
        .padding(.bottom, CT.Spacing.sm)
    }

    // MARK: Data loading

    private func loadData() async {
        isLoading = true
        defer { isLoading = false }

        let today = Calendar.current.startOfDay(for: Date())
        let cal = Calendar.current

        do {
            let (meals, activities, wLogs, p) = try await db.pool.read { db -> ([Meal], [Activity], [WeightLog], Profile?) in
                let start = cal.date(byAdding: .day, value: -(period - 1), to: today)!
                let meals      = try Meal.filter(Column("eatenAt") >= start).fetchAll(db)
                let activities = try Activity.filter(Column("performedAt") >= start).fetchAll(db)
                let wLogs      = try WeightLog.filter(Column("loggedAt") >= start).order(Column("loggedAt")).fetchAll(db)
                let prof       = try Profile.fetchOne(db)
                return (meals, activities, wLogs, prof)
            }

            let bmrBase = p?.bmr ?? p?.tdee ?? 2000
            let goalFactor: Double
            switch p?.goal {
            case "cut":  goalFactor = 0.85
            case "bulk": goalFactor = 1.15
            default:     goalFactor = 1.0
            }

            var stats: [DayStats] = []
            for offset in (0..<period).reversed() {
                let day = cal.date(byAdding: .day, value: -offset, to: today)!
                let dayStart = cal.startOfDay(for: day)
                let dayEnd   = cal.date(byAdding: .day, value: 1, to: dayStart)!

                let dayCals = meals
                    .filter { $0.eatenAt >= dayStart && $0.eatenAt < dayEnd }
                    .reduce(0) { $0 + $1.calories }

                let dayActivity = activities
                    .filter { $0.performedAt >= dayStart && $0.performedAt < dayEnd }
                    .reduce(0) { $0 + $1.caloriesBurned }

                let dayWeight = wLogs.first(where: { cal.startOfDay(for: $0.loggedAt) == dayStart })?.weight
                let dayTarget = (bmrBase + dayActivity) * goalFactor

                stats.append(DayStats(
                    date: dayStart,
                    calories: dayCals,
                    activity: dayActivity,
                    balance: dayCals - dayTarget,
                    weight: dayWeight
                ))
            }

            let totalCals = meals.reduce(0) { $0 + $1.calories }
            let grouped = Dictionary(grouping: meals, by: \.productName)
            let sorted = grouped
                .map { name, list -> TopProduct in
                    let sum = list.reduce(0) { $0 + $1.calories }
                    return TopProduct(name: name, calories: sum, fraction: totalCals > 0 ? sum / totalCals : 0)
                }
                .sorted { $0.calories > $1.calories }
                .prefix(5)

            await MainActor.run {
                self.dayStats    = stats
                self.topProducts = Array(sorted)
                self.weightLogs  = wLogs
                self.profile     = p
                self.aiInsight   = nil
                self.aiError     = nil
            }
        } catch {
            print("InsightsView loadData error: \(error)")
        }
    }

    // MARK: AI insight

    private func generateAIInsight() async {
        guard !deepseekApiKey.trimmingCharacters(in: .whitespaces).isEmpty else {
            aiError = "Укажите API ключ в Настройках"
            return
        }

        isAILoading = true
        aiError     = nil

        defer { isAILoading = false }

        let statsText = """
        Период: \(period) дней
        Дней с данными: \(daysWithData)
        Средние калории/день: \(Int(avgCalories)) ккал
        Цель (TDEE): \(Int(tdee)) ккал
        Средний баланс/день: \(Int(avgBalance)) ккал
        Цель достигнута: \(Int(goalFraction * 100))% дней (\(goalDays) из \(daysWithData))
        Прогноз через 30 дней: \(String(format: "%.1f", weightForecast30)) кг
        Топ-5 продуктов: \(topProducts.map { "\($0.name) (\(Int($0.calories)) ккал)" }.joined(separator: ", "))
        """

        let body: [String: Any] = [
            "model": "deepseek-chat",
            "messages": [
                [
                    "role": "system",
                    "content": "Ты персональный нутрициолог. Анализируй данные трекера калорий. Отвечай кратко и по делу на русском. Дай: 📊 Итог, ✅ Что хорошо, ⚠️ Что улучшить, 🎯 Главный совет на следующий период."
                ],
                [
                    "role": "user",
                    "content": statsText
                ]
            ],
            "max_tokens": 800
        ]

        do {
            guard let url = URL(string: "https://api.deepseek.com/v1/chat/completions") else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(deepseekApiKey)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await URLSession.shared.data(for: request)

            guard let http = response as? HTTPURLResponse else {
                await MainActor.run { aiError = "Нет ответа от сервера" }
                return
            }
            guard http.statusCode == 200 else {
                let msg = String(data: data, encoding: .utf8) ?? "неизвестная ошибка"
                await MainActor.run { aiError = "Ошибка API (\(http.statusCode)): \(msg.prefix(200))" }
                return
            }

            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let first = choices.first,
               let message = first["message"] as? [String: Any],
               let content = message["content"] as? String {
                await MainActor.run { aiInsight = content.trimmingCharacters(in: .whitespacesAndNewlines) }
            } else {
                await MainActor.run { aiError = "Не удалось разобрать ответ API" }
            }
        } catch {
            await MainActor.run { aiError = "Ошибка запроса: \(error.localizedDescription)" }
        }
    }
}

// MARK: - PerformanceMetric

private struct PerformanceMetric: View {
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
