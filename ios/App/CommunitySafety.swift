import SwiftUI

// Blocked authors, moderation notices with appeals, the member's activity and helper
// profiles. All need an account except a helper profile.

/// New answers on the member's posts, replies to their answers and their accepted
/// answers (`GET /api/community/activity`). There is no push on iPhone: the app calls
/// `refresh()` when it becomes active and when Community opens.
@MainActor
final class CommunityActivity: ObservableObject {
  static let shared = CommunityActivity()

  @Published private(set) var items = [ForumActivityItem]()
  @Published private(set) var unread = 0
  private var ledger: ActivityLedger
  private let demo: Bool
  private static let storeKey = "community.activity"

  init() {
    #if DEBUG
      demo = ProcessInfo.processInfo.arguments.contains("-UITest")
    #else
      demo = false
    #endif
    // Only times and answer ids are kept: no account or token.
    if let data = UserDefaults.standard.data(forKey: Self.storeKey),
      let saved = try? JSONDecoder().decode(ActivityLedger.self, from: data)
    {
      ledger = saved
    } else {
      ledger = ActivityLedger()
    }
  }

  /// Asks the server for new activity. A guest has none.
  func refresh(signedIn: Bool = true) async {
    guard !demo, signedIn else {
      items = []
      unread = 0
      return
    }
    do {
      let reply: ForumActivity = try await API.fetch(CommunityAPI.activity(since: 0))
      items = reply.items
      count()
    } catch APIError.signInRequired {
      items = []
      unread = 0
    } catch {
      // Offline or refused: the last count stays until the next refresh.
    }
  }

  /// The member opened a thread: its new answers are read.
  func markSeen(post: String) {
    ledger.markSeen(post: post, in: items)
    count()
  }

  func markAllSeen() {
    ledger.markAll(items)
    count()
  }

  var unreadItems: [ForumActivityItem] { ledger.unread(items) }

  private func count() {
    unread = ledger.unread(items).count
    if !demo, let data = try? JSONEncoder().encode(ledger) {
      UserDefaults.standard.set(data, forKey: Self.storeKey)
    }
  }
}

struct ForumActivityView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @ObservedObject private var activity = CommunityActivity.shared

  var body: some View {
    List {
      if activity.items.isEmpty {
        StateNote(
          icon: "bell",
          text: s.t(
            "No new answers to your posts yet.", "Новых ответов на ваши публикации пока нет."))
      }
      ForEach(activity.items) { item in
        NavigationLink(value: ForumRoute.post(item.post_id)) {
          HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.type == "answer_accepted" ? "checkmark.seal" : "bubble.left")
              .foregroundStyle(leaf)
            VStack(alignment: .leading, spacing: 4) {
              Text(s.t(ForumLabels.activity(item)))
                .fontWeight(activity.unreadItems.contains(item) ? .bold : .regular)
              Text(s.ago(item.created_at)).font(.caption.bold())
            }
          }
        }
      }
    }
    .navigationTitle(s.t("Answers to my posts", "Ответы на мои посты"))
    .toolbar {
      if activity.unread > 0 {
        ToolbarItem(placement: .topBarTrailing) {
          Button(s.t("Mark all read", "Прочитать все")) { activity.markAllSeen() }
        }
      }
    }
    .task { await activity.refresh(signedIn: session.signedIn) }
    .refreshable { await activity.refresh(signedIn: session.signedIn) }
  }
}

// MARK: blocked authors

struct BlockedAuthorsView: View {
  @EnvironmentObject var s: Store
  @State private var blocks = [CommunityBlock]()
  @State private var loaded = false
  @State private var failure: ForumRefusal?
  @State private var unblocking: CommunityBlock?

  var body: some View {
    List {
      if let failure {
        StateNote(icon: "wifi.exclamationmark", text: s.t(failure.phrase))
      } else if loaded && blocks.isEmpty {
        StateNote(
          icon: "hand.raised", text: s.t("You haven't blocked any authors.", "Вы не блокировали авторов."))
      }
      ForEach(blocks) { block in
        HStack {
          Label(name(block), systemImage: "person.crop.circle.badge.xmark")
          Spacer()
          Button(s.t("Unblock", "Разблокировать")) { unblocking = block }
            .buttonStyle(.borderless)
        }
        .swipeActions {
          Button(s.t("Unblock", "Разблокировать")) { unblocking = block }.tint(leaf)
        }
      }
    }
    .navigationTitle(s.t("Blocked authors", "Заблокированные авторы"))
    .task { await load() }
    .refreshable { await load() }
    .confirmationDialog(
      unblocking.map { s.t("Unblock \(name($0))?", "Разблокировать \(name($0))?") } ?? "",
      isPresented: Binding(get: { unblocking != nil }, set: { if !$0 { unblocking = nil } }),
      titleVisibility: .visible, presenting: unblocking
    ) { block in
      Button(s.t("Unblock", "Разблокировать")) { Task { await unblock(block) } }
      Button(s.t("Cancel", "Отмена"), role: .cancel) {}
    }
  }

