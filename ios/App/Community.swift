import SwiftUI

struct Community: View {
  @EnvironmentObject var s: Store
  @State private var posts = [Post]()
  @State private var tab = "all"
  @State private var failed = false
  @State private var loading = false
  @State private var cursor: String?
  var body: some View {
    List {
      Picker(s.t("Filter", "Фильтр"), selection: $tab) {
        Text(s.t("All", "Все")).tag("all")
        Text(s.t("Needs help", "Нужна помощь")).tag("needs_help")
        Text(s.t("Solved", "Решено")).tag("solved")
      }.pickerStyle(.segmented)
      ForEach(posts) { post in
        NavigationLink {
          ThreadView(post: post)
        } label: {
          VStack(alignment: .leading, spacing: 8) {
            Text(post.title).font(.headline)
            Text(post.body).lineLimit(4)
            Label(String(post.answer_count ?? 0), systemImage: "bubble.left").foregroundStyle(leaf)
          }.padding(.vertical, 8)
        }
      }
      if failed {
        Button(s.t("Try again", "Повторить")) { Task { await load() } }
      } else if loading {
        ProgressView()
      } else if cursor != nil {
        Button(s.t("More", "Ещё")) { Task { await load(next: true) } }
      } else if posts.isEmpty {
        Text(s.t("No posts", "Нет публикаций"))
      }
    }.navigationTitle(s.t("Community", "Сообщество")).task(id: tab) { await load() }.refreshable {
      await load()
    }
  }

  func load(next: Bool = false) async {
    guard !s.demo else { return }
    let selected = tab
    var query = ["tab": tab]
    if next, let cursor {
      query["cursor"] = cursor
    } else {
      posts = []
      cursor = nil
    }
    loading = true
    failed = false
    defer { if tab == selected { loading = false } }
    do {
      let reply: Feed = try await API.fetch(API.request("community/feed", query: query))
      guard selected == tab, !Task.isCancelled else { return }
      let existing = Set(posts.map(\.id))
      posts.append(
        contentsOf: reply.items.filter {
          !existing.contains($0.id) && ($0.state ?? "visible") == "visible"
        })
      cursor = reply.next_cursor
    } catch { if !Task.isCancelled { failed = true } }
  }
}

struct ThreadView: View {
  @EnvironmentObject var s: Store
  let post: Post
  @State private var detail: Post?
  @State private var failed = false
  var body: some View {
    List {
      Text(post.title).font(.title2.bold())
      Text(detail?.body ?? post.body)
      Section(s.t("Answers", "Ответы")) {
        if failed {
          Text(s.t("Unable to load answers", "Не удалось загрузить ответы"))
        } else if let detail {
          ForEach(detail.answers ?? []) { reply in
            if (reply.state ?? "visible") == "visible" { Text(reply.body) }
          }
        } else {
          ProgressView()
        }
      }
    }.task {
      do { detail = try await API.fetch(API.request("community/posts/" + post.id)) } catch {
        failed = true
      }
    }
  }
}

struct Profile: View {
  @EnvironmentObject var s: Store
  @State private var installed = Aqua.installed
  @State private var fetching = false
  var body: some View {
    Form {
      Section(s.t("Language", "Язык")) {
        Picker(s.t("Language", "Язык"), selection: $s.russian) {
          Text("English").tag(false)
          Text("Русский").tag(true)
        }.pickerStyle(.segmented)
      }
      Section("Aqua 2.7.5") {
        if installed {
          Label(s.t("Available offline", "Доступно офлайн"), systemImage: "checkmark.circle")
          Button(s.t("Remove model", "Удалить модель"), role: .destructive) {
            do {
              try FileManager.default.removeItem(at: Aqua.path)
              installed = false
            } catch { s.report(error) }
          }
        } else if fetching {
          ProgressView()
        } else {
          Button(s.t("Download offline model", "Скачать офлайн-модель")) {
            fetching = true
            Task {
              defer { fetching = false }
              do {
                try await Aqua.install()
                installed = true
              } catch { s.report(error) }
            }
          }
        }
      }
      Section {
        Link(
          s.t("Privacy policy", "Политика конфиденциальности"),
          destination: URL(string: "https://pdis.arbuz.lol/privacy.html")!)
        Text(
          s.t(
            "Guest • Photos and plants are stored on this device.",
            "Гость • Снимки и растения хранятся на устройстве."))
      }
    }.navigationTitle(s.t("Profile", "Профиль"))
  }
}

struct Guide: View {
  @EnvironmentObject var s: Store
  var body: some View {
    List(Diagnosis.labels.filter { $0 != "not_a_plant" }, id: \.self) { key in
      VStack(alignment: .leading) {
        Image(key + ".jpg").resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14))
        DisclosureGroup(names[key]?[s.russian ? 1 : 0] ?? key) {
          if let card = AndroidContent.bundled?.cards[key] { OfflineCare(card: card) }
        }
      }.padding(.vertical, 8)
    }.navigationTitle(s.t("Disease guide", "Справочник болезней"))
  }
}
