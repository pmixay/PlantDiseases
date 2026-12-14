import SwiftUI

/// The lunar calendar of one plant, on its detail screen only. Today's phase is always
/// shown; the month grid, the day advice and the upcoming days need Plus. A guest or a Free
/// member sees them blurred under a glass note with a way to the plans.
struct PlantLunar: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let plant: Plant
  @State private var showPlans = false

  var unlocked: Bool { session.tier >= .plus }
  var category: PlantCategory { plant.category }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionHeader(
        title: s.t("Lunar calendar", "Лунный календарь"),
        caption: s.t(
          "Favourable and unfavourable days by moon phase.",
          "Благоприятные и неблагоприятные дни по фазам луны."))
      Text(s.t("Tailored for: ", "Подобрано для: ") + category.name(ru: s.russian))
        .font(.caption.bold())
      LunarToday(category: category)
      LunarFull(category: category)
        .blur(radius: unlocked ? 0 : 8)
        .allowsHitTesting(unlocked).accessibilityHidden(!unlocked)
        .overlay { if !unlocked { lock } }
    }
    .card()
    .sheet(isPresented: $showPlans) {
      NavigationStack { PlansView() }.signInGate()
    }
  }

  var lock: some View {
    VStack(spacing: 10) {
      Image(systemName: "lock.fill").font(.title2).foregroundStyle(leaf)
      Text(s.t("Unlock the full month", "Откройте календарь на месяц")).font(.headline)
      Text(
        s.t(
          "Today stays visible. Plus and Pro add the month grid, tailored tasks and upcoming favourable days.",
          "Сегодняшний день остаётся доступен. В Plus и Pro есть сетка месяца, персональные задачи и ближайшие благоприятные дни."
        )
      ).multilineTextAlignment(.center)
      Button(s.t("See plans", "Смотреть тарифы")) { showPlans = true }.glassButton(prominent: true)
    }.padding(Metrics.gap).glass().padding(Metrics.gap)
  }
}

extension LunarCalendar.Phase {
  var symbol: String {
    switch self {
    case .new: return "moonphase.new.moon"
    case .waxingCrescent: return "moonphase.waxing.crescent"
    case .firstQuarter: return "moonphase.first.quarter"
    case .waxingGibbous: return "moonphase.waxing.gibbous"
    case .full: return "moonphase.full.moon"
    case .waningGibbous: return "moonphase.waning.gibbous"
    case .lastQuarter: return "moonphase.last.quarter"
    case .waningCrescent: return "moonphase.waning.crescent"
    }
  }
}

extension LunarCalendar.Rating {
  var tint: Color {
    switch self {
    case .good: return leaf
    case .neutral: return .orange
    case .bad: return danger
    }
  }
}

func civilToday() -> CivilDate { CivilDate(Date(), calendar: .current) }

/// The phase, sign, rating and tasks of one day.
struct LunarDayPanel: View {
  @EnvironmentObject var s: Store
  let info: LunarCalendar.DayInfo
  var title: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        Image(systemName: info.phase.symbol).font(.largeTitle).foregroundStyle(leaf)
        VStack(alignment: .leading, spacing: 2) {
          if let title { Text(title).font(.caption.bold()) }
          Text(info.phase.name(ru: s.russian)).font(.headline)
          Text(
            info.zodiac.name(ru: s.russian) + ", " + "\(Int((info.illumination * 100).rounded()))%")
        }
        Spacer()
        Chip(text: info.rating.day(ru: s.russian), tint: info.rating.tint)
      }
      tasks(s.t("The day is good for:", "День благоприятен для:"), info.favourable)
      tasks(s.t("Better to postpone:", "Лучше отложить:"), info.avoid)
    }
  }

  @ViewBuilder func tasks(_ title: String, _ list: [LunarCalendar.Task]) -> some View {
    if !list.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.caption.bold())
        HStack(spacing: 6) {
          ForEach(list, id: \.self) { task in
            Chip(text: task.name(ru: s.russian), icon: task.symbol)
          }
        }
      }
    }
  }
}

