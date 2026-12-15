import SwiftUI

// Community membership and the community block of a result (Android's `CommunityJoin`,
// `CommunityUploader`, `lockNearbyPreview` and `ui/result/CommunityController`).
//
// Membership means location access plus sharing: while a member is signed in, each
// accepted server scan they make is published to the community (photo, diagnosis and
// approximate area), once. The map and the scans near you need it; the join dialog says
// what it shares, and the map's menu leaves. There is no separate sharing switch.

/// Whether this phone is a community member. Sharing on is remembered here; location
/// access is the system's.
@MainActor
final class ShareMembership: ObservableObject {
  static let shared = ShareMembership()

  @Published private(set) var sharing: Bool
  /// The location answer, re-read whenever a screen asks.
  @Published private(set) var located: Bool
  private let demo: Bool
  private let locator = CoarseLocator()
  private static let key = "community.uploads"

  init() {
    #if DEBUG
      demo = ProcessInfo.processInfo.arguments.contains("-UITest")
    #else
      demo = false
    #endif
    sharing = demo ? false : UserDefaults.standard.bool(forKey: Self.key)
    located = CoarseLocator.authorized
  }

  /// A member has sharing on and location granted.
  var isMember: Bool { sharing && located }

  func refresh() { located = CoarseLocator.authorized }

  /// Asks for location (the system prompt the first time) and turns sharing on when it is
  /// granted. False when the person declines.
  func join() async -> Bool {
    let granted = await locator.authorize()
    located = granted
    if granted { setSharing(true) }
    return granted
  }

  /// Stops sharing new scans. Scans already shared stay in the community.
  func leave() { setSharing(false) }

  private func setSharing(_ on: Bool) {
    sharing = on
    if !demo { UserDefaults.standard.set(on, forKey: Self.key) }
  }
}

/// Publishes a member's fresh server scan to the community, once and silently, as
/// Android's `CommunityUploader` does right after the analysis. Every step is best-effort:
/// nothing here is ever shown to the person.
@MainActor
final class ShareUploader {
  static let shared = ShareUploader()
  private var attempts: ShareAttempts
  private let locator = CoarseLocator()
  private static let key = "community.shared"

  init() {
    if let data = UserDefaults.standard.data(forKey: Self.key),
      let saved = try? JSONDecoder().decode(ShareAttempts.self, from: data)
    {
      attempts = saved
    } else {
      attempts = ShareAttempts()
    }
  }

  func shareIfMember(_ scan: Scan, photo: URL, signedIn: Bool, locale: String, demo: Bool) async {
    guard !demo, signedIn, ShareMembership.shared.isMember,
      ShareAttempts.fresh(scan.date),
      case .ready(let share) = ScanShareCheck.of(scan.result),
      !attempts.tried(share.token)
    else { return }
    // The publication is bound to the exact bytes the server analysed: the saved photo.
    guard let jpeg = try? Data(contentsOf: photo) else { return }
    attempts.record(share.token)
    if let data = try? JSONEncoder().encode(attempts) {
      UserDefaults.standard.set(data, forKey: Self.key)
    }
    let area = await locator.locate()
    let best = scan.result.species?.best
    let request = CommunityAPI.shareScan(
      share, jpeg: jpeg, location: area, locale: locale,
      species: best?.scientific_name, speciesScore: best?.score.map(Double.init))
    _ = try? await API.send(request)
  }
}

// MARK: join

/// Android's join dialog (`community_join_*`, the `ic_map` dialog): Join asks for
/// location and turns sharing on; Cancel or a denied permission answers false. Present it
/// by setting `asking`; `answer` gets the outcome.
struct ShareJoinDialog: ViewModifier {
  @EnvironmentObject private var s: Store
  @ObservedObject private var membership = ShareMembership.shared
  @Binding var asking: Bool
  let answer: (Bool) -> Void

  func body(content: Content) -> some View {
    content.alert(s.r("community_join_title"), isPresented: $asking) {
      Button(s.r("cancel"), role: .cancel) { answer(false) }
      Button(s.r("community_join_cta")) {
        Task {
          let joined = await membership.join()
          if !joined { s.message = s.r("community_join_needs_location") }
          answer(joined)
        }
      }
    } message: {
      Text(s.r("community_join_body"))
    }
  }
}

extension View {
  func shareJoinDialog(asking: Binding<Bool>, answer: @escaping (Bool) -> Void) -> some View {
    modifier(ShareJoinDialog(asking: asking, answer: answer))
  }

