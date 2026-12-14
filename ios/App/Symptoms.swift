import SwiftUI

extension AndroidContent {
  static let bundled: AndroidContent? = {
    guard let url = Bundle.main.url(forResource: "AndroidContent", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? JSONDecoder().decode(AndroidContent.self, from: data)
  }()
}

struct Symptoms: View {
  @EnvironmentObject var s: Store
  let content: AndroidContent
  @State private var answers = [String: String]()
  @State private var reply: SymptomReply?
  @State private var busy = false
  @State private var failed = false

  func text(_ key: String) -> String { content.label(key, ru: s.russian) }

  var body: some View {
    Form {
      if let reply {
        if reply.low_confidence { Text(text("low_confidence")) }
        ForEach(reply.results) { match in
          Section(text(match.rank == 1 ? "match_most_likely" : "match_possible")) {
            Text(s.russian ? match.name_ru : match.name_en).font(.headline)
            Text(s.russian ? match.description_ru : match.description)
            Advice(
              treatment: s.russian ? match.treatment_ru : match.treatment,
              prevention: s.russian ? match.prevention_ru : match.prevention)
          }
        }
        Button(text("start_over")) {
          self.reply = nil
          answers.removeAll()
        }
      } else {
        Text(text("intro"))
        ForEach(content.questions) { question in
          Section(content.labels[s.russian ? 1 : 0][question.label] ?? question.id) {
            ForEach(question.options) { option in
              let selected = answers[question.id] == option.id
              Button {
                answers[question.id] = selected ? nil : option.id
              } label: {
                Label(
                  content.labels[s.russian ? 1 : 0][option.label] ?? option.id,
                  systemImage: selected ? "checkmark.circle.fill" : "circle")
              }.accessibilityIdentifier(question.id + "." + option.id)
            }
          }
        }.disabled(busy)
        if failed { Text(text("error")).foregroundStyle(.red) }
        if busy { ProgressView() }
      }
      Button(text("take_photo")) { s.tab = 2 }
    }
    .navigationTitle(text(reply == nil ? "checker_title" : "results_title"))
    .navigationBarTitleDisplayMode(.inline)
    .safeAreaInset(edge: .bottom) {
      if reply == nil {
        Button(answers.count < 2 ? text("need_more") : text("submit")) {
          Task { await submit() }
        }.accessibilityIdentifier("submitSymptoms")
          .buttonStyle(.borderedProminent).controlSize(.large)
          .disabled(answers.count < 2 || busy)
          .padding().frame(maxWidth: .infinity).background(.bar)
      }
    }
  }

  func submit() async {
    guard !busy, answers.count >= 2 else { return }
    busy = true
    failed = false
    defer { busy = false }
    do {
      let request = try API.json("symptom-diagnose", ["answers": answers, "locale": s.locale])
      reply = try await API.fetch(request)
    } catch { failed = true }
  }
}

struct Advice: View {
  @EnvironmentObject var s: Store
  let treatment, prevention: [String]
  var body: some View {
    if !treatment.isEmpty {
      Text(s.t("Treatment", "Лечение")).font(.headline)
      ForEach(treatment.indices, id: \.self) { i in Text("• " + treatment[i]) }
    }
    if !prevention.isEmpty {
      DisclosureGroup(s.t("Prevention", "Профилактика")) {
        ForEach(prevention.indices, id: \.self) { i in Text("• " + prevention[i]) }
      }
    }
  }
}

struct OfflineCare: View {
  @EnvironmentObject var s: Store
  let card: AndroidContent.Card
  var body: some View {
    Text(s.russian ? card.descriptionRu : card.descriptionEn)
    Text(s.russian ? card.actionRu : card.actionEn).bold()
    LabeledContent(
      s.t("Watering interval", "Интервал полива"),
      value: s.t("\(card.days) days", "\(card.days) дн."))
    LabeledContent(s.t("Humidity", "Влажность"), value: card.humidity)
    LabeledContent(
      s.t("Light", "Освещение"),
      value: card.light == "bright_indirect"
        ? s.t("Bright, indirect", "Яркий рассеянный") : card.light)
    LabeledContent(
      s.t("Check again in", "Повторный осмотр через"),
      value: s.t("\(card.follow) days", "\(card.follow) дн."))
    Advice(
      treatment: s.russian ? card.treatmentRu : card.treatmentEn,
      prevention: s.russian ? card.preventionRu : card.preventionEn)
  }
}
