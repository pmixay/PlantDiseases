import SwiftUI

let names: [String: [String]] = [
  "healthy": ["Healthy", "Здоровое растение"], "leaf_spot": ["Leaf spot", "Пятнистость листьев"],
  "gray_mold_botrytis": ["Gray mold", "Серая гниль"],
  "pests": ["Sap-sucking pests", "Сосущие вредители"],
  "leaf_scorch_underwatering": ["Leaf scorch", "Краевой ожог"],
  "nutrient_deficiency": ["Nutrient deficiency", "Дефицит питания"],
  "powdery_mildew": ["Powdery mildew", "Мучнистая роса"],
  "viral_disease": ["Viral disease", "Вирусное заболевание"],
  "not_a_plant": ["Not a plant", "Не растение"],
]

extension Diagnosis {
  func title(_ ru: Bool) -> String {
    if let reason {
      if reason == "not_a_plant" { return ru ? "Не растение" : "Not a plant" }
      if reason == "image_quality" { return ru ? "Снимок размыт" : "Blurry photo" }
      return ru ? "Результат не определён" : "Inconclusive result"
    }
    let name = ru ? disease_name_ru : disease_name
    if let name, !name.isEmpty { return name }
    return names[class_name ?? ""]?[ru ? 1 : 0] ?? "—"
  }
}

