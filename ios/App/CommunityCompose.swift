import PhotosUI
import SwiftUI

/// A scan attached to a new post: the exact analysed photo and its server token.
struct ScanAttachment {
  let share: ScanShare
  let jpeg: Data
}

enum ComposerMode {
  case new
  case edit(ForumPost)
  case update(parent: String)
  case scan(ScanAttachment)
}

/// Writes, uploads and publishes a post. The draft is kept in `ForumDrafts` on every
/// change, so the sheet can close and open again without losing anything.
@MainActor
final class ForumComposerModel: ObservableObject {
  let mode: ComposerMode
  private let key: String?
  @Published var draft: ForumDraft {
    didSet { if let key { ForumDrafts.shared.posts[key] = draft } }
  }
  @Published var problems = [ForumField: Phrase]()
  @Published var refusal: ForumRefusal?
  @Published private(set) var uploading = 0
  @Published private(set) var publishing = false
  @Published private(set) var spaces = [ForumSpace]()
  @Published private(set) var similar = [ForumPost]()
  /// The scan's photo, which stays first and cannot be removed.
  @Published private(set) var scanMedia: String?

  init(mode: ComposerMode) {
    self.mode = mode
    switch mode {
    case .new:
      key = "post"
      draft = ForumDrafts.shared.posts["post"] ?? ForumDraft()
    case .edit(let post):
      key = nil
      draft = ForumDraft(editing: post)
    case .update(let parent):
      key = "update." + parent
      var start = ForumDraft()
      start.kind = "recovery"
      start.parentPostID = parent
      draft = ForumDrafts.shared.posts["update." + parent] ?? start
    case .scan(let scan):
      key = "scan." + scan.share.token
      var start = ForumDraft()
      start.kind = "scan"
      start.condition = scan.share.disease
      draft = ForumDrafts.shared.posts["scan." + scan.share.token] ?? start
      if draft.scanToken != nil { scanMedia = draft.mediaIDs.first }
    }
  }

  var editing: Bool {
    if case .edit = mode { return true }
    return false
  }

  var busy: Bool { publishing || uploading > 0 }

  func start(demo: Bool) async {
    guard !demo else { return }
    if let reply: ForumSpaces = try? await API.fetch(CommunityAPI.spaces()) {
      spaces = reply.items
    }
    if case .scan(let scan) = mode, draft.scanToken == nil { await attach(scan) }
  }

  /// Uploads the analysed photo with its token, so the post can show the verdict.
  private func attach(_ scan: ScanAttachment) async {
    uploading += 1
    defer { uploading -= 1 }
    do {
      let upload: ForumMediaUpload = try await API.fetch(
        CommunityAPI.uploadMedia(scan.jpeg, scanToken: scan.share.token))
      ForumDrafts.shared.previews[upload.media_id] = scan.jpeg
      draft.mediaIDs.insert(upload.media_id, at: 0)
      draft.scanToken = scan.share.token
      scanMedia = upload.media_id
    } catch {
      let refusal = ForumRefusal(error)
      self.refusal = refusal
      problems[.photos] = refusal.phrase
    }
  }

  func add(_ data: Data) async {
    guard draft.mediaIDs.count < ForumLimits.postPhotos else { return }
    guard let jpeg = ForumPhoto.prepare(data) else {
      problems[.photos] = ForumRefusal.image
      return
    }
    uploading += 1
    defer { uploading -= 1 }
    do {
      let upload: ForumMediaUpload = try await API.fetch(CommunityAPI.uploadMedia(jpeg))
      ForumDrafts.shared.previews[upload.media_id] = jpeg
      draft.mediaIDs.append(upload.media_id)
      problems[.photos] = nil
    } catch {
      let refusal = ForumRefusal(error)
      problems[.photos] = refusal.phrase
      if refusal.sanction { self.refusal = refusal }
    }
  }

  func remove(_ id: String) {
    guard id != scanMedia else { return }
    draft.mediaIDs.removeAll { $0 == id }
  }

  /// Solved questions that look like the title being typed (Android does the same).
  func suggest() async {
    let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard case .new = mode, title.count >= 6 else {
      similar = []
      return
    }
    try? await Task.sleep(nanoseconds: 600_000_000)
    guard !Task.isCancelled else { return }
    let search = ForumSearch(text: title, solvedOnly: true)
    if let page: ForumFeed = try? await API.fetch(CommunityAPI.search(search, limit: 3)) {
      similar = Array(page.items.filter { $0.visible }.prefix(3))
    }
  }