struct LunarToday: View {
  @EnvironmentObject var s: Store
  let category: PlantCategory
  var body: some View {
    let today = civilToday()
    if LunarCalendar.isInRange(today) {
      let name = Date().formatted(.dateTime.day().month(.wide).locale(Locale(identifier: s.locale)))
      LunarDayPanel(
        info: LunarCalendar.dayInfo(today, category: category),
        title: s.t("Today, \(name)", "Сегодня, \(name)"))
    }
  }
}

/// The month grid, the picked day and the upcoming favourable days.
struct LunarFull: View {
  @EnvironmentObject var s: Store
  let category: PlantCategory
  @State private var month = LunarCalendar.clamp(YearMonth(civilToday()))
  @State private var picked = LunarCalendar.clamp(civilToday())

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      header
      grid
      legend
      LunarDayPanel(info: LunarCalendar.dayInfo(picked, category: category))
      upcoming
    }
  }

  var header: some View {
    HStack {
      step(-1)
      Spacer()
      Text(month.firstDay.start(in: .current), format: .dateTime.month(.wide).year()).font(.headline)
      Spacer()
      step(1)
    }
  }

  func step(_ n: Int) -> some View {
    let target = month.plusMonths(n)
    return Button {
      month = target
      if YearMonth(picked) != target { picked = target.firstDay }
    } label: {
      Image(systemName: n < 0 ? "chevron.left" : "chevron.right").frame(width: 40, height: 44)
    }
    .buttonStyle(.plain).disabled(LunarCalendar.clamp(target) != target)
    .accessibilityLabel(
      n < 0 ? s.t("Previous month", "Предыдущий месяц") : s.t("Next month", "Следующий месяц"))
  }

  var grid: some View {
    let days = LunarCalendar.month(year: month.year, month: month.month, category: category)
    let offset = month.firstDay.weekday - 1
    return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6) {
      ForEach(0..<7, id: \.self) { i in
        Text(Calendar.current.shortStandaloneWeekdaySymbols[(i + 1) % 7]).font(.caption.bold())
      }
      ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 40) }
      ForEach(days, id: \.date) { info in cell(info) }
    }
  }

  func cell(_ info: LunarCalendar.DayInfo) -> some View {
    let selected = info.date == picked
    return Button {
      picked = info.date
    } label: {
      VStack(spacing: 0) {
        Text("\(info.date.day)").font(.callout.monospacedDigit())
        Image(systemName: info.phase.symbol).font(.caption2).foregroundStyle(leaf)
      }
      .frame(maxWidth: .infinity, minHeight: 40)
      .background(info.rating.tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? leaf : .clear, lineWidth: 2))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(info.date.day), " + info.phase.name(ru: s.russian))
    .accessibilityValue(info.rating.day(ru: s.russian))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  var legend: some View {
    HStack(spacing: 12) {
      ForEach([LunarCalendar.Rating.good, .neutral, .bad], id: \.self) { rating in
        HStack(spacing: 4) {
          Circle().fill(rating.tint).frame(width: 8, height: 8)
          Text(rating.legend(ru: s.russian)).font(.caption.bold())
        }
      }
    }
  }

  @ViewBuilder var upcoming: some View {
    let list = LunarCalendar.upcomingFavourable(from: civilToday(), category: category)
    if !list.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        Text(s.t("Upcoming favourable days", "Ближайшие благоприятные дни")).font(.headline)
        ForEach(list, id: \.date) { info in
          HStack {
            Image(systemName: info.phase.symbol).foregroundStyle(leaf)
            Text(info.date.start(in: .current), format: .dateTime.weekday(.wide).day().month(.wide))
            Spacer()
            Text(info.favourable.map { $0.name(ru: s.russian) }.joined(separator: ", "))
              .font(.caption.bold()).multilineTextAlignment(.trailing)
          }
        }
      }
    }
  }
}
