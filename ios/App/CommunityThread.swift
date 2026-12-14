import SwiftUI

/// One post and its answers, with every action on them.
@MainActor
final class ForumThreadModel: ObservableObject {
  let id: String
  @Published private(set) var post: ForumPost?
  @Published private(set) var failure: ForumRefusal?
  @Published private(set) var busy = false

  init(id: String) { self.id = id }

  func load() async {
    do {
      post = try await API.fetch(CommunityAPI.post(id))
      failure = nil
    } catch {
      if !CommunityFeedModel.cancelled(error) { failure = ForumRefusal(error) }
    }
  }

  func toggleLike() async -> ForumRefusal? {
    guard let current = post else { return nil }
    let before = current.likeState
    let next = before.toggled()
    post?.likeState = next
    do {
      let reply: ForumLikeReply = try await API.fetch(try CommunityAPI.like(id, next.liked))
      post?.likeState = LikeState(liked: reply.liked, count: reply.like_count)
      return nil
    } catch {
      post?.likeState = before
      return ForumRefusal(error)
    }
  }

  /// Like or "not helpful" on an answer, shown at once and rolled back if refused.
  func react(_ answer: ForumAnswer, _ reaction: String) async -> ForumRefusal? {
    let before = answer.reactionState
    let next = before.tapping(reaction)
    update(answer.id) { $0.reactionState = next }
    do {
      let reply: ForumReactionReply = try await API.fetch(
        try CommunityAPI.react(answer.id, next.mine))
      update(answer.id) {
        $0.reactionState = ReactionState(
          mine: reply.reaction, likes: reply.like_count ?? next.likes,
          notHelpful: reply.not_helpful_count ?? next.notHelpful)
      }
      return nil
    } catch {
      update(answer.id) { $0.reactionState = before }
      return ForumRefusal(error)
    }
  }

  func accept(_ answer: ForumAnswer) async -> ForumRefusal? {
    await perform(try CommunityAPI.accept(id, answer.accepted == true ? nil : answer.id))
  }

  func deletePost() async -> ForumRefusal? {
    await perform(CommunityAPI.deletePost(id), reload: false)
  }

  func deleteAnswer(_ answer: ForumAnswer) async -> ForumRefusal? {
    await perform(CommunityAPI.deleteAnswer(answer.id))
  }

  func report(_ target: ForumTarget, _ reason: ReportReason) async -> ForumRefusal? {
    await perform(try CommunityAPI.report(target, reason), reload: false)
  }

  /// Blocks the author; their posts and answers leave the lists at once.
  func block(_ target: ForumTarget) async -> ForumRefusal? {
    busy = true
    defer { busy = false }
    do {
      let reply: ForumBlockReply = try await API.fetch(try CommunityAPI.block(target))
      CommunityBlocklist.shared.add(author: target.author, block: reply.block_id)
      return nil
    } catch {
      return ForumRefusal(error)
    }
  }

  private func perform(_ request: @autoclosure () throws -> URLRequest, reload: Bool = true) async
    -> ForumRefusal?
  {
    busy = true
    defer { busy = false }
    do {
      try await API.send(try request())
      if reload { await load() }
      return nil
    } catch {
      return ForumRefusal(error)
    }
  }

  private func update(_ answerID: String, _ change: (inout ForumAnswer) -> Void) {
    guard var answers = post?.answers, let i = answers.firstIndex(where: { $0.id == answerID })
    else { return }
    change(&answers[i])
    post?.answers = answers
  }
}

/// What the answer sheet is for.
enum AnswerSheet: Identifiable {
  case new(parent: ForumAnswer?)
  case edit(ForumAnswer)
  var id: String {
    switch self {
    case .new(let parent): return "new" + (parent?.id ?? "")
    case .edit(let answer): return "edit" + answer.id
    }
  }
}

enum ThreadSheet: Identifiable {
  case answer(AnswerSheet)
  case editPost(ForumPost)
  case update(ForumPost)
  var id: String {
    switch self {
    case .answer(let sheet): return sheet.id
    case .editPost(let post): return "edit" + post.id
    case .update(let post): return "update" + post.id
    }
  }
}

