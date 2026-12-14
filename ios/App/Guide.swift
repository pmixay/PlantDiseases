import SwiftUI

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
