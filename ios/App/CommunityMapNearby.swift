import SwiftUI

// Recent shared scans as a list. Android has no such screen (scans are seen on the map
// and in the result's similar-scans card); this keeps the iPhone's older entry working
// with Android's rows (`item_nearby_scan`) and its members-only rule: a member sees scans
// around their coarse area, anyone else sees the rows blurred behind the join button.

@MainActor
final class CommunityMapNearbyModel: ObservableObject {
  @Published private(set) var items = [CommunityScanItem]()
  @Published private(set) var loading = false
  @Published private(set) var failed = false
  private var cursor: String?
  private var scope = NearbyScope.worldwide
  private var location: CoarseLocation?
  private var generation = 0

  func reload(member: Bool) async {
    generation += 1
    let mine = generation
    cursor = nil
    items = []
    location = member ? await CoarseLocator().locate() : nil
    guard mine == generation else { return }
    scope = location == nil ? .worldwide : .nearby
    await page(mine)
  }

  func loadMore() async {
    guard !loading, cursor != nil else { return }
    await page(generation)
  }

  private func page(_ mine: Int) async {
    loading = true
    defer { if mine == generation { loading = false } }
    do {
      let reply: CommunityScans = try await API.fetch(
        CommunityAPI.nearby(scope: scope, location: location, cursor: cursor))
      guard mine == generation else { return }
      var seen = Set(items.map(\.id))
      items += reply.items.filter { seen.insert($0.id).inserted }
      cursor = reply.items.isEmpty ? nil : reply.next_cursor
      failed = false
    } catch {
      if mine == generation && !CommunityFeedModel.cancelled(error) { failed = true }
    }
  }
}

struct NearbyScansView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @StateObject private var model = CommunityMapNearbyModel()
  @ObservedObject private var membership = ShareMembership.shared
  @State private var photo: ShareSimilarPhoto?
  @State private var joining = false

  var body: some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
          NearbyScanRow(item: item) { open(item) }
            .onAppear {
              if index == model.items.count - 1 { Task { await model.loadMore() } }
            }
        }
        footer
      }
      .shareLocked(!membership.isMember) { joining = true }
    }
    .background(tone("background").ignoresSafeArea())
    .pageTitle(s.t("Scans nearby", "Сканы рядом"))
    .refreshable { await reload() }
    .task(id: membership.isMember) { await reload() }
    .shareJoinDialog(asking: $joining) { _ in }
    .fullScreenCover(item: $photo) { item in
      CommunityPhotoViewer(urls: [item.url], start: 0)
    }
  }

  @ViewBuilder private var footer: some View {
    if model.loading {
      ProgressView().tint(tone("primary")).padding(Space.xl)
    } else if model.failed {
      ErrorNotice(text: s.r("forum_error_generic"), retry: { Task { await reload() } })
        .padding(Space.lg)
    } else if model.items.isEmpty {
      Text(s.t("No shared scans here yet.", "Здесь пока нет сканов.")).appFont(.body).foregroundStyle(ink)
        .multilineTextAlignment(.center).padding(Space.xl)
    }
  }

  private func reload() async {
    guard !s.demo else { return }
    membership.refresh()
    await model.reload(member: membership.isMember)
  }

  private func open(_ item: CommunityScanItem) {
    guard let url = CommunityAPI.thumbURL(item.thumb_path) else { return }
    photo = ShareSimilarPhoto(url: url)
    if session.signedIn, !s.demo, let id = item.scan_id, let request = try? CommunityAPI.view([id]) {
      Task { _ = try? await API.send(request) }
    }
  }
}
