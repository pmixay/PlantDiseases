import SwiftUI

/// Loaded species answers, kept for the life of the process so a card and the page behind it
/// do not ask twice.
@MainActor
enum SpeciesCache {
  static var info = [String: SpeciesInfo]()
  static var profile = [String: SpeciesProfile]()
  static func key(_ name: String, _ locale: String) -> String { locale + ":" + name.lowercased() }
}

/// The one reusable species card: a photo, the name and the start of the description. It opens
/// `SpeciesDetail`. Other screens embed this card, never their own species block.
struct SpeciesInfoCard: View {
  @EnvironmentObject var s: Store
  let name: String
  @State private var info: SpeciesInfo?
  @State private var loading = true

  init(name: String) { self.name = name }

  var body: some View {
    NavigationLink {
      SpeciesDetail(name: name)
    } label: {
      HStack(alignment: .top, spacing: 12) {
        if let url = info?.photos.first {
          RemotePhoto(url: url).frame(width: 72, height: 72)
        } else {
          Image(systemName: "leaf").font(.title2).foregroundStyle(leaf)
            .frame(width: 72, height: 72)
            .background(soft, in: RoundedRectangle(cornerRadius: Metrics.control, style: .continuous))
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(s.t("Species", "Вид растения")).font(.caption.bold())
          Text(info?.title ?? name).font(.headline).italic(info?.title == nil)
          if let extract = info?.extract, !extract.isEmpty {
            Text(extract).lineLimit(3)
          } else if loading {
            ProgressView()
          }
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").foregroundStyle(leaf)
      }.card()
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("speciesCard")
    .task(id: name + s.locale) { await load() }
  }

  private func load() async {
    let key = SpeciesCache.key(name, s.locale)
    if let cached = SpeciesCache.info[key] {
      info = cached
      loading = false
      return
    }
    guard !s.demo else { loading = false; return }
    loading = true
    defer { loading = false }
    if let reply: SpeciesInfo = try? await API.fetch(
      ScanRequests.speciesInfo(name, locale: s.locale)), reply.hasContent
    {
      SpeciesCache.info[key] = reply
      info = reply
    }
  }
}
