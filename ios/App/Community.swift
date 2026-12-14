import SwiftUI

/// The feed of the Community tab: filters, spaces, search and paging. Network calls and
/// decisions are here or in PlantCore (`CommunityAPI`, `ForumList`), never in the views.
@MainActor
final class CommunityFeedModel: ObservableObject {
  @Published var filter = FeedFilter()
  @Published private(set) var posts = [ForumPost]()
  @Published private(set) var cursor: String?
  @Published private(set) var loading = false
  @Published private(set) var loaded = false
  @Published private(set) var failure: ForumRefusal?
  @Published private(set) var spaces = [ForumSpace]()
  @Published private(set) var followed = Set<String>()
  @Published private(set) var following = false

  @Published var search = ForumSearch()
  @Published private(set) var results = [ForumPost]()
  @Published private(set) var resultsCursor: String?
  @Published private(set) var searching = false
  @Published private(set) var searched = false
  @Published private(set) var searchFailure: ForumRefusal?

  private var generation = 0
  private var searchGeneration = 0

  static func cancelled(_ error: Error) -> Bool {
    error is CancellationError || (error as? URLError)?.code == .cancelled
  }

  func reload(blocked: Set<String>) async {
    generation += 1
    let mine = generation
    loading = true
    failure = nil
    do {
      let page: ForumFeed = try await API.fetch(CommunityAPI.feed(filter))
      guard mine == generation else { return }
      posts = ForumList.merge([], page.items, blocked: blocked)
      cursor = page.next_cursor
    } catch {
      guard mine == generation, !Self.cancelled(error) else { return }
      posts = []
      cursor = nil
      failure = ForumRefusal(error)
    }
    loading = false
    loaded = true
  }

  func loadMore(blocked: Set<String>) async {
    guard let next = cursor, !loading else { return }
    let mine = generation
    loading = true
    defer { if mine == generation { loading = false } }
    do {
      let page: ForumFeed = try await API.fetch(CommunityAPI.feed(filter, cursor: next))
      guard mine == generation else { return }
      posts = ForumList.merge(posts, page.items, blocked: blocked)
      cursor = page.next_cursor
    } catch {
      // The rows already shown stay; the next scroll to the end tries again.
    }
  }

  func runSearch(blocked: Set<String>, more: Bool = false) async {
    guard search.runnable else {
      results = []
      resultsCursor = nil
      searched = false
      searchFailure = nil
      return
    }
    if more && resultsCursor == nil { return }
    searchGeneration += 1
    let mine = searchGeneration
    searching = true
    searchFailure = nil
    do {
      let page: ForumFeed = try await API.fetch(
        CommunityAPI.search(search, cursor: more ? resultsCursor : nil))
      guard mine == searchGeneration else { return }
      results = ForumList.merge(more ? results : [], page.items, blocked: blocked)
      resultsCursor = page.next_cursor
    } catch {
      guard mine == searchGeneration, !Self.cancelled(error) else { return }
      if !more {
        results = []
        searchFailure = ForumRefusal(error)
      }
    }
    searching = false
    searched = true
  }

  func loadSpaces(signedIn: Bool) async {
    if spaces.isEmpty, let reply: ForumSpaces = try? await API.fetch(CommunityAPI.spaces()) {
      spaces = reply.items
    }
    guard signedIn else {
      followed = []
      return
    }
    if let reply: ForumFollowedSpaces = try? await API.fetch(CommunityAPI.followedSpaces()) {
      followed = Set(reply.items)
    }
  }

  /// Follow or unfollow, shown at once and put back if refused.
  func toggleFollow(_ slug: String, blocked: Set<String>) async -> ForumRefusal? {
    guard !following else { return nil }
    let before = followed
    let next = !before.contains(slug)
    if next { followed.insert(slug) } else { followed.remove(slug) }
    following = true
    defer { following = false }
    do {
      let reply: ForumSpaceFollowReply = try await API.fetch(try CommunityAPI.follow(slug, next))
      if reply.following != next { followed = before }
      if filter.tab == .following { await reload(blocked: blocked) }
      return nil
    } catch {
      followed = before
      return ForumRefusal(error)
    }
  }

