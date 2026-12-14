import SwiftUI

struct CareTasks: View {
  @EnvironmentObject var s: Store
  let day: CareDay
  let today: Bool
  var body: some View {
    ForEach(day.watering) { plant in
      HStack {
        Label(plant.name, systemImage: "drop")
        Spacer()
        if today {
          Button(s.t("Watered", "Полито")) {
            if s.update({ g in
              if let i = g.plants.firstIndex(where: { $0.id == plant.id }) {
                g.plants[i].lastWatered = Date()
              }
            }) {
              s.scheduleWatering(plant.id)
            }
          }
        } else {
          Text(s.t("Watering", "Полив"))
        }
      }
    }
    ForEach(day.checks.indices, id: \.self) { i in
      let item = day.checks[i]
      VStack(alignment: .leading) {
        Text(item.plant.name).font(.caption).foregroundStyle(.secondary)
        TreatmentRow(plantID: item.plant.id, step: item.step)
      }
    }
  }
}

struct CalendarView: View {
  @EnvironmentObject var s: Store
  @Environment(\.locale) var locale
  @State private var date = Date()
  var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.locale = locale
    c.firstWeekday = 2
    return c
  }
  var first: Date { calendar.dateInterval(of: .month, for: date)?.start ?? date }
  var dates: [Date] {
    let offset = (calendar.component(.weekday, from: first) + 5) % 7
    let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 31
    return (-offset..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
  }

  func monthButton(_ n: Int) -> some View {
    Button {
      if let next = calendar.date(byAdding: .month, value: n, to: date) { date = next }
    } label: {
      Image(systemName: n < 0 ? "chevron.left" : "chevron.right").frame(width: 40, height: 44)
    }.accessibilityLabel(
      n < 0 ? s.t("Previous month", "Предыдущий месяц") : s.t("Next month", "Следующий месяц"))
  }

  func color(_ state: CareDay.State) -> Color {
    switch state {
    case .empty: return .clear
    case .overdue: return .red
    case .pending: return .orange
    case .done: return leaf
    }
  }

  func title(_ state: CareDay.State) -> String {
    switch state {
    case .empty: return s.t("No tasks", "Нет задач")
    case .overdue: return s.t("Overdue", "Просрочено")
    case .pending: return s.t("Has tasks", "Есть задачи")
    case .done: return s.t("Done", "Готово")
    }
  }

  @ViewBuilder func cell(_ d: Date) -> some View {
    if d < first {
      Color.clear.frame(height: 38)
    } else {
      let state = CareDay(s.garden, date: d, calendar: calendar).state
      let selected = calendar.isDate(d, inSameDayAs: date)
      Button {
        date = d
      } label: {
        Text(String(calendar.component(.day, from: d))).font(.body.monospacedDigit())
          .frame(maxWidth: .infinity, minHeight: 38)
          .background(color(state).opacity(0.26), in: Circle())
          .overlay(Circle().strokeBorder(selected ? leaf : .clear, lineWidth: 2))
      }.accessibilityLabel(Text(d, style: .date)).accessibilityValue(title(state))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
  }

  var body: some View {
    let day = CareDay(s.garden, date: date, calendar: calendar)
    List {
      VStack(spacing: 10) {
        HStack {
          monthButton(-1)
          Spacer()
          Text(date, format: .dateTime.month(.wide).year()).font(.headline)
          Spacer()
          monthButton(1)
        }
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6
        ) {
          ForEach(0..<7, id: \.self) { i in
            Text(calendar.shortStandaloneWeekdaySymbols[(i + 1) % 7]).font(.caption)
          }
          ForEach(dates, id: \.self) { d in cell(d) }
        }
        HStack {
          ForEach([CareDay.State.overdue, .pending, .done], id: \.self) { state in
            Circle().fill(color(state)).frame(width: 8, height: 8)
            Text(title(state)).font(.caption)
          }
        }
      }.buttonStyle(.plain).padding(.vertical, 6)
      Section {
        if day.state == .empty { Text(title(.empty)).foregroundStyle(.secondary) }
        CareTasks(day: day, today: calendar.isDateInToday(date))
      } header: {
        Text(date, style: .date)
      }
    }.navigationTitle(s.t("Care calendar", "Календарь ухода")).navigationBarTitleDisplayMode(
      .inline
    )
    .toolbar {
      Button(s.t("Today", "Сегодня")) { date = Date() }
    }
  }
}
