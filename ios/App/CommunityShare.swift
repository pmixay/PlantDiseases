import SwiftUI

/// The sharing entry for a saved scan result. It asks for an account, shows exactly what
/// will be published and asks for consent before anything leaves the phone.
struct ShareScanButton: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let scan: Scan
  @State private var open = false

  var body: some View {
    Button {
      Task { if await session.requireAccount(.share) { open = true } }
    } label: {
      Label(s.t("Share with the community", "Поделиться с сообществом"), systemImage: "person.2")
        .frame(maxWidth: .infinity)
    }
    .glassButton()
    .sheet(isPresented: $open) {
      NavigationStack { ShareScanSheet(scan: scan) }
        .signInGate()
    }
  }
}

@MainActor
final class ShareScanModel: ObservableObject {
  @Published var includeArea = false
  @Published private(set) var area: CoarseLocation?
  @Published private(set) var locating = false
  @Published private(set) var sending = false
  @Published private(set) var shared = false
  @Published var problem: Phrase?
  private let locator = CoarseLocator()

  func findArea() async {
    locating = true
    defer { locating = false }
    area = await locator.locate()
    if area == nil {
      includeArea = false
      problem = Phrase(
        "Location is off for PlantDiseases. The scan can still be shared without an area.",
        "Доступ к местоположению выключен. Скан можно опубликовать и без района.")
    }
  }

  func publish(_ share: ScanShare, photo: URL, locale: String) async {
    guard !sending else { return }
    guard let jpeg = try? Data(contentsOf: photo) else {
      problem = Phrase(
        "The photo of this scan is missing on this phone.", "Фото этого скана не найдено на телефоне.")
      return
    }
    sending = true
    defer { sending = false }
    problem = nil
    do {
      let request = CommunityAPI.shareScan(
        share, jpeg: jpeg, location: includeArea ? area : nil, locale: locale)
      _ = try await API.send(request)
      shared = true
    } catch {
      problem = Self.refusal(error)
    }
  }

  /// `/community/scan` answers with prose details, so the status decides.
  static func refusal(_ error: Error) -> Phrase {
    switch error {
    case APIError.quota:
      return Phrase(
        "You've shared enough scans today. Try again tomorrow.",
        "На сегодня достаточно публикаций. Попробуйте завтра.")
    case APIError.server(409, _):
      return Phrase("This scan is already shared.", "Этот скан уже опубликован.")
    case APIError.server(422, _):
      return Phrase(
        "This scan can't be shared any more. Scan the plant again to share it.",
        "Этим сканом уже нельзя поделиться. Отсканируйте растение заново.")
    default:
      return ForumRefusal(error).phrase
    }
  }
}

/// What will be public, the consent, and the publish action.
struct ShareScanSheet: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let scan: Scan
  @StateObject private var model = ShareScanModel()

  private var check: ScanShareCheck { ScanShareCheck.of(scan.result) }

  var body: some View {
    Form {
      Section { preview }
      if case .ready(let share) = check {
        consent
        areaSection
        if let problem = model.problem {
          Section { Text(s.t(problem)).font(.subheadline.bold()).foregroundStyle(danger) }
        }
        askSection(share)
      } else if let reason = check.explanation {
        Section { Text(s.t(reason)).font(.body) }
      }
    }
    .navigationTitle(s.t("Share scan", "Поделиться сканом"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { toolbar }
    .onChange(of: model.includeArea) { _, on in
      if on && model.area == nil { Task { await model.findArea() } }
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button(s.t("Close", "Закрыть")) { dismiss() }
    }
    if case .ready(let share) = check, !model.shared {
      ToolbarItem(placement: .confirmationAction) {
        Button(s.t("Publish", "Опубликовать")) {
          Task { await model.publish(share, photo: s.photo(scan), locale: s.locale) }
        }
        .disabled(model.sending || model.locating || s.demo)
      }
    }
  }

  private var preview: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let image = s.image(scan) {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
          .frame(maxWidth: .infinity)
          .frame(height: 200)
          .clipShape(RoundedRectangle(cornerRadius: 14))
      }
      Text(s.t(ForumLabels.condition(scan.result.class_name)))
        .font(.headline)
      if let confidence = scan.result.confidence {
        Text("PlantVision: \(Int((confidence * 100).rounded()))%")
          .font(.caption.bold())
      }
      if model.shared {
        Label(s.t("Shared. It's on the community map now.", "Опубликовано. Скан уже на карте сообщества."),
          systemImage: "checkmark.circle.fill")
          .font(.subheadline.bold())
          .foregroundStyle(leaf)
      }
    }
    .padding(.vertical, 4)
  }

  private var consent: some View {
    Section(s.t("What will be public", "Что станет общедоступным")) {
      Label(s.t("This photo and its diagnosis", "Это фото и его диагноз"), systemImage: "photo")
      Label(
        s.t("Your nickname is not shown with shared scans", "Ваш ник не показывается рядом со сканом"),
        systemImage: "person.crop.circle.badge.xmark")
      Text(
        s.t(
          "Shared scans appear on the community map and in scans nearby. Share only photos of plants, as the community rules ask. Photos were re-encoded before upload, so EXIF and GPS are removed.",
          "Опубликованные сканы видны на карте сообщества и в разделе сканов рядом. Публикуйте только фото растений, как требуют правила сообщества. Фото перекодируется перед отправкой, поэтому EXIF и GPS удалены."))
        .font(.subheadline)
    }
  }

  private var areaSection: some View {
    Section {
      Toggle(s.t("Show the approximate area", "Показать примерный район"), isOn: $model.includeArea)
        .disabled(model.shared)
      if model.locating {
        ProgressView()
      } else if model.includeArea, let area = model.area {
        Text(areaText(area)).font(.subheadline.bold())
      }
    } footer: {
      Text(
        s.t(
          "Your position is asked only now, rounded to about 1 km and never stored on this phone.",
          "Местоположение запрашивается только сейчас, округляется примерно до 1 км и не сохраняется на телефоне."))
        .font(.caption.bold())
    }
  }

  private func areaText(_ area: CoarseLocation) -> String {
    let parts = [area.city, area.country].compactMap { $0 }.filter { !$0.isEmpty }
    return parts.isEmpty ? s.t("About 1 km around you", "Примерно 1 км вокруг вас") : parts.joined(separator: ", ")
  }

  private func askSection(_ share: ScanShare) -> some View {
    Section {
      NavigationLink {
        ScanQuestionComposer(scan: scan, share: share)
      } label: {
        Label(s.t("Ask the community about this scan", "Спросить сообщество об этом скане"),
          systemImage: "bubble.left.and.text.bubble.right")
      }
    } footer: {
      Text(
        s.t(
          "A question shows your nickname, the photo and the diagnosis, so others can say whether the AI is right.",
          "Вопрос показывает ваш ник, фото и диагноз, чтобы другие могли сказать, права ли нейросеть."))
        .font(.caption.bold())
    }
  }
}

/// Opens the post composer with this scan attached, once its photo is read.
struct ScanQuestionComposer: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let scan: Scan
  let share: ScanShare

  var body: some View {
    if let jpeg = try? Data(contentsOf: s.photo(scan)) {
      ForumComposer(mode: .scan(ScanAttachment(share: share, jpeg: jpeg))) { _ in dismiss() }
    } else {
      StateNote(
        icon: "photo",
        text: s.t("The photo of this scan is missing on this phone.", "Фото этого скана не найдено на телефоне."))
    }
  }
}