  /// A like shown at once and rolled back when the server refuses it.
  func toggleLike(_ post: ForumPost) async -> ForumRefusal? {
    let before = post.likeState
    let next = before.toggled()
    apply(post.id, next)
    do {
      let reply: ForumLikeReply = try await API.fetch(try CommunityAPI.like(post.id, next.liked))
      apply(post.id, LikeState(liked: reply.liked, count: reply.like_count))
      return nil
    } catch {
      apply(post.id, before)
      return ForumRefusal(error)
    }
  }

  private func apply(_ id: String, _ state: LikeState) {
    posts = ForumList.updating(posts, id) { $0.likeState = state }
    results = ForumList.updating(results, id) { $0.likeState = state }
  }
}

enum CommunitySheet: String, Identifiable {
  case filters, compose, rules
  var id: String { rawValue }
}

/// The Community tab's root. The tab shell puts it in a `NavigationStack`.
struct Community: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @StateObject private var model = CommunityFeedModel()
  @ObservedObject private var blocks = CommunityBlocklist.shared
  @ObservedObject private var activity = CommunityActivity.shared
  @State private var sheet: CommunitySheet?
  @State private var route: ForumRoute?
  @State private var note: String?

  private var shown: [ForumPost] {
    model.posts.filter { ForumList.shows($0, blocked: blocks.authors) }
  }
  private var found: [ForumPost] {
    model.results.filter { ForumList.shows($0, blocked: blocks.authors) }
  }

  var body: some View {
    List {
      if model.search.text.isEmpty {
        feedHeader
        feedRows
        feedFooter
      } else {
        CommunitySearchRows(model: model, found: found, like: like)
      }
    }
    .listStyle(.plain)
    .navigationTitle(s.t("Community", "Сообщество"))
    .searchable(
      text: $model.search.text,
      prompt: Text(s.t("Search questions and answers", "Поиск по вопросам и ответам"))
    )
    .onSubmit(of: .search) { Task { await model.runSearch(blocked: blocks.authors) } }
    .task(id: model.search) {
      guard !s.demo else { return }
      try? await Task.sleep(nanoseconds: 450_000_000)
      guard !Task.isCancelled else { return }
      await model.runSearch(blocked: blocks.authors)
    }
    .task(id: model.filter) {
      guard !s.demo else { return }
      await model.reload(blocked: blocks.authors)
    }
    .task(id: session.signedIn) {
      guard !s.demo else { return }
      await model.loadSpaces(signedIn: session.signedIn)
      await activity.refresh(signedIn: session.signedIn)
    }
    .refreshable {
      guard !s.demo else { return }
      await model.reload(blocked: blocks.authors)
      await activity.refresh(signedIn: session.signedIn)
    }
    .toolbar { toolbar }
    .forumDestinations()
    .navigationDestination(item: $route) { ForumRouteView(route: $0) }
    .sheet(item: $sheet) { sheetView($0) }
    .alert(
      s.t("Community", "Сообщество"),
      isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })
    ) {
      Button("OK") { note = nil }
    } message: {
      Text(note ?? "")
    }
  }

  // MARK: feed rows

  @ViewBuilder private var feedHeader: some View {
    if model.filter.activeCount > 0 || model.filter.space != nil {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) { activeFilters }
      }
      .listRowSeparator(.hidden)
    }
  }

  @ViewBuilder private var activeFilters: some View {
    if model.filter.tab != .all {
      removable(s.t(model.filter.tab.label)) { model.filter.tab = .all }
    }
    if let space = model.filter.space {
      removable(s.t(ForumLabels.space(space, in: model.spaces))) { model.filter.space = nil }
      followButton(space)
    }
    if model.filter.sort != .hot && model.filter.tab != .needsHelp {
      removable(s.t(model.filter.sort.label)) { model.filter.sort = .hot }
    }
  }

  private func removable(_ text: String, _ remove: @escaping () -> Void) -> some View {
    Button(action: remove) {
      HStack(spacing: 4) {
        Text(text).font(.caption.bold())
        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(leaf)
      }
      .padding(.horizontal, 10).padding(.vertical, 6)
      .background(soft, in: Capsule())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(s.t("Remove filter: ", "Убрать фильтр: ") + text)
  }

  private func followButton(_ slug: String) -> some View {
    let on = model.followed.contains(slug)
    return Button {
      Task {
        guard await session.requireAccount(.follow) else { return }
        if let refusal = await model.toggleFollow(slug, blocked: blocks.authors) {
          note = s.t(refusal.phrase)
        }
      }
    } label: {
      Chip(
        text: on ? s.t("Following", "Вы подписаны") : s.t("Follow", "Подписаться"),
        icon: on ? "checkmark" : "bell", tint: session.signedIn ? leaf : .gray)
    }
    .buttonStyle(.borderless)
  }

  @ViewBuilder private var feedRows: some View {
    ForEach(shown) { post in
      NavigationLink(value: ForumRoute.post(post.id)) {
        ForumPostCard(
          post: post, spaces: model.spaces, guest: !session.signedIn,
          like: { like(post) }, answer: { open(post) })
      }
      .onAppear {
        if post.id == shown.last?.id { Task { await model.loadMore(blocked: blocks.authors) } }
      }
    }
  }

  @ViewBuilder private var feedFooter: some View {
    if let failure = model.failure {
      StateNote(
        icon: "wifi.exclamationmark", text: s.t(failure.phrase), action: s.t("Try again", "Повторить")
      ) { Task { await model.reload(blocked: blocks.authors) } }
      .listRowSeparator(.hidden)
    } else if model.loading {
      ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden)
    } else if shown.isEmpty && (model.loaded || s.demo) {
      StateNote(icon: "bubble.left.and.bubble.right", text: s.t(model.filter.tab.empty))
        .listRowSeparator(.hidden)
    }
  }

  // MARK: actions

  private func like(_ post: ForumPost) {
    Task {
      guard await session.requireAccount(.like), post.likable else { return }
      if let refusal = await model.toggleLike(post) { note = s.t(refusal.phrase) }
    }
  }

  /// Answering is taking part: a guest is asked to sign in first.
  private func open(_ post: ForumPost) {
    Task {
      guard await session.requireAccount(.answer) else { return }
      route = .post(post.id)
    }
  }

  private func ask() {
    Task {
      guard await session.requireAccount(.post) else { return }
      sheet = .compose
    }
  }

  // MARK: toolbar and sheets

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Button {
        sheet = .filters
      } label: {
        Label(filtersTitle, systemImage: "line.3.horizontal.decrease.circle")
      }
    }
    if session.signedIn {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          route = .activity
        } label: {
          Image(systemName: activity.unread > 0 ? "bell.badge" : "bell")
        }
        .accessibilityLabel(s.t("Answers to my posts", "Ответы на мои посты"))
      }
    }
    ToolbarItem(placement: .topBarTrailing) {
      Button(action: ask) { Image(systemName: "square.and.pencil") }
        .accessibilityLabel(s.t("Ask", "Спросить"))
    }
    ToolbarItem(placement: .topBarTrailing) { moreMenu }
  }

  private var filtersTitle: String {
    let count = model.filter.activeCount
    return count == 0 ? s.t("Filters", "Фильтры") : s.t("Filters (\(count))", "Фильтры (\(count))")
  }

  private var moreMenu: some View {
    Menu {
      Button {
        Task {
          guard await session.requireAccount(.general) else { return }
          route = .achievements
        }
      } label: {
        Label(s.t("My achievements", "Мои достижения"), systemImage: "trophy")
      }
      Button {
        route = .map
      } label: {
        Label(s.t("Community map", "Карта сообщества"), systemImage: "map")
      }
      Button {
        route = .nearby
      } label: {
        Label(s.t("Scans nearby", "Сканы рядом"), systemImage: "location.circle")
      }
      if session.signedIn {
        Button {
          route = .notices
        } label: {
          Label(s.t("Moderation notices", "Решения модераторов"), systemImage: "checkmark.shield")
        }
        Button {
          route = .blocks
        } label: {
          Label(s.t("Blocked authors", "Заблокированные авторы"), systemImage: "hand.raised")
        }
      }
      Button {
        sheet = .rules
      } label: {
        Label(s.t("Rules & safety", "Правила и безопасность"), systemImage: "book")
      }
    } label: {
      Image(systemName: "ellipsis.circle")
    }
    .accessibilityLabel(s.t("More", "Ещё"))
  }

  @ViewBuilder private func sheetView(_ sheet: CommunitySheet) -> some View {
    switch sheet {
    case .filters:
      NavigationStack {
        ForumFiltersSheet(filter: model.filter, spaces: model.spaces) { model.filter = $0 }
      }
      .presentationDetents([.medium, .large])
      .signInGate()
    case .compose:
      NavigationStack {
        ForumComposer(mode: .new) { post in
          self.sheet = nil
          route = .post(post.id)
          Task { await model.reload(blocked: blocks.authors) }
        }
      }
      .signInGate()
    case .rules:
      NavigationStack { CommunityRulesView() }.presentationDetents([.medium, .large])
    }
  }
}

