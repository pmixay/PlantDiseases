import SwiftUI

// The care parts of the plant detail screen: the schedule, advice for the species, the
// feeding guide, and the treatment plan with its checkpoints.

struct TreatmentRow: View {
  @EnvironmentObject var s: Store
  let plantID: UUID
  let step: Treatment.Step
  var body: some View {
    let state = s.garden.plant(plantID)?.treatment?.state(of: step) ?? .due
    Button {
      s.update { $0.toggle(step, for: plantID) }
    } label: {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
          .font(.title3).foregroundStyle(state == .overdue ? danger : leaf)
        VStack(alignment: .leading, spacing: 4) {
          Text(step.text).strikethrough(step.done).multilineTextAlignment(.leading)
          HStack(spacing: 8) {
            Text(step.date, style: .date).font(.caption.bold())
            if state == .overdue { Chip(text: s.t("Overdue", "Просрочено"), tint: danger) }
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.primary)
    }
    .buttonStyle(.plain)
    .accessibilityValue(step.done ? s.t("Done", "Выполнено") : s.t("Pending", "Ожидает"))
  }
}

struct TreatmentSection: View {
  @EnvironmentObject var s: Store
  let plantID: UUID
  let scans: [Scan]
  @State private var loading = false
  @State private var error = ""
  @State private var confirm = false
  var course: Treatment? { s.garden.plant(plantID)?.treatment }
  var offer: Scan? {
    guard let scan = scans.first, scan.result.canAssign, scan.result.class_name != "healthy"
    else { return nil }
    return scan
  }

  var body: some View {
    if course != nil || offer != nil {
      VStack(alignment: .leading, spacing: 12) {
        SectionHeader(title: s.t("Treatment", "Лечение"), caption: summary)
        if let course {
          ForEach(course.steps) { step in TreatmentRow(plantID: plantID, step: step) }
          Button(s.t("Remove checklist", "Удалить список"), role: .destructive) { confirm = true }
            .confirmationDialog(
              s.t("Remove treatment history?", "Удалить историю лечения?"),
              isPresented: $confirm, titleVisibility: .visible
            ) {
              Button(s.t("Remove", "Удалить"), role: .destructive) { save(nil) }
            }
        } else if let scan = offer {
          Button(s.t("Start treatment", "Начать лечение")) { Task { await start(scan) } }
            .glassButton().disabled(loading)
          if loading { ProgressView() }
          if !error.isEmpty { Text(error) }
        }
      }.card()
    }
  }

  var summary: String? {
    guard let course else { return nil }
    return course.active
      ? course.position(russian: s.russian) : course.finishedText(russian: s.russian)
  }

  func save(_ value: Treatment?) {
    s.update { g in
      if let i = g.plants.firstIndex(where: { $0.id == plantID }) {
        g.plants[i].treatment = value
      }
    }
  }