  /// `lockNearbyPreview`: a non-member sees the strip blurred, without taps or VoiceOver,
  /// at least 144 high, with the filled join button (`App.Button.NearbyJoin`, `ic_map`)
  /// centred on it. A tap anywhere on it asks to join.
  func shareLocked(_ locked: Bool, join: @escaping () -> Void) -> some View {
    modifier(ShareLockedStrip(locked: locked, join: join))
  }
}

struct ShareLockedStrip: ViewModifier {
  @EnvironmentObject private var s: Store
  let locked: Bool
  let join: () -> Void

  func body(content: Content) -> some View {
    if locked {
      ZStack {
        content
          .blur(radius: 12)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        Color.clear.contentShape(Rectangle()).onTapGesture(perform: join)
          .accessibilityHidden(true)
        Button(action: join) { ButtonLabel(s.r("similar_scans_join_cta"), icon: "ic_map") }
          .appButton(.filled)
          .frame(minHeight: 52)
          .accessibilityIdentifier("nearbyJoin")
      }
      .frame(minHeight: 144)
      .clipped()
    } else {
      content
    }
  }
}

// MARK: the result's community entry

/// "Ask the community" on a result (`btn_ask_community`): a tonal button with
/// `ic_community` that posts the analysed photo and the verdict to the forum. Hidden for an
/// abstained scan, off while there is no connection; a guest signs in first. A member's
/// fresh scan is also published to the community here, as Android does after the analysis.
struct ShareScanButton: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @ObservedObject private var network = CommunityMapNetwork.shared
  let scan: Scan
  @State private var composing: ShareComposeItem?

  private var abstained: Bool {
    switch ScanShareCheck.of(scan.result) {
    case .uncertain, .notAPlant: return true
    default: return false
    }
  }

  var body: some View {
    if !abstained {
      Button {
        Task { await ask() }
      } label: {
        ButtonLabel(s.r("result_ask_community"), icon: "ic_community").lineLimit(2)
          .multilineTextAlignment(.center)
      }
      .appButton(.tonal, fullWidth: true)
      .disabled(!network.online || s.demo)
      .accessibilityIdentifier("askCommunity")
      .task(id: scan.id) {
        await ShareUploader.shared.shareIfMember(
          scan, photo: s.photo(scan), signedIn: session.signedIn, locale: s.locale, demo: s.demo)
      }
      .sheet(item: $composing) { item in
        NavigationStack {
          ForumComposer(mode: .scan(item.attachment)) { _ in composing = nil }
        }
        .signInGate()
      }
    }
  }

  private func ask() async {
    guard await session.requireAccount(.post) else { return }
    guard case .ready(let share) = ScanShareCheck.of(scan.result),
      let jpeg = try? Data(contentsOf: s.photo(scan))
    else {
      s.message = s.r("forum_scan_unavailable")
      return
    }
    composing = ShareComposeItem(attachment: ScanAttachment(share: share, jpeg: jpeg))
  }
}

struct ShareComposeItem: Identifiable {
  let id = UUID()
  let attachment: ScanAttachment
}

// MARK: similar scans