struct ForumThreadView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  @StateObject private var model: ForumThreadModel
  @ObservedObject private var blocks = CommunityBlocklist.shared
  @State private var spaces = [ForumSpace]()
  @State private var sheet: ThreadSheet?
  @State private var note: String?
  @State private var confirm: ThreadConfirm?
  @State private var route: ForumRoute?

  init(postID: String) {
    _model = StateObject(wrappedValue: ForumThreadModel(id: postID))
  }

  private var answers: [ForumAnswer] {
    ForumList.answers(model.post?.answers ?? [], blocked: blocks.authors)
  }

  var body: some View {
    content
      .navigationTitle(s.t(ForumLabels.space(model.post?.space, in: spaces)))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .topBarTrailing) { postMenu } }
      .bottomBar { answerBar }
      .task {
        guard !s.demo else { return }
        await model.load()
        CommunityActivity.shared.markSeen(post: model.id)
        if let reply: ForumSpaces = try? await API.fetch(CommunityAPI.spaces()) {
          spaces = reply.items
        }
      }
      .refreshable { await model.load() }
      .onChange(of: session.signedIn) { _, _ in Task { await model.load() } }
      .onChange(of: blocks.authors) { _, authors in
        if let token = model.post?.author?.author_token, authors.contains(token) { dismiss() }
      }
      .sheet(item: $sheet) { sheetView($0) }
      .navigationDestination(item: $route) { ForumRouteView(route: $0) }
      .confirmationDialog(
        confirm?.title(s) ?? "", isPresented: Binding(
          get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
        titleVisibility: .visible, presenting: confirm
      ) { action in
        Button(action.button(s), role: .destructive) { run(action) }
        Button(s.t("Cancel", "Отмена"), role: .cancel) {}
      }
      .alert(
        s.t("Community", "Сообщество"),
        isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })
      ) {
        Button("OK") { note = nil }
      } message: {
        Text(note ?? "")
      }
  }

  @ViewBuilder private var content: some View {
    if let post = model.post {
      List {
        Section {
          ForumPostHeader(
            post: post, spaces: spaces, guest: !session.signedIn, like: like,
            update: { sheet = .update(post) }, open: { route = $0 })
        }
        Section {
          if answers.isEmpty {
            Text(s.t("No answers yet", "Пока без ответов")).font(.subheadline)
          }
          ForEach(answers) { answer in
            ForumAnswerRow(
              post: post, answer: answer, guest: !session.signedIn, signedIn: session.signedIn,
              act: { act($0, answer) }, open: { route = $0 })
          }
        } header: {
          Text(s.t(ForumLabels.answers(post.answer_count ?? answers.count))).font(.headline)
        }
      }
      .listStyle(.insetGrouped)
    } else if let failure = model.failure {
      StateNote(
        icon: "exclamationmark.bubble", text: s.t(failure.phrase),
        action: s.t("Try again", "Повторить")
      ) { Task { await model.load() } }
    } else {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  // MARK: answer bar

  @ViewBuilder private var answerBar: some View {
    if let post = model.post {
      if post.locked == true {
        Label(
          s.t("Answers are closed on this post.", "Ответы на эту публикацию закрыты."),
          systemImage: "lock"
        )
        .font(.subheadline.bold()).padding(12).frame(maxWidth: .infinity).glass(corner: 28)
        .padding(.horizontal, Metrics.gap).padding(.bottom, 6)
      } else {
        ActionBar {
          Button {
            Task {
              guard await session.requireAccount(.answer) else { return }
              sheet = .answer(.new(parent: nil))
            }
          } label: {
            Label(
              session.signedIn
                ? s.t("Explain what to do…", "Объясните, что делать…")
                : s.t("Sign in to answer", "Войдите, чтобы ответить"),
              systemImage: session.signedIn ? "square.and.pencil" : "lock"
            )
            .frame(maxWidth: .infinity)
            .foregroundStyle(session.signedIn ? Color.primary : Color.gray)
          }
          .glassButton(prominent: session.signedIn)
        }
      }
    }
  }

  // MARK: post menu

  @ViewBuilder private var postMenu: some View {
    if let post = model.post, session.signedIn {
      Menu {
        if post.mine {
          Button {
            sheet = .editPost(post)
          } label: {
            Label(s.t("Edit", "Редактировать"), systemImage: "pencil")
          }
          if post.postKind != "tip" {
            Button {
              sheet = .update(post)
            } label: {
              Label(s.t("Post an update", "Добавить обновление"), systemImage: "arrow.uturn.forward")
            }
          }
          Button(role: .destructive) {
            confirm = .deletePost
          } label: {
            Label(s.t("Delete post", "Удалить публикацию"), systemImage: "trash")
          }
        } else {
          ForumReportMenu { reason in act(.report(reason), nil) }
          Button(role: .destructive) {
            confirm = .block(.post(post))
          } label: {
            Label(s.t("Block author", "Заблокировать автора"), systemImage: "hand.raised")
          }
        }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .accessibilityLabel(s.t("More", "Ещё"))
    }
  }

  // MARK: actions

  private func like() {
    Task {
      guard await session.requireAccount(.like), model.post?.likable == true else { return }
      if let refusal = await model.toggleLike() { note = s.t(refusal.phrase) }
    }
  }

  private func act(_ action: AnswerAction, _ answer: ForumAnswer?) {
    Task {
      let refusal: ForumRefusal?
      switch action {
      case .like, .notHelpful:
        guard let answer, await session.requireAccount(.like) else { return }
        refusal = await model.react(answer, action == .like ? "like" : "not_helpful")
      case .reply:
        guard let answer, await session.requireAccount(.answer) else { return }
        sheet = .answer(.new(parent: answer))
        return
      case .accept:
        guard let answer else { return }
        refusal = await model.accept(answer)
      case .edit:
        guard let answer else { return }
        sheet = .answer(.edit(answer))
        return
      case .delete:
        guard let answer else { return }
        confirm = .deleteAnswer(answer)
        return
      case .block:
        guard let answer else { return }
        confirm = .block(.answer(answer))
        return
      case .report(let reason):
        guard await session.requireAccount(.general) else { return }
        let target = answer.map(ForumTarget.answer) ?? model.post.map(ForumTarget.post)
        guard let target else { return }
        refusal = await model.report(target, reason)
        if refusal == nil {
          note = s.t("Thanks. A moderator will look at it.", "Спасибо. Модератор посмотрит.")
        }
      }
      if let refusal { note = s.t(refusal.phrase) }
    }
  }

  private func run(_ action: ThreadConfirm) {
    Task {
      switch action {
      case .deletePost:
        if let refusal = await model.deletePost() {
          note = s.t(refusal.phrase)
        } else {
          dismiss()
        }
      case .deleteAnswer(let answer):
        if let refusal = await model.deleteAnswer(answer) { note = s.t(refusal.phrase) }
      case .block(let target):
        if let refusal = await model.block(target) {
          note = s.t(refusal.phrase)
        } else if target.type == "answer" {
          await model.load()
        }
      }
    }
  }

  @ViewBuilder private func sheetView(_ sheet: ThreadSheet) -> some View {
    switch sheet {
    case .answer(let mode):
      NavigationStack {
        AnswerComposer(postID: model.id, mode: mode) {
          self.sheet = nil
          Task { await model.load() }
        }
      }
      .presentationDetents([.medium, .large])
      .signInGate()
    case .editPost(let post):
      NavigationStack {
        ForumComposer(mode: .edit(post)) { _ in
          self.sheet = nil
          Task { await model.load() }
        }
      }
      .signInGate()
    case .update(let post):
      NavigationStack {
        ForumComposer(mode: .update(parent: post.id)) { _ in
          self.sheet = nil
          Task { await model.load() }
        }
      }
      .signInGate()
    }
  }
}

enum ThreadConfirm: Identifiable {
  case deletePost
  case deleteAnswer(ForumAnswer)
  case block(ForumTarget)
  var id: String {
    switch self {
    case .deletePost: return "deletePost"
    case .deleteAnswer(let answer): return "delete" + answer.id
    case .block(let target): return "block" + target.id
    }
  }
  @MainActor func title(_ s: Store) -> String {
    switch self {
    case .deletePost: return s.t("Delete this post and its photos?", "Удалить публикацию и её фото?")
    case .deleteAnswer: return s.t("Delete this answer?", "Удалить этот ответ?")
    case .block:
      return s.t(
        "Hide this person's posts and answers from you everywhere? You can undo this later.",
        "Скрыть публикации и ответы этого человека везде? Это можно будет отменить.")
    }
  }
  @MainActor func button(_ s: Store) -> String {
    switch self {
    case .deletePost: return s.t("Delete post", "Удалить публикацию")
    case .deleteAnswer: return s.t("Delete answer", "Удалить ответ")
    case .block: return s.t("Block author", "Заблокировать автора")
    }
  }
}

enum AnswerAction: Equatable {
  case like, notHelpful, reply, accept, edit, delete, block
  case report(ReportReason)
}

/// The report reasons, as a submenu. No free text is sent.
struct ForumReportMenu: View {
  @EnvironmentObject var s: Store
  let pick: (ReportReason) -> Void
  var body: some View {
    Menu {
      ForEach(ReportReason.allCases) { reason in
        Button(s.t(reason.label)) { pick(reason) }
      }
    } label: {
      Label(s.t("Report", "Пожаловаться"), systemImage: "flag")
    }
  }
}

/// The post at the top of a thread.
struct ForumPostHeader: View {
  @EnvironmentObject var s: Store
  let post: ForumPost
  let spaces: [ForumSpace]
  let guest: Bool
  let like: () -> Void
  let update: () -> Void
  let open: (ForumRoute) -> Void

  private var meta: String {
    var parts = [String]()
    if post.postKind != "question" { parts.append(s.t(ForumLabels.kind(post.kind))) }
    if post.edited_at != nil { parts.append(s.t("edited", "изменено")) }
    return parts.joined(separator: ", ")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top) {
        ForumByline(author: post.author, time: post.created_at, detail: meta, open: open)
        Spacer(minLength: 8)
        if let status = ForumLabels.threadStatus(post) { ForumStatusBadge(status: status) }
      }
      Text(s.t(ForumLabels.title(post))).font(.title3.bold())
      if let body = post.body, !body.isEmpty { Text(body).textSelection(.enabled) }
      tags
      if let media = post.media, !media.isEmpty { ForumPhotoStrip(media: media) }
      if let verdict = ForumLabels.verdict(post.ai) {
        VStack(alignment: .leading, spacing: 4) {
          Label(s.t(verdict), systemImage: "sparkles").font(.subheadline.bold())
          Text(
            s.t(
              "An automatic estimate from the photo. Compare it with the answers below.",
              "Автоматическая оценка по фото. Сверьте её с ответами ниже.")
          ).font(.caption.bold())
        }.card(corner: Metrics.control)
      }
      links
      HStack(spacing: 18) {
        Button(action: like) {
          ForumCount(
            icon: post.liked_by_me == true ? "heart.fill" : "heart", count: post.like_count ?? 0,
            active: post.liked_by_me == true, locked: guest)
        }
        .buttonStyle(.borderless)
        .disabled(post.mine)
        .accessibilityLabel(s.t("Like", "Нравится"))
        ForumCount(icon: "bubble.left", count: post.answer_count ?? 0, locked: guest)
        Spacer()
        if post.mine && post.postKind != "tip" {
          Button(s.t("Post an update", "Добавить обновление"), action: update)
            .buttonStyle(.borderless).font(.subheadline.bold())
        }
      }
    }
    .padding(.vertical, 4)
  }

  @ViewBuilder private var tags: some View {
    let species = (post.species ?? "").trimmingCharacters(in: .whitespaces)
    if !species.isEmpty || post.condition != nil {
      HStack(spacing: 8) {
        if !species.isEmpty { Chip(text: species, icon: "leaf") }
        if let condition = post.condition {
          Chip(text: s.t(ForumLabels.condition(condition)), icon: "cross.case", tint: .orange)
        }
      }
    }
  }

  @ViewBuilder private var links: some View {
    if let parent = post.parent_post_id {
      Button {
        open(.post(parent))
      } label: {
        Label(s.t("Original question", "Исходный вопрос"), systemImage: "arrow.uturn.backward")
          .font(.subheadline.bold())
      }
      .buttonStyle(.borderless)
    }
    ForEach(post.recovery_updates ?? []) { update in
      Button {
        open(.post(update.id))
      } label: {
        Label(
          s.t("Update: ", "Обновление: ") + [update.title ?? "", s.ago(update.created_at)]
            .filter { !$0.isEmpty }.joined(separator: ", "),
          systemImage: "arrow.uturn.forward"
        ).font(.subheadline.bold())
      }
      .buttonStyle(.borderless)
    }
  }
}

