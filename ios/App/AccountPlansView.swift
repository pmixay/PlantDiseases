import SwiftUI

extension PlanCatalog {
  /// The `plans` key of the bundled `AndroidContent.json`, written by `android_content.py`.
  static let bundled: PlanCatalog? = {
    guard let url = Bundle.main.url(forResource: "AndroidContent", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? PlanCatalog.decode(data)
  }()
}

/// Free, Plus and Pro side by side: what each includes, the daily limits and the
/// preliminary prices. View only: paid plans cannot be bought yet (Android
/// `ProUi.PAYMENTS_OPEN = false`), so there is no purchase button.
struct PlansView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @State private var yearly = false

  init() {}

  var body: some View {
    ScrollView {
      if let catalog = PlanCatalog.bundled {
        VStack(alignment: .leading, spacing: 20) {
          PlansStatus()
          Picker(s.t("Period", "Период"), selection: $yearly) {
            Text(s.t("Monthly", "На месяц")).tag(false)
            Text(s.t("Yearly", "На год")).tag(true)
          }
          .pickerStyle(.segmented)
          PlansGrid(catalog: catalog, yearly: yearly)
          ForEach(PlanTier.allCases, id: \.self) { tier in
            PlanExtras(tier: tier, current: session.signedIn && session.tier.rawValue == tier.rawValue)
          }
          PlansFootnote(catalog: catalog)
        }
        .padding(Metrics.gap)
      } else {
        StateNote(icon: "list.bullet.rectangle", text: s.t("Plans are unavailable.", "Тарифы недоступны."))
      }
    }
    .navigationTitle(s.t("Plans", "Тарифы"))
    .navigationBarTitleDisplayMode(.large)
    .task { await session.loadEntitlements() }
  }
}

/// The member's plan, or for a guest the way to a free account.
private struct PlansStatus: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session

  var body: some View {
    if session.signedIn {
      Label {
        Text(status)
      } icon: {
        Image(systemName: "checkmark.seal.fill").foregroundStyle(leaf)
      }
      .font(.headline)
    } else {
      Button {
        Task { _ = await session.requireAccount(.plans) }
      } label: {
        Text(s.t("Sign in for free", "Войти бесплатно")).frame(maxWidth: .infinity)
      }
      .glassButton(prominent: true)
      .controlSize(.large)
    }
  }

  private var status: String {
    let name = PlanCatalog.planName(PlanTier(rawValue: session.tier.rawValue) ?? .free, ru: s.russian)
    guard session.tier != .free else { return s.t("Free plan", "Бесплатный тариф") }
    if let until = session.entitlements?.valid_until.flatMap(AccountDate.parse) {
      let date = until.formatted(.dateTime.day().month().year().locale(Locale(identifier: s.locale)))
      return s.t("\(name) is active until \(date)", "\(name) активен до \(date)")
    }
    return s.t("\(name) is active", "\(name) активен")
  }
}

/// Prices and daily limits in three columns.
private struct PlansGrid: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let catalog: PlanCatalog
  let yearly: Bool

  var body: some View {
    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 12) {
      GridRow {
        Text(s.t("Per day", "В день")).font(.caption.bold())
        ForEach(PlanTier.allCases, id: \.self) { tier in
          Text(PlanCatalog.planName(tier, ru: s.russian))
            .font(.headline)
            .gridColumnAlignment(.trailing)
        }
      }
      GridRow {
        Text(yearly ? s.t("Price a year", "Цена за год") : s.t("Price a month", "Цена за месяц"))
          .font(.caption.bold())
        ForEach(PlanTier.allCases, id: \.self) { tier in
          Text(price(tier)).font(.subheadline.bold()).multilineTextAlignment(.trailing)
        }
      }
      Divider()
      ForEach(catalog.features, id: \.self) { feature in
        GridRow {
          Text(PlanCatalog.featureName(feature, ru: s.russian)).font(.subheadline)
          ForEach(PlanTier.allCases, id: \.self) { tier in
            Text(catalog.limit(tier, feature).map { "\($0)" } ?? "-")
              .font(.subheadline.monospacedDigit())
          }
        }
      }
    }
    .card()
  }

  private func price(_ tier: PlanTier) -> String {
    guard tier != .free else { return "0" }
    guard let amount = catalog.price(tier, yearly: yearly) else { return "-" }
    return amount.formatted(
      .currency(code: catalog.currency)
        .precision(.fractionLength(0...2))
        .locale(Locale(identifier: s.russian ? "ru_RU" : "en_US")))
  }
}

/// What a plan adds beyond its limits (Android `plan_*_benefit_*`).
private struct PlanExtras: View {
  @EnvironmentObject var s: Store
  let tier: PlanTier
  let current: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(PlanCatalog.planName(tier, ru: s.russian)).font(.title3.bold())
        Spacer()
        if current { Chip(text: s.t("Your current plan", "Ваш текущий план"), icon: "checkmark") }
      }
      Text(tagline).font(.subheadline.bold())
      ForEach(extras, id: \.self) { line in
        Label {
          Text(line)
        } icon: {
          Image(systemName: "leaf.fill").foregroundStyle(leaf)
        }
      }
    }
    .card(current ? leaf.opacity(0.16) : soft)
  }

  private var tagline: String {
    switch tier {
    case .free: return s.t("Included with a free account", "Входит в бесплатный аккаунт")
    case .plus: return s.t("For everyday plant care", "Для повседневного ухода за растениями")
    case .pro:
      return s.t(
        "For collectors and plants that need real help",
        "Для коллекционеров и растений, которым нужна настоящая помощь")
    }
  }

  private var extras: [String] {
    switch tier {
    case .free:
      return [s.t("Aqua scans on your phone, no daily limit", "Проверки Aqua на телефоне без дневного лимита")]
    case .plus:
      return [
        s.t("Full lunar calendar for every plant", "Полный лунный календарь для каждого растения"),
        s.t("Smarter AI Plant Doctor answers", "Более умные ответы ИИ-врача растений"),
        s.t("Your questions rank higher in the Community", "Ваши вопросы выше в ленте сообщества"),
      ]
    case .pro:
      return [
        s.t("Everything in Plus", "Всё, что есть в Plus"),
        s.t(
          "The most capable AI Plant Doctor, with step-by-step plans",
          "Самый мощный ИИ-врач растений, с планом лечения по шагам"),
        s.t("Your questions rank highest in the Community", "Ваши вопросы выше всех в ленте сообщества"),
        s.t("New features as they arrive", "Новые возможности по мере появления"),
      ]
    }
  }
}

private struct PlansFootnote: View {
  @EnvironmentObject var s: Store
  let catalog: PlanCatalog

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !catalog.paymentsOpen {
        Label {
          Text(
            s.t(
              "Payments are not open yet. Paid plans cannot be bought in the app for now.",
              "Оплата пока не открыта. Платные тарифы пока нельзя купить в приложении."))
        } icon: {
          Image(systemName: "info.circle.fill").foregroundStyle(leaf)
        }
      }
      Text(s.t("Prices are preliminary.", "Цены предварительные.")).font(.caption.bold())
      if let guest = catalog.guest {
        Text(guestNote(guest)).font(.caption.bold())
      }
    }
  }

  private func guestNote(_ guest: [String: Int]) -> String {
    let parts = catalog.features.compactMap { feature -> String? in
      guard let n = guest[feature] else { return nil }
      return "\(PlanCatalog.featureName(feature, ru: s.russian)): \(n)"
    }
    return s.t("Without an account, per day: ", "Без аккаунта, в день: ") + parts.joined(separator: ", ")
  }
}