  func publish(locale: String) async -> ForumPost? {
    problems = draft.problems(editing: editing)
    refusal = nil
    guard problems.isEmpty, !busy else { return nil }
    publishing = true
    defer { publishing = false }
    do {
      let post: ForumPost
      if case .edit(let original) = mode {
        post = try await API.fetch(try CommunityAPI.editPost(original.id, draft))
      } else {
        post = try await API.fetch(try CommunityAPI.createPost(draft, locale: locale))
      }
      if let key { ForumDrafts.shared.posts[key] = nil }
      for id in draft.mediaIDs { ForumDrafts.shared.previews[id] = nil }
      return post
    } catch {
      let refusal = ForumRefusal(error)
      self.refusal = refusal
      if refusal.field != .form { problems[refusal.field] = refusal.phrase }
      return nil
    }
  }
}

struct ForumComposer: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  @StateObject private var model: ForumComposerModel
  @State private var picked = [PhotosPickerItem]()
  @State private var route: ForumRoute?
  let posted: (ForumPost) -> Void

  init(mode: ComposerMode, posted: @escaping (ForumPost) -> Void) {
    _model = StateObject(wrappedValue: ForumComposerModel(mode: mode))
    self.posted = posted
  }

  private var title: String {
    switch model.mode {
    case .new, .scan: return s.t("Ask the community", "Спросить сообщество")
    case .edit: return s.t("Edit post", "Редактирование")
    case .update: return s.t("Post a recovery update", "Как дела у растения")
    }
  }

  var body: some View {
    Form {
      if case .new = model.mode {
        Picker(s.t("Kind", "Тип"), selection: $model.draft.kind) {
          Text(s.t("Question", "Вопрос")).tag("question")
          Text(s.t("Tip", "Совет")).tag("tip")
        }
        .pickerStyle(.segmented)
      }
      textSection
      tagsSection
      if !model.editing { photosSection }
      similarSection
      noteSection
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { toolbar }
    .task { await model.start(demo: s.demo) }
    .task(id: model.draft.title) { if !s.demo { await model.suggest() } }
    .onChange(of: picked) { _, items in load(items) }
    .navigationDestination(item: $route) { ForumRouteView(route: $0) }
    .interactiveDismissDisabled(model.publishing)
  }

  private var textSection: some View {
    Section {
      TextField(s.t("Title", "Заголовок"), text: $model.draft.title, axis: .vertical)
        .lineLimit(1...3)
        .font(.headline)
      FieldNote(phrase: model.problems[.title])
      TextField(
        s.t("What do you see? What changed recently?", "Что вы видите? Что недавно изменилось?"),
        text: $model.draft.body, axis: .vertical
      )
      .lineLimit(4...12)
      FieldNote(phrase: model.problems[.body])
    }
  }

  private var tagsSection: some View {
    Section {
      Picker(s.t("Space", "Раздел"), selection: $model.draft.space) {
        if !model.spaces.contains(where: { $0.slug == model.draft.space }) {
          Text(s.t(ForumLabels.space(model.draft.space, in: model.spaces))).tag(model.draft.space)
        }
        ForEach(model.spaces) { space in
          Text(s.t(ForumLabels.space(space.slug, in: model.spaces))).tag(space.slug)
        }
      }
      FieldNote(phrase: model.problems[.space])
      Picker(s.t("What do you think it is?", "Как вы думаете, что это?"), selection: $model.draft.condition) {
        Text(s.t("Not sure", "Не знаю")).tag(String?.none)
        ForEach(ForumLabels.diagnosisKeys, id: \.self) { key in
          Text(s.t(ForumLabels.condition(key))).tag(Optional(key))
        }
      }
      FieldNote(phrase: model.problems[.condition])
      TextField(s.t("Plant (optional)", "Растение (необязательно)"), text: $model.draft.species)
        .textInputAutocapitalization(.words)
      FieldNote(phrase: model.problems[.species])
    }
  }

  private var photosSection: some View {
    // Read here: the picker builds its label outside the main actor.
    let add = s.t("Add a photo", "Добавить фото")
    return Section {
      ComposerPhotos(ids: model.draft.mediaIDs, fixed: model.scanMedia) { model.remove($0) }
      if model.uploading > 0 { ProgressView() }
      if model.draft.mediaIDs.count < ForumLimits.postPhotos {
        PhotosPicker(
          selection: $picked,
          maxSelectionCount: ForumLimits.postPhotos - model.draft.mediaIDs.count,
          matching: .images
        ) {
          Label(add, systemImage: "photo.badge.plus")
        }
      }
      FieldNote(phrase: model.problems[.photos])
    } header: {
      Text(s.t("Photos (up to 4)", "Фото (до 4)"))
    }
  }

  @ViewBuilder private var similarSection: some View {
    if !model.similar.isEmpty {
      Section(s.t("Similar questions already solved", "Похожие вопросы уже решены")) {
        ForEach(model.similar) { post in
          Button(s.t(ForumLabels.title(post))) { route = .post(post.id) }
        }
      }
    }
  }

  private var noteSection: some View {
    Section {
      if let refusal = model.refusal {
        Label(s.t(refusal.phrase), systemImage: refusal.sanction ? "hand.raised" : "exclamationmark.triangle")
          .font(.subheadline.bold())
          .foregroundStyle(danger)
      }
      Text(
        s.t(
          "Anyone can read Community. Location and camera details are removed from your photos.",
          "Сообщество может читать любой. Местоположение и данные камеры удаляются из фото.")
      ).font(.caption.bold())
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button(s.t("Close", "Закрыть")) { dismiss() }
    }
    ToolbarItem(placement: .confirmationAction) {
      if model.publishing {
        ProgressView()
      } else {
        Button(model.editing ? s.t("Save", "Сохранить") : s.t("Post", "Опубликовать")) {
          Task {
            if let post = await model.publish(locale: s.locale) { posted(post) }
          }
        }
        .disabled(model.busy)
      }
    }
  }

  private func load(_ items: [PhotosPickerItem]) {
    guard !items.isEmpty else { return }
    picked = []
    Task {
      for item in items {
        if let data = try? await item.loadTransferable(type: Data.self) { await model.add(data) }
      }
    }
  }
}

