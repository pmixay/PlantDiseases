import SwiftUI

/// The community rules as native text, from the bundled `community_rules.html` (the same
/// file the Android app shows), in the app's language.
struct CommunityRulesView: View {
  @EnvironmentObject var s: Store
  private static let blocks: [RulesBlock] = {
    guard let url = Bundle.main.url(forResource: "community_rules", withExtension: "html"),
      let html = try? String(contentsOf: url, encoding: .utf8)
    else { return [] }
    return RulesParser.parse(html)
  }()

  var body: some View {
    Group {
      if Self.blocks.isEmpty {
        StateNote(
          icon: "doc.text",
          text: s.t("The rules could not be opened.", "Не удалось открыть правила."))
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(Array(Self.blocks.enumerated()), id: \.offset) { _, block in
              RulesBlockRow(block: block, russian: s.russian)
            }
          }
          .padding(Metrics.gap)
        }
      }
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.large)
  }

  private var title: String {
    Self.blocks.first { $0.kind == .title }?.text(ru: s.russian)
      ?? s.t("Community Rules", "Правила сообщества")
  }
}

private struct RulesBlockRow: View {
  let block: RulesBlock
  let russian: Bool

  var body: some View {
    switch block.kind {
    case .title:
      EmptyView()
    case .updated:
      Text(text).font(.caption.bold())
    case .heading:
      Text(text).font(.title3.bold()).padding(.top, 8)
    case .paragraph:
      Text(text)
    case .bullet:
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(leaf)
        Text(text)
      }
    }
  }

  private var text: AttributedString {
    var out = AttributedString()
    for run in block.runs(ru: russian) {
      var piece = AttributedString(run.text)
      if run.bold { piece.inlinePresentationIntent = .stronglyEmphasized }
      if let link = run.link { piece.link = link }
      out += piece
    }
    return out
  }
}
