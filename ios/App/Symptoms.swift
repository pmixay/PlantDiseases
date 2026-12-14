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
  @EnvironmentObject var session: Session
  let content: AndroidContent
  @State private var answers = [String: String]()
  @State private var reply: SymptomReply?
  @State private var busy = false
  @State private var problem: ScanProblem?

  init(content: AndroidContent) { self.content = content }

  private func text(_ key: String) -> String { content.label(key, ru: s.russian) }
  private var labels: [String: String] { content.labels[s.russian ? 1 : 0] }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Metrics.gap) {
        if let reply { results(reply) } else { questions }
        if let problem {
          ScanProblemCard(problem: problem) { Task { await submit() } }
        }
        Button {
          s.selected = nil
          s.tab = 2
        } label: {
          Label(text("take_photo"), systemImage: "camera").frame(maxWidth: .infinity)
        }.glassButton()
      }.padding(.horizontal, Metrics.gap).padding(.top, 8).padding(.bottom, 24)
    }
    .navigationTitle(text(reply == nil ? "checker_title" : "results_title"))
    .navigationBarTitleDisplayMode(.inline)
    .bottomBar { if reply == nil { submitBar } }
  }

  @ViewBuilder private var questions: some View {
    Text(text("intro"))
    ForEach(content.questions) { question in
      VStack(alignment: .leading, spacing: 8) {
        Text(labels[question.label] ?? question.id).font(.headline)
        ForEach(question.options) { option in
          let selected = answers[question.id] == option.id
          Button {
            answers[question.id] = selected ? nil : option.id
          } label: {
            HStack {
              Text(labels[option.label] ?? option.id)
              Spacer()
              Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(leaf)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier(question.id + "." + option.id)
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }.card().disabled(busy)
    }
  }

  @ViewBuilder private func results(_ reply: SymptomReply) -> some View {
    if reply.low_confidence {
      Text(text("low_confidence")).card(Color.orange.opacity(0.12))
    }
    ForEach(reply.results) { match in
      VStack(alignment: .leading, spacing: 10) {
        Text(text(match.rank == 1 ? "match_most_likely" : "match_possible")).font(.caption.bold())
        Text(s.russian ? match.name_ru : match.name_en).font(.title3.bold())
        Text(s.russian ? match.description_ru : match.description)
        Advice(
          treatment: s.russian ? match.treatment_ru : match.treatment,
          prevention: s.russian ? match.prevention_ru : match.prevention)
        if let key = GuideTopics.topic(forClass: match.class)?.id {
          NavigationLink {
            GuideTopicView(topic: GuideTopic(id: key))
          } label: {
            Label(ResultCopy.guide(s), systemImage: "book").frame(maxWidth: .infinity)
          }.glassButton()
        }
      }.card()
    }
    Button(text("start_over")) {
      self.reply = nil
      answers.removeAll()
    }.glassButton()
  }

  private var submitBar: some View {
    ActionBar {
      Button {
        Task { await submit() }
      } label: {
        HStack {
          if busy { ProgressView() }
          Text(answers.count < 2 ? text("need_more") : text("submit"))
        }.frame(maxWidth: .infinity)
      }
      .glassButton(prominent: true).controlSize(.large)
      .disabled(answers.count < 2 || busy)
      .accessibilityIdentifier("submitSymptoms")
    }
  }

  func submit() async {
    guard !busy, answers.count >= 2 else { return }
    busy = true
    problem = nil
    defer { busy = false }
    do {
      reply = try await API.fetch(ScanRequests.symptoms(answers: answers, locale: s.locale))
    } catch {
      problem = session.problem(error, .other)
    }
  }
}

/// Treatment steps and a prevention list, in the label ink.
struct Advice: View {
  @EnvironmentObject var s: Store
  let treatment, prevention: [String]
  var body: some View {
    if !treatment.isEmpty {
      Text(ResultCopy.treatment(s)).font(.headline)
      BulletList(items: treatment)
    }
    if !prevention.isEmpty {
      Text(ResultCopy.prevention(s)).font(.headline)
      BulletList(items: prevention)
    }
  }
}

struct OfflineCare: View {
  @EnvironmentObject var s: Store
  let card: AndroidContent.Card
  var body: some View {
    Text(s.russian ? card.descriptionRu : card.descriptionEn)
    Text(s.russian ? card.actionRu : card.actionEn).bold()
    VStack(alignment: .leading, spacing: 6) {
      Chip(
        text: s.t("Water every \(card.days) days", "Полив: раз в \(card.days) дн."), icon: "drop")
      Chip(text: s.t("Humidity: ", "Влажность: ") + card.humidity, icon: "humidity")
      Chip(
        text: card.light == "bright_indirect"
          ? s.t("Light: bright, indirect", "Свет: яркий рассеянный") : card.light,
        icon: "sun.max")
      Chip(
        text: s.t("Check again in \(card.follow) days", "Повторный осмотр через \(card.follow) дн."),
        icon: "calendar")
    }
    Advice(
      treatment: s.russian ? card.treatmentRu : card.treatmentEn,
      prevention: s.russian ? card.preventionRu : card.preventionEn)
  }
}