/// The photos of a draft, from the local previews. A tap removes one, except `fixed`.
struct ComposerPhotos: View {
  @EnvironmentObject var s: Store
  let ids: [String]
  var fixed: String? = nil
  let remove: (String) -> Void

  var body: some View {
    if !ids.isEmpty {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(ids, id: \.self) { id in
            Button {
              remove(id)
            } label: {
              thumb(id)
                .overlay(alignment: .topTrailing) {
                  if id != fixed {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.white, danger)
                      .padding(4)
                  }
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(s.t("Photo; tap to remove", "Фото; нажмите, чтобы убрать"))
          }
        }
      }
    }
  }

  @ViewBuilder private func thumb(_ id: String) -> some View {
    if let data = ForumDrafts.shared.previews[id], let image = UIImage(data: data) {
      Image(uiImage: image).resizable().scaledToFill()
        .frame(width: 84, height: 84)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.control, style: .continuous))
    } else {
      ZStack {
        soft
        Image(systemName: "photo").foregroundStyle(leaf)
      }
      .frame(width: 84, height: 84)
      .clipShape(RoundedRectangle(cornerRadius: Metrics.control, style: .continuous))
    }
  }
}

// MARK: answers

@MainActor
final class AnswerComposerModel: ObservableObject {
  let postID: String
  let mode: AnswerSheet
  private let key: String?
  @Published var draft: AnswerDraft {
    didSet { if let key { ForumDrafts.shared.answers[key] = draft } }
  }
  @Published var problems = [ForumField: Phrase]()
  @Published var refusal: ForumRefusal?
  @Published private(set) var uploading = 0
  @Published private(set) var sending = false

  init(postID: String, mode: AnswerSheet) {
    self.postID = postID
    self.mode = mode
    switch mode {
    case .new(let parent):
      let key = postID + "." + (parent?.id ?? "")
      self.key = key
      var start = AnswerDraft()
      start.parentID = parent?.id
      draft = ForumDrafts.shared.answers[key] ?? start
    case .edit(let answer):
      key = nil
      draft = AnswerDraft(editing: answer)
    }
  }

  var editing: Bool {
    if case .edit = mode { return true }
    return false
  }

  var busy: Bool { sending || uploading > 0 }

