import SwiftUI

// The design system. Every screen builds from these pieces, so the Liquid Glass calls and
// their fallbacks for systems before iOS 26 live in this one file. Screens never call
// `glassEffect`, `GlassEffectContainer` or the glass button styles directly.
//
// Two layers, as on the system itself:
//  - content (photos, cards, lists, text) is opaque or softly tinted: `card()`;
//  - controls that float above content (bars, action rows, chips over a photo, floating
//    buttons) are Liquid Glass: `glass()`, `glassCapsule()`, `glassButton()`, `bottomBar`.
// Glass never sits behind reading text in a scrolling page, and glass is not stacked on glass.
//
// Text is always the primary label colour. `leaf`, `soft` and `danger` tint icons, fills
// and controls, never body text, and text is not faded with opacity or `.secondary`.

let leaf = Color(red: 0.06, green: 0.59, blue: 0.27)
let soft = leaf.opacity(0.08)
let danger = Color(red: 0.80, green: 0.16, blue: 0.14)

enum Metrics {
  static let corner: CGFloat = 22
  static let control: CGFloat = 16
  static let gap: CGFloat = 16
  static let thumb: CGFloat = 56
}

extension View {
  /// A content card: padded, full width, softly tinted, continuous corners.
  func card(_ tint: Color = soft, corner: CGFloat = Metrics.corner) -> some View {
    padding(Metrics.gap).frame(maxWidth: .infinity, alignment: .leading)
      .background(tint, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
  }

  /// Liquid Glass behind a floating control group. A material stands in before iOS 26.
  @ViewBuilder
  func glass(corner: CGFloat = Metrics.corner, tint: Color? = nil, interactive: Bool = false)
    -> some View
  {
    if #available(iOS 26.0, *) {
      glassEffect(
        Glass.regular.tint(tint).interactive(interactive), in: .rect(cornerRadius: corner))
    } else {
      background(
        .regularMaterial, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
  }

  /// Liquid Glass in a capsule: chips, badges over a photo, floating round buttons.
  @ViewBuilder
  func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
    if #available(iOS 26.0, *) {
      glassEffect(Glass.regular.tint(tint).interactive(interactive), in: .capsule)
    } else {
      background(.regularMaterial, in: Capsule())
    }
  }

  /// The button look: glass on iOS 26 and later, bordered before. `prominent` is the one
  /// main action of a screen and takes the tint.
  @ViewBuilder
  func glassButton(prominent: Bool = false) -> some View {
    if #available(iOS 26.0, *) {
      if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
    } else {
      if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }
  }

  /// A bar pinned to the bottom of a scrolling page. On iOS 26 the page's scroll edge
  /// effect continues under it; before, it is a plain safe-area inset.
  @ViewBuilder
  func bottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
    if #available(iOS 26.0, *) {
      safeAreaBar(edge: .bottom) { bar() }
    } else {
      safeAreaInset(edge: .bottom) { bar() }
    }
  }

  /// Soft blur where scrolling content meets the bars, instead of a hard line.
  @ViewBuilder
  func softScrollEdges() -> some View {
    if #available(iOS 26.0, *) {
      scrollEdgeEffectStyle(.soft, for: .all)
    } else {
      self
    }
  }

  /// Lets a header photo continue, mirrored and blurred, under the bars around it.
  @ViewBuilder
  func extendsUnderBars() -> some View {
    if #available(iOS 26.0, *) {
      backgroundExtensionEffect()
    } else {
      self
    }
  }

  /// List section titles in the page ink, bold, instead of the system's grey small caps.
  func inkSectionTitles() -> some View { headerProminence(.increased) }

  /// The system draws a section footer grey: this keeps it a caption in the page ink.
  func inkFooter() -> some View { font(.caption.bold()).foregroundStyle(.primary) }

  /// The tab bar shrinks while the page scrolls down and comes back on the way up.
  @ViewBuilder
  func tabBarShrinksOnScroll() -> some View {
    if #available(iOS 26.0, *) {
      tabBarMinimizeBehavior(.onScrollDown)
    } else {
      self
    }
  }
}

/// The role of the scanner tab. From iOS 27 the tab bar shows a prominent tab as its own
/// button beside the others, which is where the app's main action belongs.
var scannerTabRole: TabRole? {
  if #available(iOS 27.0, *) { return .prominent }
  return nil
}

/// Groups neighbouring glass controls so they share one sampling region and merge when
/// they touch. Before iOS 26 it is only a container.
struct GlassGroup<Content: View>: View {
  var spacing: CGFloat? = nil
  @ViewBuilder var content: Content
  var body: some View {
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: spacing) { content }
    } else {
      content
    }
  }
}

/// A floating row of actions at the bottom of a page. On iOS 26 and later the buttons are
/// the glass (`glassButton()`), grouped so they sample the page together and merge when they
/// touch: there is no second glass surface behind them. Before, a material bar carries them.
struct ActionBar<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: 10) {
        HStack(spacing: 10) { content }
      }
      .padding(.horizontal, Metrics.gap).padding(.vertical, 8)
    } else {
      HStack(spacing: 10) { content }
        .padding(10).frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, Metrics.gap).padding(.bottom, 6)
    }
  }
}

/// A small label in a capsule: status, counts, filters. `tint` colours the fill, the text
/// stays in the label colour.
struct Chip: View {
  let text: String
  var icon: String? = nil
  var tint: Color = leaf
  var body: some View {
    HStack(spacing: 6) {
      if let icon { Image(systemName: icon).foregroundStyle(tint) }
      Text(text).font(.caption.bold())
    }
    .padding(.horizontal, 10).padding(.vertical, 6)
    .background(tint.opacity(0.14), in: Capsule())
  }
}

/// A section title inside a scrolling page: bold, with an optional regular caption under it.
struct SectionHeader: View {
  let title: String
  var caption: String? = nil
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.title3.bold())
      if let caption { Text(caption).font(.caption) }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The empty, failed and loading states of a list or page, in one look.
struct StateNote: View {
  let icon: String
  let text: String
  var action: String? = nil
  var run: (() -> Void)? = nil
  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 40)).foregroundStyle(leaf)
      Text(text).multilineTextAlignment(.center)
      if let action, let run { Button(action, action: run).glassButton() }
    }.padding(28).frame(maxWidth: .infinity)
  }
}

/// A photo shipped in the app bundle as a loose file (the class photos of the guide).
/// SwiftUI's `Image(_:)` looks only in asset catalogs, so the file is read through UIKit.
struct BundledPhoto: View {
  let name: String
  var body: some View {
    if let photo = UIImage(named: name) {
      Image(uiImage: photo).resizable()
    } else {
      ZStack {
        soft
        Image(systemName: "leaf").foregroundStyle(leaf)
      }
    }
  }
}

/// A photo from the network with the brand placeholder while it loads or when it fails.
struct RemotePhoto: View {
  let url: URL?
  var corner: CGFloat = Metrics.control
  var body: some View {
    AsyncImage(url: url) { phase in
      if let image = phase.image {
        image.resizable().scaledToFill()
      } else {
        ZStack {
          soft
          Image(systemName: "leaf").foregroundStyle(leaf)
        }
      }
    }.clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
  }
}
