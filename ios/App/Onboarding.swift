import SwiftUI
import UIKit

/// First launch, as Android's `OnboardingActivity`: the nine-second product preview
/// (`activity_onboarding_intro.xml`, shown until it has been seen once), then the privacy
/// page (`activity_onboarding.xml`) with "Agree and start". Demo mode skips it unless
/// a UI test asks for it (`-FirstLaunch`), and then keeps nothing.
struct Onboarding: View {
  @EnvironmentObject var s: Store
  @AppStorage("introPreviewSeen") private var previewSeen = false
  @State private var disclosure: Bool
  let finish: () -> Void

  init(finish: @escaping () -> Void) {
    self.finish = finish
    _disclosure = State(initialValue: UserDefaults.standard.bool(forKey: "introPreviewSeen"))
  }

  var body: some View {
    NavigationStack {
      if disclosure {
        OnboardingDisclosure(finish: finish)
      } else {
        OnboardingIntroPage(seen: { if !s.demo { previewSeen = true } }) {
          if !s.demo { previewSeen = true }
          withAnimation(.easeOut(duration: 0.25)) { disclosure = true }
        }
      }
    }
  }
}

/// The product preview on the dark intro palette (`intro_*` colours): the app name, the
/// question, the summary, and a panel where a leaf photo is scanned, a cause is found and
/// the result goes to the garden, with the scene's icon, title and text under it.
struct OnboardingIntroPage: View {
  @EnvironmentObject var s: Store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let seen: () -> Void
  let next: () -> Void
  @State private var start = Date()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: Space.sm) {
          Icon("ic_leaf", size: 24).foregroundStyle(tone("intro_accent"))
          Text(s.r("app_name")).appFont(size: TextSize.titleSmall, weight: .medium)
        }
        Text(s.r("intro_title")).appFont(size: 32, weight: .black).padding(.top, Space.lg)
        Text(s.r("intro_summary")).appFont(size: TextSize.titleSmall).padding(.top, Space.sm)
        panel.padding(.top, Space.lg)
      }
      .foregroundStyle(tone("intro_ink"))
      .padding(.horizontal, Space.xl2).padding(.vertical, Space.lg)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(tone("intro_background").ignoresSafeArea())
    .toolbar(.hidden, for: .navigationBar)
    .preferredColorScheme(.dark)
    .bottomBar {
      ActionBar {
        Button(action: next) {
          Text(s.r("intro_continue")).appFont(size: TextSize.titleSmall, weight: .medium)
            .foregroundStyle(tone("intro_background"))
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        .glassButton(prominent: true)
        .tint(tone("intro_accent"))
        .controlSize(.large)
        .accessibilityIdentifier("introContinue")
      }
    }
    .task {
      // The preview counts as seen once it has played to the end, as on Android.
      if still { seen() } else {
        try? await Task.sleep(nanoseconds: UInt64(OnboardingIntroPage.duration) * 1_000_000)
        if !Task.isCancelled { seen() }
      }
    }
  }

  static let findingMS: Double = 2800
  static let gardenMS: Double = 5900
  static let duration: Double = 9000

  /// Reduce Motion and VoiceOver get the last frame at once, as Android does with
  /// animations off or touch exploration on.
  private var still: Bool { reduceMotion || UIAccessibility.isVoiceOverRunning }

  private var panel: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { context in
      let ms = still
        ? OnboardingIntroPage.duration
        : min(OnboardingIntroPage.duration, context.date.timeIntervalSince(start) * 1000)
      panelBody(ms)
    }
    .background(tone("intro_panel"), in: RoundedRectangle(cornerRadius: Radius.introPanel, style: .continuous))
    .clipShape(RoundedRectangle(cornerRadius: Radius.introPanel, style: .continuous))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(s.r("intro_example_description")))
  }

  private func panelBody(_ ms: Double) -> some View {
    VStack(spacing: 0) {
      ZStack(alignment: .topLeading) {
        IntroArtwork(ms: ms).frame(height: 190).frame(maxWidth: .infinity).clipped()
        Text(s.r("intro_example")).appFont(.caption)
          .padding(.horizontal, Space.md).padding(.vertical, Space.xs)
          .background(tone("intro_panel"), in: RoundedRectangle(cornerRadius: Radius.introPanel, style: .continuous))
          .padding(Space.md)
        VStack {
          Spacer()
          GeometryReader { geo in
            Rectangle().fill(tone("intro_accent"))
              .frame(width: geo.size.width * ms / OnboardingIntroPage.duration, height: 3)
          }
          .frame(height: 3)
        }
      }
      .frame(height: 190)
      HStack(spacing: Space.md) {
        sceneIcon(ms).foregroundStyle(tone("intro_accent"))
        VStack(alignment: .leading, spacing: 0) {
          Text(sceneTitle(ms)).appFont(size: TextSize.titleSmall, weight: .medium)
          Text(sceneBody(ms)).appFont(.body)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(Space.md)
      .frame(minHeight: 68)
    }
  }

  @ViewBuilder private func sceneIcon(_ ms: Double) -> some View {
    if ms < OnboardingIntroPage.findingMS {
      Icon("ic_scan", size: 28)
    } else if ms < OnboardingIntroPage.gardenMS {
      Icon("ic_search", size: 28)
    } else {
      Icon("ic_garden", size: 28)
    }
  }

  private func sceneTitle(_ ms: Double) -> String {
    if ms < OnboardingIntroPage.findingMS { return s.r("intro_photo_title") }
    if ms < OnboardingIntroPage.gardenMS { return s.r("intro_finding_title") }
    return s.r("intro_garden_title")
  }

  private func sceneBody(_ ms: Double) -> String {
    if ms < OnboardingIntroPage.findingMS { return s.r("intro_photo_body") }
    if ms < OnboardingIntroPage.gardenMS { return s.r("intro_finding_body") }
    return s.r("intro_garden_body")
  }
}

extension Radius {
  /// `bg_onboarding_intro_panel`: the 24 corners of the intro panel and its label.
  static let introPanel: CGFloat = 24
}

/// Android's `OnboardingIntroArtwork`: the leaf photo slowly zooming on the spot, a scan
/// frame with a sweeping line, then a ring on the spot, then a small garden entry with a
/// tick sliding in at the bottom. `ms` is the time into the nine-second preview.
struct IntroArtwork: View {
  let ms: Double

  private static let photo: UIImage? =
    UIImage(named: "onboarding_intro_leaf.jpg") ?? UIImage(named: "leaf_spot.jpg")

  var body: some View {
    Canvas { context, size in
      draw(in: &context, size: size)
    }
    .accessibilityHidden(true)
  }

  private func phase(_ start: Double, _ end: Double) -> Double {
    let t = min(max((ms - start) / (end - start), 0), 1)
    return t * t * (3 - 2 * t)
  }

  private func draw(in context: inout GraphicsContext, size: CGSize) {
    let w = size.width
    let h = size.height
    guard w > 0, h > 0 else { return }
    let unit = min(w, h) / 240
    let accent = tone("intro_accent")
    let panel = tone("intro_panel")
    let image = IntroArtwork.photo
    let photoSize = image?.size ?? CGSize(width: w, height: h)
    let crop = max(w / photoSize.width, h / photoSize.height)
    let focus = CGPoint(
      x: w / 2 + (0.69 - 0.5) * photoSize.width * crop,
      y: h / 2 + (0.46 - 0.5) * photoSize.height * crop)

    // The photo, zooming on the spot, under a dark shade.
    let scale = crop * (1 + 0.15 * phase(0, OnboardingIntroPage.gardenMS))
    let photoRect = CGRect(
      x: focus.x - photoSize.width * 0.69 * scale, y: focus.y - photoSize.height * 0.46 * scale,
      width: photoSize.width * scale, height: photoSize.height * scale)
    if let image {
      context.draw(Image(uiImage: image), in: photoRect)
    }
    let shadeInk = Color(red: 0.063, green: 0.110, blue: 0.075)
    context.fill(
      Path(CGRect(origin: .zero, size: size)),
      with: .linearGradient(
        Gradient(colors: [
          shadeInk.opacity(0.47), shadeInk.opacity(0.03), shadeInk.opacity(0.40),
        ]),
        startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

    let finding = phase(OnboardingIntroPage.findingMS - 300, OnboardingIntroPage.findingMS + 450)
    drawScan(in: &context, w: w, h: h, unit: unit, accent: accent, opacity: 1 - finding)
    drawFocus(in: &context, focus: focus, unit: unit, accent: accent, opacity: finding)
    let entry = phase(OnboardingIntroPage.gardenMS - 180, OnboardingIntroPage.gardenMS + 700)
    drawGardenEntry(
      in: &context, h: h, unit: unit, accent: accent, panel: panel, image: image,
      appearance: entry)
  }

  private func drawScan(
    in context: inout GraphicsContext, w: CGFloat, h: CGFloat, unit: CGFloat, accent: Color,
    opacity: Double
  ) {
    guard opacity > 0 else { return }
    let frame = CGRect(x: w * 0.12, y: h * 0.23, width: w * 0.76, height: h * 0.61)
    let arm = 14 * unit
    var corners = Path()
    corners.move(to: CGPoint(x: frame.minX, y: frame.minY + arm))
    corners.addLine(to: CGPoint(x: frame.minX, y: frame.minY))
    corners.addLine(to: CGPoint(x: frame.minX + arm, y: frame.minY))
    corners.move(to: CGPoint(x: frame.maxX - arm, y: frame.minY))
    corners.addLine(to: CGPoint(x: frame.maxX, y: frame.minY))
    corners.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + arm))
    corners.move(to: CGPoint(x: frame.maxX, y: frame.maxY - arm))
    corners.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
    corners.addLine(to: CGPoint(x: frame.maxX - arm, y: frame.maxY))
    corners.move(to: CGPoint(x: frame.minX + arm, y: frame.maxY))
    corners.addLine(to: CGPoint(x: frame.minX, y: frame.maxY))
    corners.addLine(to: CGPoint(x: frame.minX, y: frame.maxY - arm))
    let style = StrokeStyle(lineWidth: 2 * unit, lineCap: .round, lineJoin: .round)
    context.stroke(corners, with: .color(accent.opacity(0.94 * opacity)), style: style)

    let sweep = phase(280, OnboardingIntroPage.findingMS - 100)
    let y = frame.minY + frame.height * sweep
    var line = Path()
    line.move(to: CGPoint(x: frame.minX + 4 * unit, y: y))
    line.addLine(to: CGPoint(x: frame.maxX - 4 * unit, y: y))
    context.stroke(
      line, with: .color(accent.opacity(0.94 * sin(sweep * .pi) * opacity)), style: style)
  }

  private func drawFocus(
    in context: inout GraphicsContext, focus: CGPoint, unit: CGFloat, accent: Color,
    opacity: Double
  ) {
    guard opacity > 0 else { return }
    let radius = (34 - 12 * opacity) * unit
    let ring = Path(
      ellipseIn: CGRect(
        x: focus.x - radius, y: focus.y - radius, width: radius * 2, height: radius * 2))
    context.fill(ring, with: .color(accent.opacity(0.16 * opacity)))
    context.stroke(ring, with: .color(accent.opacity(opacity)), lineWidth: 2 * unit)
    let outer = radius + 5 * unit
    let halo = Path(
      ellipseIn: CGRect(x: focus.x - outer, y: focus.y - outer, width: outer * 2, height: outer * 2))
    context.stroke(halo, with: .color(accent.opacity(0.49 * opacity)), lineWidth: unit)
  }

  private func drawGardenEntry(
    in context: inout GraphicsContext, h: CGFloat, unit: CGFloat, accent: Color, panel: Color,
    image: UIImage?, appearance: Double
  ) {
    guard appearance > 0 else { return }
    var layer = context
    layer.translateBy(x: 18 * unit, y: h - (76 - 12 * (1 - appearance)) * unit)
    layer.scaleBy(x: unit, y: unit)
    layer.opacity = appearance
    layer.fill(
      Path(roundedRect: CGRect(x: 0, y: 0, width: 96, height: 58), cornerRadius: 14),
      with: .color(panel.opacity(0.96)))
    if let image {
      layer.draw(Image(uiImage: image), in: CGRect(x: 7, y: 7, width: 44, height: 44))
    }
    layer.fill(Path(ellipseIn: CGRect(x: 60, y: 16, width: 26, height: 26)), with: .color(accent))
    var tick = Path()
    tick.move(to: CGPoint(x: 67, y: 29))
    tick.addLine(to: CGPoint(x: 71, y: 33))
    tick.addLine(to: CGPoint(x: 79, y: 25))
    layer.stroke(tick, with: .color(panel), style: StrokeStyle(lineWidth: 2, lineCap: .round))
  }
}

/// The privacy page (`activity_onboarding.xml`): the leaf badge, the title, the rows on
/// how photos are handled, the privacy policy link, the agreement line and "Agree and
/// start". Android's model-training row is left out: this app sends no photo for training.
struct OnboardingDisclosure: View {
  @EnvironmentObject var s: Store
  let finish: () -> Void

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        IconBadge(icon: "ic_leaf", size: 88, iconSize: 44)
        Text(s.r("onboarding_title")).appFont(.headline).foregroundStyle(ink)
          .multilineTextAlignment(.center).padding(.top, Space.lg)
        VStack(alignment: .leading, spacing: Space.xl) {
          row(title: s.r("onboarding_secure_title"), text: s.r("onboarding_secure_body")) {
            Icon("ic_shield_check", size: 24)
          }
          row(title: s.r("onboarding_anonymous_title"), text: s.r("onboarding_anonymous_body")) {
            Icon("ic_lock", size: 24)
          }
        }
        .padding(.top, Space.xl3)
        NavigationLink {
          PrivacyPolicyView()
        } label: {
          Text(s.r("consent_privacy_link")).appFont(size: TextSize.titleSmall, weight: .medium)
            .foregroundStyle(tone("primary"))
            .padding(.horizontal, Space.md).frame(minHeight: 48)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("privacyPolicy")
        .padding(.top, Space.lg)
        Text(s.r("onboarding_agree_note")).appFont(size: TextSize.bodySmall, weight: .bold)
          .foregroundStyle(ink).multilineTextAlignment(.center)
          .padding(.top, Space.md)
      }
      .padding(.horizontal, Space.xl2).padding(.top, Space.xl3).padding(.bottom, Space.lg)
      .frame(maxWidth: .infinity)
    }
    .pageBackground()
    .toolbar(.hidden, for: .navigationBar)
    .bottomBar {
      ActionBar {
        Button(action: finish) {
          Text(s.r("onboarding_start")).appFont(size: TextSize.titleSmall, weight: .medium)
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        .glassButton(prominent: true)
        .controlSize(.large)
        .accessibilityIdentifier("start")
      }
    }
  }

  /// A 48pt icon circle beside a 16 bold title and its 14 text.
  private func row<Glyph: View>(title: String, text: String, @ViewBuilder glyph: () -> Glyph)
    -> some View
  {
    HStack(alignment: .center, spacing: Space.lg) {
      glyph().foregroundStyle(tone("primary"))
        .frame(width: 48, height: 48)
        .background(tone("icon_bg"), in: Circle())
      VStack(alignment: .leading, spacing: Space.xxs) {
        Text(title).appFont(size: TextSize.titleSmall, weight: .bold).foregroundStyle(ink)
        Text(text).appFont(.body).foregroundStyle(ink)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
  }
}