  func add(_ data: Data) async {
    guard draft.mediaIDs.count < ForumLimits.answerPhotos else { return }
    guard let jpeg = ForumPhoto.prepare(data) else {
      problems[.photos] = ForumRefusal.image
      return
    }
    uploading += 1
    defer { uploading -= 1 }
    do {
      let upload: ForumMediaUpload = try await API.fetch(CommunityAPI.uploadMedia(jpeg))
      ForumDrafts.shared.previews[upload.media_id] = jpeg
      draft.mediaIDs.append(upload.media_id)
      problems[.photos] = nil
    } catch {
      let refusal = ForumRefusal(error)
      problems[.photos] = refusal.phrase
      if refusal.sanction { self.refusal = refusal }
    }
  }

  func send() async -> Bool {
    problems = draft.problems()
    refusal = nil
    guard problems.isEmpty, !busy else { return false }
    sending = true
    defer { sending = false }
    do {
      if case .edit(let answer) = mode {
        let _: ForumAnswer = try await API.fetch(try CommunityAPI.editAnswer(answer.id, draft))
      } else {
        let _: ForumAnswer = try await API.fetch(try CommunityAPI.answer(postID, draft))
      }
      if let key { ForumDrafts.shared.answers[key] = nil }
      for id in draft.mediaIDs { ForumDrafts.shared.previews[id] = nil }
      return true
    } catch {
      let refusal = ForumRefusal(error)
      self.refusal = refusal
      if refusal.field != .form { problems[refusal.field] = refusal.phrase }
      return false
    }
  }
}

struct AnswerComposer: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  @StateObject private var model: AnswerComposerModel
  @State private var picked = [PhotosPickerItem]()
  let sent: () -> Void

  init(postID: String, mode: AnswerSheet, sent: @escaping () -> Void) {
    _model = StateObject(wrappedValue: AnswerComposerModel(postID: postID, mode: mode))
    self.sent = sent
  }

  private var replyingTo: String? {
    guard case .new(let parent) = model.mode, let parent else { return nil }
    let name =
      parent.ai ? "PlantVision" : (parent.author?.nickname ?? s.t("Plant grower", "Цветовод"))
    return s.t("Replying to ", "Ответ для ") + name
  }

  var body: some View {
    Form {
      if let replyingTo {
        Label(replyingTo, systemImage: "arrowshape.turn.up.left").font(.subheadline.bold())
      }
      Section {
        TextField(
          s.t("Explain what to do…", "Объясните, что делать…"), text: $model.draft.body,
          axis: .vertical
        )
        .lineLimit(3...10)
        FieldNote(phrase: model.problems[.body])
        TextField(
          s.t("Steps, one per line", "Шаги, по одному на строку"), text: $model.draft.steps,
          axis: .vertical
        )
        .lineLimit(2...8)
        FieldNote(phrase: model.problems[.steps])
        Picker(s.t("Add a diagnosis", "Указать диагноз"), selection: $model.draft.diagnosis) {
          Text(s.t("Not sure", "Не знаю")).tag(String?.none)
          ForEach(ForumLabels.diagnosisKeys, id: \.self) { key in
            Text(s.t(ForumLabels.condition(key))).tag(Optional(key))
          }
        }
      }
      if !model.editing { photos }
      if let refusal = model.refusal {
        Label(s.t(refusal.phrase), systemImage: "exclamationmark.triangle")
          .font(.subheadline.bold()).foregroundStyle(danger)
      }
    }
    .navigationTitle(model.editing ? s.t("Edit", "Редактировать") : s.t("Answer", "Ответ"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button(s.t("Close", "Закрыть")) { dismiss() }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button(model.editing ? s.t("Save", "Сохранить") : s.t("Send", "Отправить")) {
          Task { if await model.send() { sent() } }
        }
        .disabled(model.busy)
      }
    }
    .onChange(of: picked) { _, items in
      guard !items.isEmpty else { return }
      picked = []
      Task {
        for item in items {
          if let data = try? await item.loadTransferable(type: Data.self) { await model.add(data) }
        }
      }
    }
    .interactiveDismissDisabled(model.sending)
  }

  private var photos: some View {
    let add = s.t("Add a photo", "Добавить фото")
    return Section {
      ComposerPhotos(ids: model.draft.mediaIDs) { id in model.draft.mediaIDs.removeAll { $0 == id } }
      if model.uploading > 0 { ProgressView() }
      if model.draft.mediaIDs.count < ForumLimits.answerPhotos {
        PhotosPicker(
          selection: $picked,
          maxSelectionCount: ForumLimits.answerPhotos - model.draft.mediaIDs.count,
          matching: .images
        ) {
          Label(add, systemImage: "photo.badge.plus")
        }
      }
      FieldNote(phrase: model.problems[.photos])
    }
  }
}
