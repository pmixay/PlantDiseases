import SwiftUI

/// The jobs of one day: open work with a "done" button, finished work, treatment steps.
/// `today` is true when the day is today or earlier, which is when work can be marked done.
struct CareTasks: View {
  @EnvironmentObject var s: Store
  let day: CareDay
  let today: Bool
  var body: some View {
    ForEach(day.jobs) { job in CareJobRow(job: job, canComplete: today) }
    ForEach(day.checks.indices, id: \.self) { i in
      let item = day.checks[i]
      VStack(alignment: .leading, spacing: 4) {
        Text(item.plant.name).font(.caption.bold())
        TreatmentRow(plantID: item.plant.id, step: item.step)
      }
    }
    ForEach(day.finished) { item in
      Label {
        VStack(alignment: .leading, spacing: 2) {
          Text(item.title).strikethrough()
          Text(item.plant.name).font(.caption.bold())
        }
      } icon: {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(leaf)
      }
    }
  }
}

struct CareJobRow: View {
  @EnvironmentObject var s: Store
  let job: CareDay.Job
  let canComplete: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: ReminderPresets.symbol(iconKey: job.type, type: job.type))
        .foregroundStyle(job.overdue ? danger : leaf).frame(width: 28)
      VStack(alignment: .leading, spacing: 2) {
        Text(job.plant.name).bold()
        Text(job.title)
        if job.overdue {
          Chip(text: s.t("Overdue", "Просрочено"), tint: danger)
        }
      }
      Spacer()
      if canComplete {
        Button(label) { complete() }.glassButton()
      }
    }.accessibilityElement(children: .combine)
  }

  var label: String {
    switch job.item {
    case ReminderPresets.watering: return s.t("Watered", "Полито")
    case ReminderPresets.fertilize: return s.t("Fed", "Подкормлено")
    default: return s.t("Done", "Готово")
    }
  }

  func complete() {
    if s.update({ $0.complete(job: job.item, of: job.plant.id) }) { s.scheduleCare(job.plant.id) }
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

  func care(_ d: Date) -> CareDay {
    CareDay(s.garden, date: d, calendar: calendar, russian: s.russian)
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
    case .overdue: return danger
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
      let state = care(d).state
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

  var grid: some View {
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
          Text(calendar.shortStandaloneWeekdaySymbols[(i + 1) % 7]).font(.caption.bold())
        }
        ForEach(dates, id: \.self) { d in cell(d) }
      }
      HStack {
        ForEach([CareDay.State.overdue, .pending, .done], id: \.self) { state in
          Circle().fill(color(state)).frame(width: 8, height: 8)
          Text(title(state)).font(.caption.bold())
        }
      }
    }.buttonStyle(.plain).padding(.vertical, 6)
  }

  var body: some View {
    let day = care(date)
    let canComplete = calendar.startOfDay(for: date) <= calendar.startOfDay(for: Date())
    List {
      grid
      Section {
        if day.state == .empty && day.finished.isEmpty {
          Text(s.t("Nothing planned for this day.", "На этот день ничего не запланировано."))
        }
        CareTasks(day: day, today: canComplete)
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
