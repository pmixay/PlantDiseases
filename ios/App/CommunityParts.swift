import SwiftUI
import UIKit

// Pieces shared by the community screens: the shared session state (blocks, drafts),
// navigation routes, avatars, badges, photos and the full-screen photo viewer.

extension Store {
  func t(_ phrase: Phrase) -> String { t(phrase.en, phrase.ru) }

  /// "5 min. ago", in the app's language.
  func ago(_ seconds: Int?) -> String {
    guard let seconds, seconds > 0 else { return "" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .abbreviated
    formatter.locale = Locale(identifier: locale)
    return formatter.localizedString(
      for: Date(timeIntervalSince1970: TimeInterval(seconds)), relativeTo: Date())
  }

  /// A date and time from epoch seconds, in the app's language.
  func moment(_ seconds: Int?) -> String? {
    guard let seconds else { return nil }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: locale)
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
  }
}

/// Authors blocked on this phone during this run. Their posts and answers leave every
/// list at once; the server filters them from then on.
@MainActor
final class CommunityBlocklist: ObservableObject {
  static let shared = CommunityBlocklist()
  @Published private(set) var authors = Set<String>()
  private var byBlock = [String: String]()

  func add(author: String?, block: String?) {
    guard let author, !author.isEmpty else { return }
    authors.insert(author)
    if let block { byBlock[block] = author }
  }

  func remove(block: String) {
    if let author = byBlock.removeValue(forKey: block) { authors.remove(author) }
  }
}

/// Unsent posts and answers. They live for the app's run, so closing a sheet and coming
/// back finds the text and photos where they were.
@MainActor
final class ForumDrafts {
  static let shared = ForumDrafts()
  var posts = [String: ForumDraft]()
  var answers = [String: AnswerDraft]()
  /// Uploaded photos by media id, for the previews.
  var previews = [String: Data]()
}

/// Every screen a community view can push.
enum ForumRoute: Hashable {
  case post(String)
  case helper(String)
  case achievements
  case activity
  case notices
  case blocks
  case map
  case nearby
}

struct ForumDestinations: ViewModifier {
  func body(content: Content) -> some View {
    content.navigationDestination(for: ForumRoute.self) { route in
      ForumRouteView(route: route)
    }
  }
}

extension View {
  /// Registers the community screens on the enclosing `NavigationStack`.
  func forumDestinations() -> some View { modifier(ForumDestinations()) }
}

struct ForumRouteView: View {
  let route: ForumRoute
  var body: some View {
    switch route {
    case .post(let id): ForumThreadView(postID: id)
    case .helper(let token): HelperProfileView(token: token)
    case .achievements: HelperProfileView(token: nil)
    case .activity: ForumActivityView()
    case .notices: ModerationNoticesView()
    case .blocks: BlockedAuthorsView()
    case .map: CommunityMapView()
    case .nearby: NearbyScansView()
    }
  }
}

/// The author's profile photo over a monogram in a colour derived from the nickname.
struct ForumAvatar: View {
  let author: ForumAuthor?
  var size: CGFloat = 36
  var ai = false

  private var name: String { author?.nickname ?? "" }
  private var hue: Double {
    Double(name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % 360) / 360
  }

