import SwiftUI

/// A failed request: title, one line, a retry button, and for a refused allowance the sign-in
/// or plans button.
struct ScanProblemCard: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let problem: ScanProblem
  var retry: (() -> Void)?
  @State private var plans = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(danger)
        Text(problem.title(s)).font(.headline)
      }
      Text(problem.detail(s))
      HStack {
        if problem.retryable, let retry {
          Button(s.t("Try again", "Повторить"), action: retry).glassButton()
        }
        switch problem.refusal?.offer {
        case .signIn:
          Button(MeteredRefusal.signInButton(s)) {
            Task { _ = await session.requireAccount(.plans) }
          }.glassButton()
        case .plans:
          Button(MeteredRefusal.plansButton(s)) { plans = true }.glassButton()
        default:
          EmptyView()
        }
      }
    }
    .card(danger.opacity(0.10))
    .navigationDestination(isPresented: $plans) { PlansView() }
    .accessibilityElement(children: .contain)
  }
}

/// A titled card of the result page.
struct ResultSection<Content: View>: View {
  let title: String
  var icon: String? = nil
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        if let icon { Image(systemName: icon).foregroundStyle(leaf) }
        Text(title).font(.headline)
      }
      content
    }.card()
  }
}

/// A bulleted list. The bullet is a symbol, not a text character.
struct BulletList: View {
  let items: [String]
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(items.indices, id: \.self) { i in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(leaf)
          Text(items[i])
        }
      }
    }
  }
}

/// Text with the light markup of the AI replies: bold runs and links to guide pages.
struct MarkupView: View {
  @EnvironmentObject var s: Store
  let raw: String
  var body: some View {
    let pieces = MarkupText.pieces(raw)
    VStack(alignment: .leading, spacing: 6) {
      Text(attributed(pieces))
      ForEach(guideKeys(pieces), id: \.self) { key in
        NavigationLink {
          GuideTopicView(topic: GuideTopic(id: key))
        } label: {
          Label(names[key]?[s.russian ? 1 : 0] ?? key, systemImage: "book")
        }.glassButton()
      }
    }
  }
  private func attributed(_ pieces: [MarkupText.Piece]) -> AttributedString {
    var out = AttributedString()
    for piece in pieces {
      switch piece {
      case .text(let t): out += AttributedString(t)
      case .bold(let t):
        var run = AttributedString(t)
        run.inlinePresentationIntent = .stronglyEmphasized
        out += run
      case .guide(let key): out += AttributedString(names[key]?[s.russian ? 1 : 0] ?? key)
      }
    }
    return out
  }
  private func guideKeys(_ pieces: [MarkupText.Piece]) -> [String] {
    var seen = [String]()
    for case .guide(let key) in pieces where !seen.contains(key) { seen.append(key) }
    return seen
  }
}
