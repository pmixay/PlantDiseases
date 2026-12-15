import SwiftUI

/// The disease guide: searchable, grouped by kind, one page per class of the head, all of it
/// bundled so it works offline.
struct Guide: View {
  @EnvironmentObject var s: Store
  @State private var query = ""

  init() {}

  var body: some View {
    let found = GuideTopics.search(query, russian: s.russian, content: AndroidContent.bundled)
    List {
      if found.isEmpty {
        StateNote(
          icon: "magnifyingglass",
          text: s.t("Nothing found. Try another word.", "Ничего не найдено. Попробуйте другое слово."))
          .listRowBackground(Color.clear)
      }
      ForEach(GuideTopic.Category.allCases, id: \.rawValue) { category in
        let rows = found.filter { $0.category == category }
        if !rows.isEmpty {
          Section(category.title(s)) {
            ForEach(rows) { topic in
              NavigationLink {
                GuideTopicView(topic: topic)
              } label: {
                HStack(spacing: 12) {
                  BundledPhoto(name: topic.photoName).scaledToFill()
                    .frame(width: Metrics.thumb, height: Metrics.thumb)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                  Text(topic.name(s.russian)).font(.body.bold())
                }.frame(minHeight: Metrics.thumb)
              }
            }
          }
        }
      }
    }
    .searchable(text: $query, prompt: s.t("Search the guide", "Поиск по справочнику"))
    .navigationTitle(s.t("Disease guide", "Справочник болезней"))
  }
}

/// One page of the guide: the photo, the description and the care and treatment texts.
struct GuideTopicView: View {
  @EnvironmentObject var s: Store
  let topic: GuideTopic

  init(topic: GuideTopic) { self.topic = topic }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Metrics.gap) {
        BundledPhoto(name: topic.photoName).scaledToFit().frame(maxWidth: .infinity)
          .clipShape(RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous))
        Text(topic.name(s.russian)).font(.title.bold())
        if let card = AndroidContent.bundled?.cards[topic.id] {
          VStack(alignment: .leading, spacing: 10) { OfflineCare(card: card) }.card()
        }
      }.padding(.horizontal, Metrics.gap).padding(.top, 8).padding(.bottom, 24)
    }
    .navigationTitle(topic.name(s.russian)).navigationBarTitleDisplayMode(.inline)
  }
}