struct ResultView: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let scan: Scan
  var d: Diagnosis { scan.result }
  @State private var plan: Plan?
  @State private var question = ""
  @State private var answer = ""
  @State private var error = ""
  @State private var loading = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if let image = s.image(scan) {
          Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 295).frame(
            maxWidth: .infinity
          ).clipShape(RoundedRectangle(cornerRadius: 18))
        }
        VStack(alignment: .leading, spacing: 10) {
          if d.reason == nil && d.class_name != "healthy" {
            Text(s.t("Disease detected", "Обнаружено заболевание").uppercased())
              .font(.caption.bold()).foregroundStyle(.red)
          }
          Label(d.title(s.russian), systemImage: d.reason == nil ? "leaf" : "questionmark.circle")
            .font(.title2.bold()).accessibilityIdentifier("verdict")
          if d.reason == nil, let score = d.confidence {
            LabeledContent(
              s.t("Confidence", "Уверенность"),
              value: score.formatted(.percent.precision(.fractionLength(0))))
            ProgressView(value: score)
          } else {
            Text(
              s.t(
                "Try another photo of a single leaf in good light.",
                "Снимите один лист ещё раз при хорошем освещении."))
          }
          Text(scan.date, style: .relative).font(.caption)
        }.padding().frame(maxWidth: .infinity, alignment: .leading)
          .background(
            d.reason == nil && d.class_name != "healthy" ? Color.red.opacity(0.10) : soft,
            in: RoundedRectangle(cornerRadius: 18))
        if d.offline || d.offersFrontier {
          Button(
            d.offline
              ? s.t("Improve online", "Уточнить онлайн")
              : s.t("Check with the larger model", "Проверить большой моделью")
          ) {
            guard let data = try? Data(contentsOf: s.photo(scan)) else { return }
            s.selected = nil
            Task {
              await s.analyze(data, family: d.offline ? "gamma" : "frontier", allowFallback: false)
            }
          }.buttonStyle(.bordered).disabled(!d.offline && !s.frontier)
            .accessibilityIdentifier(d.offline ? "improve" : "frontier")
          if !d.offline && !s.frontier {
            Text(s.t("The larger model is unavailable.", "Большая модель недоступна.")).font(
              .footnote)
          }
        }
        if d.reason == nil { content }
        if !error.isEmpty { Text(error).foregroundStyle(.red) }
      }.padding()
    }
    .navigationTitle(s.t("Diagnosis", "Диагноз")).navigationBarTitleDisplayMode(.inline)
    .toolbar { Button(s.t("Done", "Готово")) { dismiss() }.accessibilityIdentifier("done") }
    .safeAreaInset(edge: .bottom) {
      HStack {
        if d.canAssign {
          NavigationLink {
            Assignment(scan: scan)
          } label: {
            Label(s.t("Add to garden", "В сад"), systemImage: "leaf")
          }.accessibilityIdentifier("assign")
        }
        Button(s.t("New scan", "Новый снимок")) {
          dismiss()
          s.tab = 2
        }.buttonStyle(.bordered)
        if d.reason == nil {
          ShareLink(item: s.photo(scan)) { Image(systemName: "square.and.arrow.up") }
        }
      }.buttonStyle(.borderedProminent).padding(10).frame(maxWidth: .infinity).background(.bar)
    }
    .task { if d.offersFrontier { await s.refresh() } }
  }

  @ViewBuilder var content: some View {
    if let text = (s.russian ? d.description_ru : d.description), !text.isEmpty { Text(text) }
    if let top = d.top_k, top.count > 1 {
      DisclosureGroup(s.t("Other candidates", "Другие варианты")) {
        ForEach(Array(top.dropFirst()), id: \.class) { item in
          LabeledContent(
            names[item.class]?[s.russian ? 1 : 0] ?? item.class,
            value: item.confidence.formatted(.percent))
        }
      }
    }
    let steps = plan?.treatment ?? (s.russian ? d.treatment_ru : d.treatment) ?? []
    VStack(alignment: .leading, spacing: 10) {
      Label(s.t("Care plan", "План ухода"), systemImage: "heart").font(.headline)
      if let plan {
        if let action = plan.key_action { Text(action) }
        if let days = plan.watering_days {
          switch days {
          case .interval(let n): Text(s.t("Water every \(n) days", "Полив каждые \(n) дн."))
          case .asNeeded: Text(s.t("Water as needed", "Полив по необходимости"))
          }
        }
        if let humidity = plan.humidity_target {
          Text(s.t("Humidity", "Влажность") + " · " + humidity)
        }
      }
      if !d.offline && steps.isEmpty && d.class_name == "healthy" && plan == nil,
        let card = AndroidContent.bundled?.cards["healthy"]
      {
        Text(s.russian ? card.actionRu : card.actionEn)
      }
      if d.offline, let card = AndroidContent.bundled?.cards[d.class_name ?? ""] {
        Text(s.t("Basic offline plan", "Базовый офлайн-план")).font(.caption)
        OfflineCare(card: card)
      } else {
        Advice(treatment: steps, prevention: (s.russian ? d.prevention_ru : d.prevention) ?? [])
      }
      if !d.offline && !s.demo && plan == nil {
        Button(s.t("Get care schedule", "Получить расписание")) { load(chat: false) }.disabled(
          loading)
      }
    }.padding().frame(maxWidth: .infinity, alignment: .leading).background(
      soft, in: RoundedRectangle(cornerRadius: 16))
    if !d.offline && !s.demo {
      DisclosureGroup(s.t("Ask AI Plant Doctor", "Спросить ИИ-ботаника")) {
        Text(
          s.t(
            "Sends your question and diagnosis to the AI service.",
            "Вопрос и диагноз будут отправлены ИИ-сервису.")
        ).font(.footnote)
        TextField(s.t("Question", "Вопрос"), text: $question, axis: .vertical).textFieldStyle(
          .roundedBorder)
        Button(s.t("Send", "Отправить")) { load(chat: true) }.disabled(loading || question.isEmpty)
        Text(answer)
      }
    }
    if loading { ProgressView() }
  }

  func load(chat: Bool) {
    guard let key = d.class_name else { return }
    loading = true
    error = ""
    Task {
      defer { loading = false }
      do {
        if chat {
          let request = try API.json(
            "chat",
            [
              "session_id": scan.id.uuidString, "message": question, "locale": s.locale,
              "diagnosis": ["class_name": key, "disease_name": d.title(s.russian)],
            ])
          let reply: ChatReply = try await API.fetch(request)
          answer =
            (reply.available ? reply.reply : reply.fallback) ?? s.t("Unavailable", "Недоступно")
        } else {
          plan = try await API.fetch(
            API.json("care-plan", ["disease": key, "locale": s.locale, "purpose": "scan"]))
        }
      } catch {
        self.error = s.t(
          "Service unavailable. Try again later.", "Сервис недоступен. Повторите позже.")
      }
    }
  }
}

struct Assignment: View {
  @EnvironmentObject var s: Store
  let scan: Scan
  var body: some View {
    List {
      NavigationLink {
        PlantEditor(plant: Plant(name: ""), scanID: scan.id)
      } label: {
        Label(s.t("New plant", "Новое растение"), systemImage: "plus")
      }.accessibilityIdentifier("newPlant")
      ForEach(s.garden.plants) { plant in
        Button(plant.name) {
          if s.update({ g in
            if let i = g.scans.firstIndex(where: { $0.id == scan.id }) {
              g.scans[i].plantID = plant.id
            }
          }) {
            s.selected = nil
            s.tab = 3
          }
        }
      }
    }.navigationTitle(s.t("My Garden", "Мой сад"))
  }
}
