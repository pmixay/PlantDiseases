import SwiftUI

struct TreatmentRow: View {
  @EnvironmentObject var s: Store
  let plantID: UUID
  let step: Treatment.Step
  var body: some View {
    Button {
      s.update { $0.toggle(step, for: plantID) }
    } label: {
      Label {
        VStack(alignment: .leading) {
          Text(step.text).strikethrough(step.done).foregroundStyle(.primary)
          Text(step.date, style: .date).font(.caption).foregroundStyle(.secondary)
        }
      } icon: {
        Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
      }
    }.accessibilityValue(step.done ? s.t("Done", "Выполнено") : s.t("Pending", "Ожидает"))
  }
}

struct TreatmentSection: View {
  @EnvironmentObject var s: Store
  let plantID: UUID
  let scans: [Scan]
  @State private var loading = false
  @State private var error = ""
  @State private var confirm = false
  var course: Treatment? { s.garden.plants.first { $0.id == plantID }?.treatment }

  var body: some View {
    Section(s.t("Treatment", "Лечение")) {
      if let course {
        ForEach(course.steps) { step in TreatmentRow(plantID: plantID, step: step) }
        Button(s.t("Remove checklist", "Удалить список"), role: .destructive) { confirm = true }
          .confirmationDialog(
            s.t("Remove treatment history?", "Удалить историю лечения?"),
            isPresented: $confirm, titleVisibility: .visible
          ) {
            Button(s.t("Remove", "Удалить"), role: .destructive) { save(nil) }
          }
      } else if let scan = scans.first, scan.result.canAssign, scan.result.class_name != "healthy" {
        Button(s.t("Start treatment", "Начать лечение")) { Task { await start(scan) } }
          .disabled(loading)
        if loading { ProgressView() }
        if !error.isEmpty { Text(error).foregroundStyle(.secondary) }
      }
    }
  }

  func save(_ value: Treatment?) {
    s.update { g in
      if let i = g.plants.firstIndex(where: { $0.id == plantID }) {
        g.plants[i].treatment = value
      }
    }
  }

  func start(_ scan: Scan) async {
    guard let key = scan.result.class_name, !loading else { return }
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