  private func name(_ block: CommunityBlock) -> String {
    let nick = (block.nickname ?? "").trimmingCharacters(in: .whitespaces)
    return nick.isEmpty ? s.t("Unknown author", "Неизвестный автор") : nick
  }

  private func load() async {
    guard !s.demo else {
      loaded = true
      return
    }
    do {
      let reply: CommunityBlocks = try await API.fetch(CommunityAPI.blocks())
      blocks = reply.items
      failure = nil
    } catch {
      if !CommunityFeedModel.cancelled(error) { failure = ForumRefusal(error) }
    }
    loaded = true
  }

  private func unblock(_ block: CommunityBlock) async {
    do {
      try await API.send(CommunityAPI.unblock(block.block_id))
      CommunityBlocklist.shared.remove(block: block.block_id)
      blocks.removeAll { $0.block_id == block.block_id }
    } catch {
      failure = ForumRefusal(error)
    }
  }
}

// MARK: moderation notices

struct ModerationNoticesView: View {
  @EnvironmentObject var s: Store
  @State private var notices: ModNotices?
  @State private var failure: ForumRefusal?
  @State private var appealing: ModNotice?
  @State private var note: String?
  @State private var route: ForumRoute?

  var body: some View {
    List {
      if let sanction = notices?.active_sanction {
        Label(
          s.t(ForumLabels.sanction(sanction, until: s.moment(sanction.until))),
          systemImage: "hand.raised"
        )
        .font(.subheadline.bold())
        .listRowBackground(danger.opacity(0.12))
      }
      if let failure {
        StateNote(icon: "wifi.exclamationmark", text: s.t(failure.phrase))
      } else if notices?.items.isEmpty == true {
        StateNote(
          icon: "checkmark.shield",
          text: s.t("No moderation decisions about you.", "Модераторы не принимали решений о вас."))
      } else if notices == nil {
        ProgressView().frame(maxWidth: .infinity)
      }
      ForEach(notices?.items ?? []) { notice in row(notice) }
    }
    .navigationTitle(s.t("Moderation notices", "Решения модераторов"))
    .navigationDestination(item: $route) { ForumRouteView(route: $0) }
    .task { await load() }
    .refreshable { await load() }
    .sheet(item: $appealing) { notice in
      NavigationStack {
        AppealSheet(notice: notice) { sent in
          appealing = nil
          if sent {
            note = s.t("Appeal sent.", "Апелляция отправлена.")
            Task { await load() }
          }
        }
      }
      .presentationDetents([.medium, .large])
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

  private func row(_ notice: ModNotice) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(s.t(ForumLabels.modHeading(notice))).font(.headline)
      if let title = notice.post_title, !title.isEmpty { Text("“\(title)”") }
      Text(meta(notice)).font(.caption.bold())
      HStack(spacing: 20) {
        if notice.can_appeal == true {
          Button(s.t("Appeal", "Обжаловать")) { appealing = notice }
        }
        if let post = notice.post_id, notice.action != "remove" {
          Button(s.t("Open", "Открыть")) { route = .post(post) }
        }
      }
      .font(.subheadline.bold())
      .buttonStyle(.borderless)
    }
    .padding(.vertical, 4)
  }

  private func meta(_ notice: ModNotice) -> String {
    [
      s.ago(notice.created_at),
      notice.automatic == true ? s.t("automatic", "автоматически") : nil,
      ForumLabels.appealState(notice.appeal_state).map { s.t($0) },
    ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
  }

  private func load() async {
    guard !s.demo else {
      notices = ModNotices(items: [])
      return
    }
    do {
      notices = try await API.fetch(CommunityAPI.notices())
      failure = nil
    } catch {
      if !CommunityFeedModel.cancelled(error) { failure = ForumRefusal(error) }
    }
  }
}

struct AppealSheet: View {
  @EnvironmentObject var s: Store
  let notice: ModNotice
  let done: (Bool) -> Void
  @State private var text = ""
  @State private var sending = false
  @State private var refusal: ForumRefusal?

  var body: some View {
    Form {
      Section {
        Text(
          s.t(
            "Tell the moderators why this decision is wrong. You can appeal each decision once, and a different moderator reviews it.",
            "Объясните модераторам, почему решение неверно. Каждое решение можно обжаловать один раз, и рассмотрит его другой модератор."
          ))
        TextField(
          s.t("Your message (optional)", "Ваше сообщение (необязательно)"), text: $text,
          axis: .vertical
        )
        .lineLimit(3...8)
        Text("\(text.count) / \(ForumLimits.appeal)").font(.caption.bold())
        if let refusal {
          Label(s.t(refusal.phrase), systemImage: "exclamationmark.triangle")
            .font(.subheadline.bold()).foregroundStyle(danger)
        }
      }
    }
    .navigationTitle(s.t("Appeal", "Обжаловать"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button(s.t("Cancel", "Отмена")) { done(false) }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button(s.t("Send appeal", "Отправить")) { Task { await send() } }
          .disabled(sending || text.count > ForumLimits.appeal)
      }
    }
  }

