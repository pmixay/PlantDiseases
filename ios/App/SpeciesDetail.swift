import SwiftUI

/// The only species page: photos, description, general care, pet safety, flowering, native
/// range, common problems and community scans of the species.
struct SpeciesDetail: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let name: String
  @State private var info: SpeciesInfo?
  @State private var profile: SpeciesProfile?
  @State private var care: ScanCarePlan?
  @State private var diseases: SpeciesDiseases?
  @State private var community: [SpeciesCommunityScans.Item] = []
  @State private var infoState = LoadState.loading
  @State private var photo: SpeciesPhotoItem?

  enum LoadState { case loading, done, failed }

  init(name: String) { self.name = name }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Metrics.gap) {
        header
        gallery
        about
        careSection
        floweringSection
        rangeSection
        problemsSection
        communitySection
      }.padding(.horizontal, Metrics.gap).padding(.top, 8).padding(.bottom, 24)
    }
    .navigationTitle(info?.title ?? name).navigationBarTitleDisplayMode(.inline)
    .task(id: name + s.locale) { await load() }
    .fullScreenCover(item: $photo) { item in
      SpeciesPhotoViewer(url: item.url)
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(info?.title ?? name).font(.title.bold())
      if info?.title != nil, info?.title != name { Text(name).italic() }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var gallery: some View {
    let photos = info?.photos ?? []
    if !photos.isEmpty {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 10) {
          ForEach(photos, id: \.self) { url in
            Button {
              photo = SpeciesPhotoItem(url: url)
            } label: {
              RemotePhoto(url: url).frame(width: 220, height: 160)
            }.buttonStyle(.plain).accessibilityLabel(s.t("Open photo", "Открыть фото"))
          }
        }
      }
    }
  }

  @ViewBuilder private var about: some View {
    switch infoState {
    case .loading:
      ProgressView().frame(maxWidth: .infinity)
    case .failed:
      StateNote(
        icon: "wifi.slash",
        text: s.t("The species could not be loaded.", "Не удалось загрузить сведения о виде."),
        action: s.t("Try again", "Повторить")
      ) { Task { await load() } }
    case .done:
      if let extract = info?.extract, !extract.isEmpty {
        ResultSection(title: s.t("About the species", "О виде"), icon: "text.book.closed") {
          Text(extract)
          if info?.translated == true {
            Text(s.t("Machine translated.", "Машинный перевод.")).font(.caption.bold())
          }
          if let credit = info?.image_credit, !credit.isEmpty {
            Text(s.t("Photo: ", "Фото: ") + credit + (info?.image_license.map { ", " + $0 } ?? ""))
              .font(.caption.bold())
          }
          if let page = info?.page_url, let url = URL(string: page) {
            Link(destination: url) {
              Label(s.t("Read more", "Читать дальше"), systemImage: "arrow.up.right.square")
            }
          }
        }
      } else if info == nil {
        Text(s.t("No description for this species yet.", "Описания этого вида пока нет."))
          .card()
      }
    }
  }

  @ViewBuilder private var careSection: some View {
    if let care {
      ResultSection(title: s.t("General care", "Общий уход"), icon: "heart") {
        if let summary = care.summary { Text(summary) }
        let facts = care.facts(s.russian)
        ForEach(facts.indices, id: \.self) { Chip(text: facts[$0].text, icon: facts[$0].icon) }
      }
    }
  }

  @ViewBuilder private var floweringSection: some View {
    if let months = profile?.months, months.contains(where: { $0 > 0 }) {
      ResultSection(title: s.t("Flowering", "Цветение"), icon: "camera.macro") {
        HStack(spacing: 4) {
          ForEach(0..<12, id: \.self) { i in
            VStack(spacing: 4) {
              RoundedRectangle(cornerRadius: 4)
                .fill(months[i] == 0 ? soft : leaf.opacity(months[i] == 1 ? 0.45 : 1))
                .frame(height: 28)
              Text(SpeciesLabels.month(i, s.russian)).font(.caption.bold())
            }
          }
        }.accessibilityElement(children: .ignore)
          .accessibilityLabel(s.t("Flowering by month", "Цветение по месяцам"))
        if let note = profile?.flowering?.indoor_note, !note.isEmpty { Text(note) }
        if let conditions = profile?.flowering_conditions, !conditions.isEmpty { Text(conditions) }
      }
    }
  }

  @ViewBuilder private var rangeSection: some View {
    if let range = profile?.native_range,
      !(range.zones ?? []).isEmpty || !(range.summary ?? "").isEmpty
    {
      ResultSection(title: s.t("Where it grows", "Где растёт"), icon: "globe.europe.africa") {
        if let summary = range.summary, !summary.isEmpty { Text(summary) }
        ForEach(range.zones ?? []) { zone in
          HStack {
            Image(systemName: zone.growsMore ? "circle.fill" : "circle")
              .font(.system(size: 8)).foregroundStyle(leaf)
            Text(zone.country ?? zone.country_code ?? "")
            Spacer()
            Text(zone.growsMore ? s.t("common", "часто") : s.t("rare", "редко")).font(.caption.bold())
          }
        }
      }
    }
  }

  @ViewBuilder private var problemsSection: some View {
    let list = diseases?.diseases ?? []
    ResultSection(title: s.t("Common problems", "Частые проблемы"), icon: "cross.case") {
      if list.isEmpty {
        ForEach(GuideTopics.all.filter { $0.id != "healthy" }) { topic in
          NavigationLink {
            GuideTopicView(topic: topic)
          } label: {
            rowLabel(topic.name(s.russian), note: nil)
          }.buttonStyle(.plain)
        }
      } else {
        ForEach(list) { item in
          if let key = SpeciesLabels.guideKey(item.doc_key) {
            NavigationLink {
              GuideTopicView(topic: GuideTopic(id: key))
            } label: {
              rowLabel(item.name ?? names[key]?[s.russian ? 1 : 0] ?? key, note: item.note)
            }.buttonStyle(.plain)
          } else {
            rowLabel(item.name ?? "", note: item.note)
          }
        }
      }
    }
  }

  private func rowLabel(_ title: String, note: String?) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.body.bold())
        if let note, !note.isEmpty { Text(note) }
      }
      Spacer()
      Image(systemName: "chevron.right").foregroundStyle(leaf)
    }.frame(minHeight: 44)
  }

  @ViewBuilder private var communitySection: some View {
    ResultSection(title: s.t("Community scans", "Сканы сообщества"), icon: "person.2") {
      if !session.signedIn {
        Text(
          s.t(
            "Sign in to see how other gardeners' plants of this species did.",
            "Войдите, чтобы увидеть сканы других садоводов с этим растением."))
        Button(s.t("Sign in", "Войти")) { Task { _ = await session.requireAccount(.general) } }
          .glassButton()
      } else if community.isEmpty {
        Text(s.t("No shared scans of this species yet.", "Сканов этого вида пока нет."))
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 10) {
            ForEach(community) { item in
              VStack(alignment: .leading, spacing: 4) {
                RemotePhoto(url: item.thumb).frame(width: 110, height: 110)
                Text(ResultCopy.className(item.disease ?? "", s.russian)).font(.caption.bold())
                  .frame(width: 110, alignment: .leading)
              }
            }
          }
        }
      }
    }
  }

  // MARK: data

  private func load() async {
    let key = SpeciesCache.key(name, s.locale)
    care = nil
    guard !s.demo else {
      infoState = .done
      return
    }
    if let cached = SpeciesCache.info[key] { info = cached; infoState = .done }
    else { infoState = .loading }
    async let loadedInfo: SpeciesInfo? = try? await API.fetch(
      ScanRequests.speciesInfo(name, locale: s.locale))
    async let loadedProfile: SpeciesProfile? = try? await API.fetch(
      ScanRequests.speciesProfile(name, common: nil, locale: s.locale))
    async let loadedDiseases: SpeciesDiseases? = try? await API.fetch(
      ScanRequests.speciesDiseases(name, common: nil, locale: s.locale))
    async let loadedCare: ScanCarePlan? = try? await API.fetch(
      ScanRequests.carePlan(disease: "healthy", species: name, locale: s.locale, purpose: "species"))
    let (i, p, d, c) = await (loadedInfo, loadedProfile, loadedDiseases, loadedCare)
    if let i, i.hasContent {
      info = i
      SpeciesCache.info[key] = i
      infoState = .done
    } else if info == nil {
      infoState = i == nil ? .failed : .done
    }
    if let p, p.hasContent { profile = p }
    if let d, d.available != false { diseases = d }
    if let c, c.available != false { care = c }
    if session.signedIn,
      let scans: SpeciesCommunityScans = try? await API.fetch(
        ScanRequests.communityBySpecies(name))
    {
      community = scans.items ?? []
    }
  }
}

struct SpeciesPhotoItem: Identifiable {
  let url: URL
  var id: String { url.absoluteString }
}

/// A species photo on black, with a glass close button.
struct SpeciesPhotoViewer: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject var s: Store
  let url: URL
  var body: some View {
    ZStack(alignment: .topTrailing) {
      Color.black.ignoresSafeArea()
      AsyncImage(url: url) { phase in
        if let image = phase.image {
          image.resizable().scaledToFit()
        } else {
          ProgressView().tint(.white)
        }
      }
      Button {
        dismiss()
      } label: {
        Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
      }.glassCapsule(interactive: true).padding(Metrics.gap)
        .accessibilityLabel(s.t("Close", "Закрыть"))
    }
  }
}