/// The "Similar scans in your country" card of a result (`card_similar_scans`): other
/// people's scans of the same problem on the same species. Members get the scans near
/// them; everyone else a blurred preview with the join button. It stays hidden for an
/// abstained scan and when the request fails.
struct ShareSimilarScans: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @ObservedObject private var membership = ShareMembership.shared
  let scan: Scan
  @State private var reply: CommunityScans?
  @State private var shown = [CommunityScanItem]()
  @State private var asking = false
  @State private var photo: ShareSimilarPhoto?

  private var disease: String? {
    guard scan.result.reason == nil else { return nil }
    return scan.result.class_name
  }

  var body: some View {
    Group {
      if let reply, disease != nil { card(reply) }
    }
    .task(id: membership.isMember) { await load() }
    .shareJoinDialog(asking: $asking) { joined in
      if joined { Task { await load() } }
    }
    .fullScreenCover(item: $photo) { item in
      CommunityPhotoViewer(urls: [item.url], start: 0)
    }
  }

  private func card(_ reply: CommunityScans) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: Space.sm) {
        Icon("ic_garden", size: 22).foregroundStyle(tone("primary"))
        Text(s.r("similar_scans_title")).appFont(.title).foregroundStyle(ink)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      Text(subtitle(reply)).appFont(.bodySmall).foregroundStyle(ink)
        .padding(.top, Space.xs)
      if shown.isEmpty {
        Text(s.r("similar_scans_empty")).appFont(.body).foregroundStyle(ink)
          .multilineTextAlignment(.center)
          .frame(maxWidth: .infinity)
          .padding(Space.lg)
          .padding(.top, Space.md)
      } else {
        strip.shareLocked(!membership.isMember) { asking = true }
          .padding(.top, Space.md)
      }
    }
    .surfaceCard()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("similarScans")
  }

  private var strip: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      LazyHStack(alignment: .top, spacing: Space.md) {
        ForEach(shown) { item in
          Button {
            open(item)
          } label: {
            ShareSimilarCell(item: item)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.trailing, Space.md)
    }
  }

  private func region(_ reply: CommunityScans) -> String {
    let name =
      s.russian
      ? (reply.country_name_ru ?? reply.summary?.country_name_ru)
      : (reply.country_name_en ?? reply.summary?.country_name_en)
    return name ?? s.r("community_scope_global")
  }

  private func subtitle(_ reply: CommunityScans) -> String {
    if membership.isMember && !shown.isEmpty {
      return s.rq("similar_scans_subtitle_count", shown.count, shown.count, region(reply))
    }
    return s.r("similar_scans_subtitle_region", region(reply))
  }

  private func open(_ item: CommunityScanItem) {
    guard let url = CommunityAPI.thumbURL(item.thumb_path) else { return }
    photo = ShareSimilarPhoto(url: url)
    // A view counts for a signed-in member only; the server ignores the owner's own.
    if session.signedIn, let id = item.scan_id, let request = try? CommunityAPI.view([id]) {
      Task { _ = try? await API.send(request) }
    }
  }

  private func load() async {
    guard !s.demo, let disease else { return }
    let member = membership.isMember
    let species = scan.result.species?.best?.scientific_name
    let location = member ? await CoarseLocator().locate() : nil
    do {
      let page: CommunityScans = try await API.fetch(
        ShareSimilar.request(disease: disease, species: species, location: location))
      let similar = ShareSimilar.filter(page.items, disease: disease, species: species)
      var items = member ? similar : ShareSimilar.lockedItems(similar: similar, recent: page.items)
      if items.isEmpty && !member {
        let recent: CommunityScans? = try? await API.fetch(
          ShareSimilar.request(disease: nil, species: nil, location: nil))
        items = recent?.items ?? []
      }
      shown = items
      reply = page
    } catch {
      // Never a broken card: it stays hidden.
      if !CommunityFeedModel.cancelled(error) { reply = nil }
    }
  }
}

struct ShareSimilarPhoto: Identifiable {
  let url: URL
  var id: String { url.absoluteString }
}

/// One cell of the similar-scans strip (`item_similar_scan`): a 160 wide card on
/// `surface_container`, the 96 high photo, then the diagnosis, the distance and the time.
struct ShareSimilarCell: View {
  @EnvironmentObject var s: Store
  let item: CommunityScanItem

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ShareScanPhoto(url: CommunityAPI.thumbURL(item.thumb_path))
        .frame(width: 160, height: 96)
        .clipped()
      VStack(alignment: .leading, spacing: Space.xxs) {
        Text(s.t(ForumLabels.condition(item.disease)))
          .appFont(.bodyMedium).foregroundStyle(ink).lineLimit(2)
        if let km = ShareSimilar.kilometres(item.distance_km) {
          Text(s.r("community_distance_near", km)).appFont(.captionCaps).foregroundStyle(ink)
            .lineLimit(1)
        }
        Text(s.ago(item.created_at)).appFont(.captionCaps).foregroundStyle(ink)
      }
      .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
    }
    .frame(width: 160, alignment: .leading)
    .background(tone("surface_container"))
    .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    .contentShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
  }
}

/// A shared scan's photo: the shimmer while it loads, `surface_variant` when there is none.
struct ShareScanPhoto: View {
  let url: URL?

  var body: some View {
    ZStack {
      tone("surface_variant")
      if let url {
        AsyncImage(url: url) { phase in
          if let image = phase.image {
            image.resizable().scaledToFill()
          } else if phase.error != nil {
            Color.clear
          } else {
            ShimmerBlock(height: 400, corner: 0)
          }
        }
      }
    }
    .accessibilityHidden(true)
  }
}