  private func send() async {
    sending = true
    defer { sending = false }
    do {
      let _: ModAppealReply = try await API.fetch(
        try CommunityAPI.appeal(notice.action_id, text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
      done(true)
    } catch {
      refusal = ForumRefusal(error)
    }
  }
}

// MARK: helper profiles and achievements

/// A member's level, helper stats and achievements. `token` nil shows the signed-in
/// member's own (`/me/achievements`).
struct HelperProfileView: View {
  @EnvironmentObject var s: Store
  let token: String?
  @State private var profile: HelperProfile?
  @State private var failure: ForumRefusal?

  var body: some View {
    List {
      if let profile {
        Section { header(profile) }
        Section(
          s.t(
            "Achievements: \(profile.earned ?? 0) of \(profile.total ?? 0)",
            "Достижения: \(profile.earned ?? 0) из \(profile.total ?? 0)")
        ) {
          ForEach(profile.achievements ?? []) { AchievementRow(achievement: $0) }
        }
      } else if let failure {
        StateNote(icon: "wifi.exclamationmark", text: s.t(failure.phrase))
      } else {
        ProgressView().frame(maxWidth: .infinity)
      }
    }
    .navigationTitle(
      token == nil ? s.t("My achievements", "Мои достижения") : s.t("Helper profile", "Профиль помощника")
    )
    .task { await load() }
  }

  private func header(_ profile: HelperProfile) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        ForumAvatar(
          author: ForumAuthor(
            nickname: profile.nickname, author_token: profile.author_token,
            avatar_version: profile.avatar_version), size: 56)
        VStack(alignment: .leading, spacing: 2) {
          Text(profile.nickname ?? "").font(.title3.bold())
          Text(
            s.t(
              "\(s.t(ForumLabels.level(profile.level))), level \(profile.level ?? 1)",
              "\(s.t(ForumLabels.level(profile.level))), уровень \(profile.level ?? 1)")
          ).font(.subheadline.bold())
        }
      }
      Text(levelLine(profile)).font(.subheadline)
      HStack(spacing: 8) {
        stat(profile.stats?.accepted_answers, s.t("accepted", "принято"))
        stat(profile.stats?.plants_saved, s.t("plants saved", "спасли"))
        stat(profile.stats?.labels_taught, s.t("labels taught", "меток для ИИ"))
      }
    }
    .padding(.vertical, 4)
  }

  private func levelLine(_ profile: HelperProfile) -> String {
    let leaves = profile.leaves ?? 0
    guard let next = profile.next_level_leaves else {
      return s.t("Highest level reached", "Достигнут высший уровень")
    }
    let nextName = s.t(ForumLabels.level((profile.level ?? 1) + 1))
    let left = max(0, next - leaves)
    return s.t("\(left) leaves to \(nextName)", "ещё \(left) листиков до уровня «\(nextName)»")
  }

  private func stat(_ value: Int?, _ label: String) -> some View {
    VStack(spacing: 2) {
      Text(String(value ?? 0)).font(.title3.bold())
      Text(label).font(.caption.bold()).multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .card(corner: Metrics.control)
  }

  private func load() async {
    guard !s.demo else { return }
    do {
      if let token {
        profile = try await API.fetch(CommunityAPI.helper(token))
      } else {
        profile = try await API.fetch(CommunityAPI.myAchievements())
      }
      failure = nil
    } catch {
      if !CommunityFeedModel.cancelled(error) { failure = ForumRefusal(error) }
    }
  }
}

struct AchievementRow: View {
  @EnvironmentObject var s: Store
  let achievement: AchievementProgress

  var body: some View {
    let info = ForumLabels.achievement(achievement.key)
    let tiers = achievement.tiers ?? []
    let earned = achievement.earned_tiers ?? 0
    let next = tiers.first { $0.awarded_at == nil }
    return HStack(alignment: .top, spacing: 12) {
      Image(systemName: info.symbol)
        .font(.title2)
        .foregroundStyle(earned > 0 ? leaf : Color.gray)
        .frame(width: 32)
      VStack(alignment: .leading, spacing: 4) {
        Text(s.t(info.title)).font(.headline)
        if !info.detail.en.isEmpty { Text(s.t(info.detail)).font(.subheadline) }
        if let next {
          ProgressView(value: Double(min(achievement.value ?? 0, next.threshold)), total: Double(max(1, next.threshold)))
            .tint(leaf)
          Text("\(achievement.value ?? 0) / \(next.threshold)").font(.caption.bold())
        } else if !tiers.isEmpty {
          Label(s.t("Complete", "Получено"), systemImage: "checkmark.seal.fill")
            .font(.caption.bold()).labelStyle(TintedIconLabel())
        }
      }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}
