import SwiftUI

/// Android's similar-scans card on the result (`card_similar_scans`, `CommunityController`,
/// `item_similar_scan.xml`): other people's scans of the same problem on the same species.
/// The phone sends no location, so the server answers for the country or the world; Android's
/// "join the community" lock has no iPhone counterpart and the strip is shown as it is.
/// Hidden while loading, on an error and in demo mode, as Android hides a broken card.
struct ResultSimilarScans: View {
  @EnvironmentObject var s: Store
  let scan: Scan
  @State private var items: [CommunityScanItem]?
  @State private var scope: String?
  @State private var viewer: ResultPhotoStart?

  var body: some View {
    Group {
      if let items {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: Space.sm) {
            Icon("ic_garden", size: 20).foregroundStyle(tone("primary"))
            Text(s.r("similar_scans_title")).appFont(.title).foregroundStyle(ink)
          }
          Text(subtitle(items.count)).appFont(.bodySmall).foregroundStyle(ink)
            .padding(.top, Space.xs)
          if items.isEmpty {
            Text(s.r("similar_scans_empty")).appFont(.body).foregroundStyle(ink)
              .padding(.top, Space.md)
          } else {
            ScrollView(.horizontal, showsIndicators: false) {
              HStack(alignment: .top, spacing: Space.sm) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                  cell(item, index: index, all: items)
                }
              }
            }
            .padding(.top, Space.md)
          }
        }
        .surfaceCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("similarScans")
      }
    }
    .task(id: scan.id) { await load() }
    .fullScreenCover(item: $viewer) { start in
      CommunityPhotoViewer(urls: start.urls, start: start.index)
    }
  }

  private func subtitle(_ count: Int) -> String {
    let label = scope ?? s.r("community_scope_global")
    if count == 0 { return s.r("similar_scans_subtitle_region", label) }
    return s.rq("similar_scans_subtitle_count", count, count, label)
  }

  private func cell(_ item: CommunityScanItem, index: Int, all: [CommunityScanItem]) -> some View {
    Button {
      let urls = all.compactMap { CommunityAPI.thumbURL($0.thumb_path) }
      if let url = CommunityAPI.thumbURL(item.thumb_path), let start = urls.firstIndex(of: url) {
        viewer = ResultPhotoStart(urls: urls, index: start)
      }
    } label: {
      VStack(alignment: .leading, spacing: Space.xs) {
        if let url = CommunityAPI.thumbURL(item.thumb_path) {
          RemotePhoto(url: url, corner: Radius.small)
            .frame(width: 160, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
        } else {
          PhotoPlaceholder().frame(width: 160, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
        }
        Text(ResultCopy.className(item.disease ?? "", s.russian)).appFont(.bodyMedium)
          .foregroundStyle(ink).lineLimit(1)
        let when = s.ago(item.created_at)
        if !when.isEmpty {
          Text(when).appFont(.caption).foregroundStyle(ink).lineLimit(1)
        }
      }
      .frame(width: 160, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func load() async {
    guard !s.demo, items == nil, let disease = ResultVerdict.classKey(scan.result) else { return }
    let species = ResultState.speciesName(scan.result)
    do {
      let reply: CommunityScans = try await API.fetch(
        ResultSimilar.request(disease: disease, species: species))
      scope = ResultSimilar.scope(reply, russian: s.russian)
      items = ResultSimilar.filter(reply.items, disease: disease, species: species)
    } catch {
      items = nil
    }
  }
}

/// The photos and the first one a full-screen viewer opens on.
struct ResultPhotoStart: Identifiable {
  let urls: [URL]
  let index: Int
  var id: Int { index }
}