  var body: some View {
    ZStack {
      Circle().fill(ai ? leaf : Color(hue: hue, saturation: 0.45, brightness: 0.75))
      if ai {
        Image(systemName: "sparkles").foregroundStyle(.white)
      } else {
        Text(String(name.prefix(1)).uppercased()).font(.headline).foregroundStyle(.white)
      }
      if let url = CommunityAPI.avatarURL(author) {
        AsyncImage(url: url) { phase in
          if let image = phase.image { image.resizable().scaledToFill() } else { Color.clear }
        }.clipShape(Circle())
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

struct ForumStatusBadge: View {
  @EnvironmentObject var s: Store
  let status: ForumLabels.Status
  var body: some View {
    Chip(text: s.t(status.label), icon: status.symbol, tint: tint)
  }
  private var tint: Color {
    switch status {
    case .solved, .pinned: return leaf
    case .urgent: return danger
    case .unanswered, .hidden: return .orange
    case .locked: return .gray
    }
  }
}

/// The author line of a post or answer: avatar, nickname (opens the helper profile),
/// the asker mark and the time.
struct ForumByline: View {
  @EnvironmentObject var s: Store
  let author: ForumAuthor?
  var ai = false
  let time: Int?
  var detail: String? = nil
  /// Opens the helper profile of a token. Nil inside a row that is itself a link.
  var open: ((ForumRoute) -> Void)? = nil

  private var name: String {
    if ai { return "PlantVision" }
    guard let author else { return s.t("Removed", "Удалено") }
    let nick = (author.nickname ?? "").trimmingCharacters(in: .whitespaces)
    return nick.isEmpty ? s.t("Plant grower", "Цветовод") : nick
  }

  var body: some View {
    HStack(spacing: 10) {
      ForumAvatar(author: author, ai: ai)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          nameView
          if author?.is_post_author == true {
            Chip(text: s.t("Asker", "Автор вопроса"), tint: .blue)
          }
        }
        Text([detail, s.ago(time)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
          .font(.caption.bold())
      }
    }
  }

  @ViewBuilder private var nameView: some View {
    if let open, let token = author?.author_token, !ai {
      Button {
        open(.helper(token))
      } label: {
        Text(name).font(.subheadline.bold()).foregroundStyle(Color.primary)
      }
      .buttonStyle(.borderless)
    } else {
      Text(name).font(.subheadline.bold())
    }
  }
}

/// A count with an icon. A guest's locked actions are drawn in the one allowed gray.
struct ForumCount: View {
  let icon: String
  let count: Int
  var active = false
  var activeTint: Color = danger
  var locked = false
  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: icon).foregroundStyle(locked ? Color.gray : (active ? activeTint : leaf))
      Text(String(count)).font(.subheadline.bold()).foregroundStyle(
        locked ? Color.gray : Color.primary)
    }
    .padding(.vertical, 6).padding(.horizontal, 4)
    .contentShape(Rectangle())
  }
}

/// Forum photos: one fills the width, several scroll sideways. A tap opens the
/// full-screen viewer.
struct ForumPhotoStrip: View {
  let media: [ForumMedia]
  var height: CGFloat = 200
  @State private var opened: PhotoIndex?

  var body: some View {
    Group {
      if media.count == 1, let item = media.first {
        photo(item, index: 0).frame(maxWidth: .infinity).frame(height: height + 40)
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(Array(media.enumerated()), id: \.element.media_id) { index, item in
              photo(item, index: index).frame(width: width(item), height: height)
            }
          }
        }
      }
    }
    .fullScreenCover(item: $opened) { start in
      CommunityPhotoViewer(urls: media.map { CommunityAPI.mediaURL($0.media_id) }, start: start.id)
    }
  }

  private func photo(_ item: ForumMedia, index: Int) -> some View {
    Button {
      opened = PhotoIndex(id: index)
    } label: {
      RemotePhoto(url: CommunityAPI.mediaURL(item.media_id))
    }
    .buttonStyle(.borderless)
  }

  private func width(_ item: ForumMedia) -> CGFloat {
    let w = CGFloat(item.width ?? 4)
    let h = CGFloat(max(1, item.height ?? 3))
    return min(max(height * w / h, height / 2), height * 2)
  }
}

struct PhotoIndex: Identifiable {
  let id: Int
}

/// Full-screen photos: swipe between them, pinch or double-tap to zoom.
struct CommunityPhotoViewer: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let urls: [URL]
  @State var start: Int

  init(urls: [URL], start: Int) {
    self.urls = urls
    _start = State(initialValue: start)
  }

  var body: some View {
    ZStack(alignment: .topTrailing) {
      Color.black.ignoresSafeArea()
      TabView(selection: $start) {
        ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
          ZoomablePhoto(url: url).tag(index)
        }
      }
      .tabViewStyle(.page(indexDisplayMode: urls.count > 1 ? .automatic : .never))
      Button {
        dismiss()
      } label: {
        Image(systemName: "xmark").font(.title3.bold()).padding(12)
      }
      .glassCapsule(interactive: true)
      .padding()
      .accessibilityLabel(s.t("Close", "Закрыть"))
    }
  }
}