/// Search results with their filters: solved only, with photos, a condition.
struct CommunitySearchRows: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @ObservedObject var model: CommunityFeedModel
  let found: [ForumPost]
  let like: (ForumPost) -> Void

  var body: some View {
    searchFilters.listRowSeparator(.hidden)
    ForEach(found) { post in
      NavigationLink(value: ForumRoute.post(post.id)) {
        ForumPostCard(
          post: post, spaces: model.spaces, guest: !session.signedIn,
          like: { like(post) }, answer: {})
      }
      .onAppear {
        if post.id == found.last?.id {
          Task { await model.runSearch(blocked: CommunityBlocklist.shared.authors, more: true) }
        }
      }
    }
    footer
  }

  private var searchFilters: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        toggle(s.t("Solved", "Решённые"), on: model.search.solvedOnly) {
          model.search.solvedOnly.toggle()
        }
        toggle(s.t("With photos", "С фото"), on: model.search.withPhotos) {
          model.search.withPhotos.toggle()
        }
        conditionMenu
      }
    }
  }

  private func toggle(_ text: String, on: Bool, _ flip: @escaping () -> Void) -> some View {
    Button(action: flip) {
      Chip(text: text, icon: on ? "checkmark" : nil, tint: on ? leaf : .gray)
    }.buttonStyle(.borderless)
  }

  private var conditionMenu: some View {
    Menu {
      Button(s.t("Any condition", "Любая проблема")) { model.search.condition = nil }
      ForEach(ForumLabels.diagnosisKeys, id: \.self) { key in
        Button(s.t(ForumLabels.condition(key))) { model.search.condition = key }
      }
    } label: {
      Chip(
        text: model.search.condition.map { s.t(ForumLabels.condition($0)) }
          ?? s.t("Condition", "Проблема"),
        icon: "cross.case", tint: model.search.condition == nil ? .gray : leaf)
    }
  }

  @ViewBuilder private var footer: some View {
    if let failure = model.searchFailure {
      StateNote(icon: "wifi.exclamationmark", text: s.t(failure.phrase)).listRowSeparator(.hidden)
    } else if model.searching {
      ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden)
    } else if !model.search.runnable {
      StateNote(
        icon: "magnifyingglass",
        text: s.t(
          "Search in Russian or English, or filter by condition.",
          "Ищите на русском или английском или выберите проблему.")
      ).listRowSeparator(.hidden)
    } else if model.searched && found.isEmpty {
      StateNote(
        icon: "magnifyingglass",
        text: s.t(
          "Nothing found. Try other words or fewer filters.",
          "Ничего не нашлось. Попробуйте другие слова или меньше фильтров.")
      ).listRowSeparator(.hidden)
    }
  }
}