  func start(_ scan: Scan) async {
    guard !s.demo, let key = scan.result.class_name, !loading else { return }
    loading = true
    error = ""
    defer { loading = false }
    do {
      let request = try API.json(
        "care-plan", ["disease": key, "locale": s.locale, "purpose": "checklist"])
      let plan: Plan = try await API.fetch(request)
      guard let course = Treatment(plan, source: scan.id) else {
        error = s.t(
          "No treatment steps for this result.", "Для этого результата нет шагов лечения.")
        return
      }
      if self.course == nil
        && s.garden.scans.contains(where: { $0.id == scan.id && $0.plantID == plantID })
      {
        save(course)
      }
    } catch { s.report(error) }
  }
}

/// The schedule of a plant: watering, feeding and its own reminders, and what is next.
struct PlantCareCard: View {
  @EnvironmentObject var s: Store
  let plant: Plant

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionHeader(title: s.t("Care", "Уход"), caption: next)
      row(
        "drop", s.t("Watering", "Полив"), plant.interval,
        last: plant.lastDone(ReminderPresets.watering) ?? plant.lastWatered)
      if plant.feeds {
        row(
          "leaf", s.t("Feeding", "Подкормка"), plant.fertilizeInterval ?? 0, last: plant.lastFed)
      }
      ForEach(plant.reminders ?? []) { item in
        row(item.symbol, item.title(russian: s.russian), item.interval, last: nil, off: !item.enabled)
      }
      if let hint = suggestion { hint }
    }.card()
  }

  var next: String? {
    guard let item = plant.nextCare() else { return nil }
    let title = ReminderPresets.preset(forType: item.type).label(ru: s.russian)
    return CareText.due(title, days: item.days, russian: s.russian)
  }

  func row(_ icon: String, _ title: String, _ interval: Int, last: Date?, off: Bool = false)
    -> some View
  {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: icon).foregroundStyle(leaf).frame(width: 24)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).bold()
        Text(CareText.every(interval, russian: s.russian) + (off ? ", " + s.t("off", "выключено") : ""))
        if let last {
          Text(
            s.t("Last: ", "Последний раз: ")
              + CareText.ago(days: CareText.daysSince(last), russian: s.russian)
          ).font(.caption.bold())
        }
      }
    }
  }

  @ViewBuilder var suggestion: some View {
    if let hint = WateringAdvice.suggestion(log: plant.careLog, interval: plant.interval) {
      VStack(alignment: .leading, spacing: 8) {
        Text(
          s.t(
            "You water about every \(Int(hint.meanGapDays.rounded())) days. Change watering from \(hint.current) to \(hint.proposed) days?",
            "Вы поливаете примерно раз в \(Int(hint.meanGapDays.rounded())) дн. Изменить полив с \(hint.current) на \(hint.proposed) дн.?"
          ))
        Button(s.t("Change to \(hint.proposed) days", "Изменить на \(hint.proposed) дн.")) {
          if s.update({ g in
            if let i = g.plants.firstIndex(where: { $0.id == plant.id }) {
              g.plants[i].interval = hint.proposed
            }
          }) { s.scheduleCare(plant.id) }
        }.glassButton()
      }.card(Color.primary.opacity(0.06), corner: Metrics.control)
    }
  }
}

/// General care for the species from the server's care plan (never metered), applied on tap.
struct CareAdviceCard: View {
  @EnvironmentObject var s: Store
  let plant: Plant
  @State private var advice: CareAdvice?
  @State private var loading = false

  var body: some View {
    if !plant.speciesQuery.isEmpty && !s.demo {
      VStack(alignment: .leading, spacing: 12) {
        SectionHeader(title: s.t("Care for this species", "Уход за этим видом"))
        if let advice {
          result(advice)
        } else {
          Button(s.t("Suggest a schedule", "Предложить расписание")) { Task { await load() } }
            .glassButton().disabled(loading)
          if loading { ProgressView() }
        }
      }.card()
    }
  }

  @ViewBuilder func result(_ advice: CareAdvice) -> some View {
    if let days = advice.wateringInterval {
      Label(s.t("Water every \(days) days", "Полив каждые \(days) дн."), systemImage: "drop")
    } else if advice.wateringAsNeeded {
      Label(s.t("Water when the soil is dry", "Поливайте, когда почва сухая"), systemImage: "drop")
    }
    if let days = advice.feedingInterval {
      Label(s.t("Feed every \(days) days", "Подкормка каждые \(days) дн."), systemImage: "leaf")
    }
    if let humidity = advice.humidity_target, !humidity.isEmpty {
      Label(humidity, systemImage: "humidity")
    }
    if let note = advice.season_note, !note.isEmpty { Text(note) }
    if let action = advice.key_action, !action.isEmpty { Text(action) }
    if advice.wateringInterval != nil || advice.feedingInterval != nil {
      Button(s.t("Use this schedule", "Использовать расписание")) { apply(advice) }.glassButton()
    }
  }