/// One answer: author, marks, body, steps, diagnosis, photos and actions.
struct ForumAnswerRow: View {
  @EnvironmentObject var s: Store
  let post: ForumPost
  let answer: ForumAnswer
  let guest: Bool
  let signedIn: Bool
  let act: (AnswerAction) -> Void
  let open: (ForumRoute) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if answer.visible {
        visibleAnswer
      } else {
        Text(s.t("This answer was removed.", "Этот ответ удалён.")).font(.subheadline)
      }
    }
    .padding(.leading, CGFloat(min(answer.depth ?? 0, 2)) * 18)
    .padding(.vertical, 4)
    .listRowBackground(background)
  }

  private var background: Color? {
    if !answer.visible { return nil }
    if answer.ai { return soft }
    if answer.accepted == true { return leaf.opacity(0.14) }
    return nil
  }

  @ViewBuilder private var visibleAnswer: some View {
    HStack(alignment: .top) {
      ForumByline(
        author: answer.author, ai: answer.ai, time: answer.created_at,
        detail: answer.edited_at != nil ? s.t("edited", "изменено") : nil, open: open)
      Spacer(minLength: 8)
      menu
    }
    marks
    if let body = answer.body, !body.isEmpty { Text(body).textSelection(.enabled) }
    if answer.ai, let diagnosis = answer.diagnosis {
      Text(s.t(ForumLabels.condition(diagnosis))).font(.headline)
    }
    steps
    if !answer.ai, let diagnosis = answer.diagnosis {
      Chip(
        text: s.t("Diagnosis: ", "Диагноз: ") + s.t(ForumLabels.condition(diagnosis)),
        icon: "cross.case")
    }
    if let media = answer.media, !media.isEmpty { ForumPhotoStrip(media: media, height: 96) }
    actions
  }

  @ViewBuilder private var marks: some View {
    let accepted = answer.accepted == true
    let verified = answer.verified == true
    if accepted || verified {
      let text = [
        accepted ? s.t("Solution", "Решение") : nil,
        verified ? s.t("Expert-checked", "Проверено экспертом") : nil,
      ].compactMap { $0 }.joined(separator: ", ")
      Label(text, systemImage: accepted ? "checkmark.seal.fill" : "checkmark.shield")
        .font(.subheadline.bold())
        .labelStyle(TintedIconLabel())
    }
  }

  @ViewBuilder private var steps: some View {
    if let steps = answer.steps, !steps.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(index + 1).").bold()
            Text(step)
          }
        }
      }
    }
  }

  private var actions: some View {
    let state = answer.reactionState
    return HStack(spacing: 16) {
      Button {
        act(.like)
      } label: {
        ForumCount(
          icon: state.mine == "like" ? "heart.fill" : "heart", count: state.likes,
          active: state.mine == "like", locked: guest)
      }
      .disabled(answer.mine)
      .accessibilityLabel(s.t("Like", "Нравится"))
      Button {
        act(.notHelpful)
      } label: {
        ForumCount(
          icon: state.mine == "not_helpful" ? "hand.thumbsdown.fill" : "hand.thumbsdown",
          count: state.notHelpful, active: state.mine == "not_helpful", activeTint: .orange,
          locked: guest)
      }
      .disabled(answer.mine)
      .accessibilityLabel(s.t("Not helpful", "Не помогло"))
      if post.locked != true {
        Button {
          act(.reply)
        } label: {
          Text(s.t("Reply", "Ответить")).font(.subheadline.bold())
            .foregroundStyle(guest ? Color.gray : Color.primary)
        }
      }
      Spacer()
      if post.mine && !answer.mine && (answer.depth ?? 0) == 0 {
        Button {
          act(.accept)
        } label: {
          Label(
            answer.accepted == true ? s.t("Accepted", "Принят") : s.t("Accept", "Принять"),
            systemImage: answer.accepted == true ? "checkmark.circle.fill" : "checkmark.circle"
          ).font(.subheadline.bold())
        }
      }
    }
    .buttonStyle(.borderless)
  }

  /// Own answers: edit and delete. Other people's (not PlantVision's): report and block,
  /// which a guest never sees.
  @ViewBuilder private var menu: some View {
    if signedIn && (answer.mine || !answer.ai) {
      Menu {
        if answer.mine {
          Button {
            act(.edit)
          } label: {
            Label(s.t("Edit", "Редактировать"), systemImage: "pencil")
          }
          Button(role: .destructive) {
            act(.delete)
          } label: {
            Label(s.t("Delete answer", "Удалить ответ"), systemImage: "trash")
          }
        } else {
          ForumReportMenu { act(.report($0)) }
          Button(role: .destructive) {
            act(.block)
          } label: {
            Label(s.t("Block author", "Заблокировать автора"), systemImage: "hand.raised")
          }
        }
      } label: {
        Image(systemName: "ellipsis").padding(8).contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(s.t("More", "Ещё"))
    }
  }
}

/// A label whose icon takes the brand tint while the text stays in the label colour.
struct TintedIconLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.icon.foregroundStyle(leaf)
      configuration.title
    }
  }
}
