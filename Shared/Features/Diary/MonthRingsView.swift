#if os(iOS)
import SwiftUI
import GRDB

struct MonthRingsView: View {
    @Binding var selectedDate: Date
    let targetCalories: Double
    let targetProtein: Double
    let targetFat: Double
    let refreshToken: UUID

    @State private var monthData: [Date: DayStats] = [:]
    @State private var displayMonth: Date = Calendar.current.ctStartOfMonth(for: Date())
    @State private var isExpanded = false

    private let db = AppDatabase.shared
    private let cal = Calendar.current

    struct DayStats {
        var cal: Double = 0
        var prot: Double = 0
        var fat: Double = 0
        var hasData: Bool = false
    }

    // MARK: - Computed

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "LLLL yyyy"
        return f
    }()

    private var monthTitle: String {
        Self.monthFormatter.string(from: displayMonth).capitalized
    }

    private var isCurrentMonth: Bool {
        cal.isDate(displayMonth, equalTo: cal.ctStartOfMonth(for: Date()), toGranularity: .month)
    }

    /// Все недели текущего отображаемого месяца (7 колонок, nil = пустая ячейка).
    private var weeks: [[Date?]] {
        guard let range = cal.range(of: .day, in: .month, for: displayMonth),
              let first = cal.date(from: cal.dateComponents([.year, .month], from: displayMonth))
        else { return [] }

        let weekday = cal.component(.weekday, from: first)
        let offset = (weekday + 5) % 7  // Mon=0 … Sun=6

        var days: [Date?] = Array(repeating: nil, count: offset)
        for day in range {
            days.append(cal.date(byAdding: .day, value: day - 1, to: first))
        }
        while days.count % 7 != 0 { days.append(nil) }
        return stride(from: 0, to: days.count, by: 7).map {
            Array(days[$0..<min($0 + 7, days.count)])
        }
    }

    /// Индекс строки, содержащей выбранную дату.
    private var selectedWeekIndex: Int {
        for (i, week) in weeks.enumerated() {
            if week.contains(where: { d in d.map { cal.isDate($0, inSameDayAs: selectedDate) } ?? false }) {
                return i
            }
        }
        return 0
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: CT.Spacing.sm) {
            monthHeader
            weekdayHeaders
            weeksGrid
            chevronButton
        }
        .padding(CT.Spacing.md)
        .ctCard()
        .task(id: displayMonth) { await loadMonth() }
        .onChange(of: refreshToken) { _, _ in Task { await loadMonth() } }
        .onChange(of: selectedDate) { _, new in
            let newMonth = cal.ctStartOfMonth(for: new)
            if newMonth != displayMonth {
                displayMonth = newMonth
            }
        }
    }

    // MARK: - Subviews

    private var monthHeader: some View {
        HStack {
            // Стрелки навигации — только в раскрытом режиме
            if isExpanded {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        displayMonth = cal.date(byAdding: .month, value: -1, to: displayMonth) ?? displayMonth
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Text(monthTitle)
                .font(.system(size: 13, weight: .semibold))
                .animation(.none, value: isExpanded)

            Spacer()

            if isExpanded {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        displayMonth = cal.date(byAdding: .month, value: 1, to: displayMonth) ?? displayMonth
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isCurrentMonth ? .clear : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(isCurrentMonth)
            }
        }
        .padding(.horizontal, 2)
    }

    private var weekdayHeaders: some View {
        HStack(spacing: 0) {
            ForEach(["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"], id: \.self) { d in
                Text(d)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var weeksGrid: some View {
        VStack(spacing: 0) {
            ForEach(0..<weeks.count, id: \.self) { weekIdx in
                let isVisible = isExpanded || weekIdx == selectedWeekIndex
                if isVisible {
                    weekRow(for: weekIdx)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: isExpanded)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: selectedWeekIndex)
    }

    private func weekRow(for weekIdx: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { dayIdx in
                if let date = weeks[weekIdx][dayIdx] {
                    let key = cal.startOfDay(for: date)
                    let stats = monthData[key] ?? DayStats()
                    let isFuture = date > Date()

                    DayRingCell(
                        day: cal.component(.day, from: date),
                        isToday: cal.isDateInToday(date),
                        isSelected: cal.isDate(date, inSameDayAs: selectedDate),
                        isFuture: isFuture,
                        hasData: stats.hasData,
                        calFraction: targetCalories > 0 ? min(stats.cal / targetCalories, 1) : 0,
                        protFraction: targetProtein > 0 ? min(stats.prot / targetProtein, 1) : 0,
                        fatFraction: targetFat > 0 ? min(stats.fat / targetFat, 1) : 0
                    ) {
                        if !isFuture { selectedDate = date }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                }
            }
        }
    }

    private var chevronButton: some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                isExpanded.toggle()
            }
        } label: {
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }

    // MARK: - Data

    private func loadMonth() async {
        let start = displayMonth
        guard let end = cal.date(byAdding: .month, value: 1, to: start) else { return }
        let meals = (try? await db.pool.read { db in
            try Meal.filter(Column("eatenAt") >= start && Column("eatenAt") < end).fetchAll(db)
        }) ?? []

        var data: [Date: DayStats] = [:]
        for meal in meals {
            let key = cal.startOfDay(for: meal.eatenAt)
            data[key, default: DayStats()].cal += meal.calories
            data[key, default: DayStats()].prot += meal.protein
            data[key, default: DayStats()].fat += meal.fat
            data[key, default: DayStats()].hasData = true
        }
        monthData = data
    }
}

// MARK: - DayRingCell

private struct DayRingCell: View {
    let day: Int
    let isToday: Bool
    let isSelected: Bool
    let isFuture: Bool
    let hasData: Bool
    let calFraction: Double
    let protFraction: Double
    let fatFraction: Double
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .stroke(Color.ctCalories.opacity(0.15), lineWidth: 3)
                        .frame(width: 32, height: 32)
                    Circle()
                        .stroke(Color.ctProtein.opacity(0.15), lineWidth: 2.5)
                        .frame(width: 23, height: 23)
                    Circle()
                        .stroke(Color.ctFat.opacity(0.15), lineWidth: 2)
                        .frame(width: 14, height: 14)

                    if !isFuture && hasData {
                        Circle()
                            .trim(from: 0, to: calFraction)
                            .stroke(Color.ctCalories, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .frame(width: 32, height: 32)
                            .rotationEffect(.degrees(-90))
                        Circle()
                            .trim(from: 0, to: protFraction)
                            .stroke(Color.ctProtein, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .frame(width: 23, height: 23)
                            .rotationEffect(.degrees(-90))
                        Circle()
                            .trim(from: 0, to: fatFraction)
                            .stroke(Color.ctFat, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .frame(width: 14, height: 14)
                            .rotationEffect(.degrees(-90))
                    }
                }
                .opacity(isFuture ? 0.25 : 1)

                ZStack {
                    if isToday {
                        Circle()
                            .fill(Color.ctAccent)
                            .frame(width: 16, height: 16)
                    } else if isSelected {
                        Circle()
                            .strokeBorder(Color.ctAccent, lineWidth: 1)
                            .frame(width: 16, height: 16)
                    }
                    Text("\(day)")
                        .font(.system(size: 9, weight: isToday || isSelected ? .bold : .regular))
                        .foregroundStyle(isToday ? .white : isSelected ? Color.ctAccent : .secondary)
                }
            }
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }
}

// MARK: - Calendar extension

extension Calendar {
    func ctStartOfMonth(for date: Date) -> Date {
        let comps = dateComponents([.year, .month], from: date)
        return self.date(from: comps) ?? date
    }
}
#endif