/// A post in the feed or in search results.
struct ForumPostCard: View {
  @EnvironmentObject var s: Store
  let post: ForumPost
  let spaces: [ForumSpace]
  let guest: Bool
  let like: () -> Void
  let answer: () -> Void

  private var meta: String {
    var parts = [String]()
    if post.postKind != "question" { parts.append(s.t(ForumLabels.kind(post.kind))) }
    parts.append(s.t(ForumLabels.space(post.space, in: spaces)))
    return parts.joined(separator: ", ")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top) {
        ForumByline(author: post.author, time: post.created_at, detail: meta)
        Spacer(minLength: 8)
        if let status = ForumLabels.feedStatus(post) { ForumStatusBadge(status: status) }
      }
      Text(s.t(ForumLabels.title(post))).font(.headline)
      if let body = post.body, !body.isEmpty { Text(body).lineLimit(4) }
      photo
      solution
      actions
    }
    .padding(.vertical, 8)
  }

  @ViewBuilder private var photo: some View {
    let verdict = ForumLabels.verdict(post.ai)
    if let first = post.media?.first {
      RemotePhoto(url: CommunityAPI.mediaURL(first.media_id))
        .frame(height: 190).frame(maxWidth: .infinity)
        .overlay(alignment: .bottomLeading) {
          if let verdict {
            Text(s.t(verdict)).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 6)
              .glassCapsule().padding(8)
          }
        }
        .overlay(alignment: .topTrailing) {
          let count = max(post.media_count ?? 0, post.media?.count ?? 0)
          if count > 1 {
            Label(String(count), systemImage: "photo.on.rectangle").font(.caption.bold())
              .padding(.horizontal, 10).padding(.vertical, 6).glassCapsule().padding(8)
          }
        }
    } else if let verdict {
      Label(s.t(verdict), systemImage: "sparkles").font(.subheadline.bold())
    }
  }

  @ViewBuilder private var solution: some View {
    if post.solved == true, let excerpt = post.accepted_excerpt, !excerpt.isEmpty {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Image(systemName: "checkmark.seal.fill").foregroundStyle(leaf)
        Text("\(Text(s.t("Solution", "Решение")).bold())  \(excerpt)").lineLimit(3)
      }
      .card(corner: Metrics.control)
    }
  }

  private var actions: some View {
    HStack(spacing: 18) {
      Button(action: like) {
        ForumCount(
          icon: post.liked_by_me == true ? "heart.fill" : "heart", count: post.like_count ?? 0,
          active: post.liked_by_me == true, locked: guest)
      }
      .buttonStyle(.borderless)
      .disabled(post.mine)
      .accessibilityLabel(s.t("Like", "Нравится"))
      Button(action: answer) {
        ForumCount(icon: "bubble.left", count: post.answer_count ?? 0, locked: guest)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(s.t(ForumLabels.answers(post.answer_count ?? 0)))
      Spacer()
      if ForumLabels.needsHelp(post) {
        Button(action: answer) {
          Text(s.t("Help", "Помочь")).font(.subheadline.bold())
        }
        .buttonStyle(.borderless)
        .tint(guest ? .gray : leaf)
      }
    }
  }
}