struct ZoomablePhoto: View {
  let url: URL
  @State private var scale: CGFloat = 1
  @State private var base: CGFloat = 1
  @State private var offset: CGSize = .zero
  @State private var dragged: CGSize = .zero

  var body: some View {
    AsyncImage(url: url) { phase in
      if let image = phase.image {
        image.resizable().scaledToFit()
      } else if phase.error != nil {
        Image(systemName: "photo").font(.largeTitle).foregroundStyle(.white)
      } else {
        ProgressView().tint(.white)
      }
    }
    .scaleEffect(scale)
    .offset(offset)
    .gesture(zoom)
    .simultaneousGesture(pan)
    .onTapGesture(count: 2) {
      withAnimation {
        if scale > 1 { reset() } else { scale = 2.5; base = 2.5 }
      }
    }
  }

  private var zoom: some Gesture {
    MagnifyGesture()
      .onChanged { value in scale = min(5, max(1, base * value.magnification)) }
      .onEnded { _ in
        base = scale
        if scale <= 1 { withAnimation { reset() } }
      }
  }

  private var pan: some Gesture {
    DragGesture()
      .onChanged { value in
        guard scale > 1 else { return }
        offset = CGSize(
          width: dragged.width + value.translation.width,
          height: dragged.height + value.translation.height)
      }
      .onEnded { _ in dragged = offset }
  }

  private func reset() {
    scale = 1
    base = 1
    offset = .zero
    dragged = .zero
  }
}

/// A refusal shown under the field it is about.
struct FieldNote: View {
  @EnvironmentObject var s: Store
  let phrase: Phrase?
  var body: some View {
    if let phrase {
      Label(s.t(phrase), systemImage: "exclamationmark.circle")
        .font(.caption.bold())
        .foregroundStyle(danger)
    }
  }
}

/// Photos picked for a post or an answer: re-encoded without metadata, at most 1600 px.
enum ForumPhoto {
  static func prepare(_ data: Data) -> Data? {
    guard let image = UIImage(data: data) else { return nil }
    let size = image.size
    guard size.width >= 32, size.height >= 32 else { return nil }
    let ratio = min(1, 1600 / max(size.width, size.height))
    let target = CGSize(width: max(1, size.width * ratio), height: max(1, size.height * ratio))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let clean = UIGraphicsImageRenderer(size: target, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
    return clean.jpegData(compressionQuality: 0.85)
  }
}

/// The community rules and the moderation contact (Android `ScanCommunitySafety.showRules`).
struct CommunityRulesView: View {
  @EnvironmentObject var s: Store
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Metrics.gap) {
        Text(
          s.t(
            "Share only plant-related scans and helpful answers. Do not post people, personal or contact information, sexual or violent material, hate, harassment, threats, illegal or dangerous instructions, impersonation, spam, or misleading content.",
            "Публикуйте только сканы растений и полезные ответы. Запрещены изображения людей, личные и контактные данные, материалы сексуального характера, насилие, ненависть, травля, угрозы, незаконные или опасные инструкции, выдача себя за другого, спам и вводящие в заблуждение материалы."
          ))
        Text(
          s.t(
            "On a post or answer, use Report for moderation and Block author to stop seeing each other. Reports may lead to content removal or account action.",
            "На публикации или ответе используйте «Пожаловаться», чтобы обратиться к модерации, и «Заблокировать автора», чтобы больше не видеть друг друга. По жалобе материал или учётная запись могут быть удалены."
          ))
        Link(
          destination: URL(string: "mailto:gavel8980@gmail.com")!
        ) {
          Label(s.t("Contact moderation", "Связаться с модерацией"), systemImage: "envelope")
        }.glassButton()
      }.padding(Metrics.gap)
    }
    .navigationTitle(s.t("Community Rules", "Правила сообщества"))
    .navigationBarTitleDisplayMode(.inline)
  }
}