  func apply(_ advice: CareAdvice) {
    if s.update({ g in
      guard let i = g.plants.firstIndex(where: { $0.id == plant.id }) else { return }
      if let days = advice.wateringInterval { g.plants[i].interval = days }
      if let days = advice.feedingInterval {
        g.plants[i].fertilizeInterval = days
        g.plants[i].lastFed = g.plants[i].lastFed ?? Date()
      }
    }) {
      s.scheduleCare(plant.id)
      self.advice = nil
    }
  }

  func load() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    do {
      let body = CareAdvice.request(
        species: plant.speciesQuery, locale: s.locale, season: Hemisphere.carePlanSeason())
      advice = try await API.fetch(try API.json("care-plan", body))
    } catch { s.report(error) }
  }
}

/// How to feed this kind of plant (Android's feeding guide), from the plant's category.
struct FeedingGuideCard: View {
  @EnvironmentObject var s: Store
  let plant: Plant
  @State private var open = false

  var body: some View {
    let guide = FeedingGuide.forCategory(plant.category)
    let southern = Hemisphere.isSouthern()
    let month = Calendar.current.component(.month, from: Date())
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        SectionHeader(title: s.t("Feeding guide", "Как подкармливать"), caption: plant.category.name(ru: s.russian))
        Chip(
          text: guide.isFeedingSeason(month: month, southern: southern)
            ? s.t("Feeding season", "Сезон подкормки") : s.t("Rest period", "Период покоя"),
          icon: "leaf")
      }
      Label("NPK " + guide.npk, systemImage: "flask")
      Label(
        s.t("\(guide.dosePercent)% of the label dose", "\(guide.dosePercent)% дозы с этикетки"),
        systemImage: "scalemass")
      Label(CareText.every(guide.intervalDays, russian: s.russian), systemImage: "calendar")
      Label(guide.seasonLabel(southern: southern, ru: s.russian), systemImage: "sun.max")
      Text(FeedingGuide.text(guide.soilKey, ru: s.russian))
      DisclosureGroup(s.t("Cautions and rules", "Предостережения и правила"), isExpanded: $open) {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(guide.cautionKeys + FeedingGuide.universalRuleKeys, id: \.self) { key in
            Text(FeedingGuide.text(key, ru: s.russian))
          }
        }.padding(.top, 6)
      }
    }.card()
  }
}

struct ComparePhotos: View {
  @EnvironmentObject var s: Store
  let before: Scan
  let after: Scan
  @State private var position: CGFloat = 0.5

  var body: some View {
    VStack {
      HStack {
        Text(before.date, style: .date)
        Spacer()
        Text(after.date, style: .date)
      }.padding(.horizontal)
      if let left = s.image(before), let right = s.image(after) {
        GeometryReader { geo in
          let width = geo.size.width
          let height = geo.size.height
          let x = position * width
          ZStack(alignment: .leading) {
            Image(uiImage: right).resizable().scaledToFit().frame(width: width, height: height)
            Image(uiImage: left).resizable().scaledToFit().frame(width: width, height: height)
              .background(.black).mask(alignment: .leading) { Rectangle().frame(width: x) }
            Rectangle().fill(.white).frame(width: 2).offset(x: x - 1)
            Image(systemName: "arrow.left.and.right.circle.fill").font(.largeTitle)
              .foregroundStyle(.white, leaf).position(x: x, y: height / 2)
          }.background(.black).clipped().contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 0).onChanged { drag in
                position = min(1, max(0, drag.location.x / max(width, 1)))
              })
        }
        Slider(value: $position, in: 0...1) {
          Text(s.t("Before and after", "До и после"))
        }.padding()
      } else {
        Text(s.t("Photo unavailable", "Снимок недоступен"))
      }
    }.navigationTitle(s.t("Compare photos", "Сравнение снимков")).navigationBarTitleDisplayMode(
      .inline)
  }
}