/// What to show, the space and the order, applied together (Android's filter sheet).
struct ForumFiltersSheet: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  @State var filter: FeedFilter
  let spaces: [ForumSpace]
  let apply: (FeedFilter) -> Void

  var body: some View {
    Form {
      Section(s.t("Show", "Показывать")) {
        Picker(s.t("Show", "Показывать"), selection: $filter.tab) {
          ForEach(FeedTab.allCases) { tab in Text(s.t(tab.label)).tag(tab) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
      }
      Section(s.t("Spaces", "Разделы")) {
        Picker(s.t("Spaces", "Разделы"), selection: $filter.space) {
          Text(s.t("All spaces", "Все разделы")).tag(String?.none)
          ForEach(spaces) { space in
            Label(s.t(ForumLabels.space(space.slug, in: spaces)), systemImage: ForumLabels.spaceSymbol(space.icon))
              .tag(Optional(space.slug))
          }
        }
      }
      if filter.tab != .needsHelp {
        Section(s.t("Sort by", "Сортировка")) {
          Picker(s.t("Sort by", "Сортировка"), selection: $filter.sort) {
            ForEach(FeedSort.allCases) { sort in Text(s.t(sort.label)).tag(sort) }
          }
          .pickerStyle(.segmented)
        }
      }
    }
    .navigationTitle(s.t("Filters", "Фильтры"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button(s.t("Reset", "Сбросить")) { filter = FeedFilter() }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button(s.t("Show posts", "Показать посты")) {
          Task {
            if filter.tab.needsAccount {
              guard await session.requireAccount(.general) else { return }
            }
            apply(filter)
            dismiss()
          }
        }
      }
    }
  }
}
