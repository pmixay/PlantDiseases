import SwiftUI

/// The Profile tab: the account (sign-in for a guest, the member's nickname, plan and
/// today's quotas), the plans, the language, the offline model and the legal pages.
struct Profile: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session

  var body: some View {
    Form {
      ProfileAccountSection()
      ProfilePlanSection()
      Section(s.t("Language", "Язык")) {
        Picker(s.t("Language", "Язык"), selection: $s.russian) {
          Text("English").tag(false)
          Text("Русский").tag(true)
        }
        .pickerStyle(.segmented)
      }
      ProfileAquaSection()
      ProfileAboutSection()
    }
    .navigationTitle(s.t("Profile", "Профиль"))
    .refreshable {
      await session.loadEntitlements()
      await session.loadAvatar()
    }
  }
}

/// The account row: what a guest can do, a signup to finish, or the member.
private struct ProfileAccountSection: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session

  var body: some View {
    Section {
      switch session.phase {
      case .restoring:
        Label {
          Text(s.t("Restoring account…", "Восстанавливаем аккаунт…"))
        } icon: {
          ProgressView()
        }
      case .member(let profile):
        NavigationLink {
          AccountManageView()
        } label: {
          ProfileMemberRow(nickname: profile.nickname)
        }
      case .profileRequired:
        ProfilePrompt(
          title: s.t("Choose a nickname", "Выберите псевдоним"),
          text: s.t(
            "A public nickname is required before the account is created.",
            "Публичный псевдоним нужен до создания аккаунта."),
          action: s.t("Finish creating account", "Завершить создание аккаунта"))
      case .unavailable:
        ProfileUnavailable()
      case .guest, .verification:
        ProfilePrompt(
          title: s.t("Sign in or create account", "Войти или создать аккаунт"),
          text: s.t(
            "Enjoy more features and a better experience. Photos and plants stay on this device.",
            "Больше функций и удобства в приложении. Снимки и растения остаются на устройстве."),
          action: s.t("Sign in", "Войти"))
      }
    } header: {
      Text(s.t("Account", "Аккаунт"))
    }
  }
}

private struct ProfileMemberRow: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let nickname: String

  var body: some View {
    HStack(spacing: 14) {
      AccountAvatar(url: session.avatarURL, size: Metrics.thumb)
      VStack(alignment: .leading, spacing: 4) {
        Text(nickname).font(.headline)
        Text(planName).font(.caption.bold())
      }
    }
    .padding(.vertical, 4)
  }

  private var planName: String {
    let tier = PlanTier(rawValue: session.tier.rawValue) ?? .free
    return s.t("Plan: ", "Тариф: ") + PlanCatalog.planName(tier, ru: s.russian)
  }
}

private struct ProfilePrompt: View {
  @EnvironmentObject var session: Session
  let title: String
  let text: String
  let action: String

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label {
        Text(title).font(.headline)
      } icon: {
        Image(systemName: "person.crop.circle.badge.plus").foregroundStyle(leaf)
      }
      Text(text).font(.callout)
      Button {
        Task { _ = await session.requireAccount(.general) }
      } label: {
        Text(action).frame(maxWidth: .infinity)
      }
      .glassButton(prominent: true)
      .controlSize(.large)
    }
    .padding(.vertical, 6)
  }
}

private struct ProfileUnavailable: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @State private var busy = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label {
        Text(AccountMessage.unavailable.text(ru: s.russian))
      } icon: {
        Image(systemName: "wifi.exclamationmark").foregroundStyle(danger)
      }
      Button(s.t("Retry account connection", "Повторить подключение аккаунта")) {
        busy = true
        Task {
          await session.retry()
          busy = false
        }
      }
      .glassButton()
      .disabled(busy)
    }
    .padding(.vertical, 6)
  }
}

/// The plan and today's quotas from the account service, and the plans screen.
private struct ProfilePlanSection: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session

  var body: some View {
    Section {
      if let entitlements = session.entitlements, session.signedIn {
        ForEach(entitlements.orderedQuotas) { quota in
          ProfileQuotaRow(quota: quota)
        }
      } else if session.signedIn {
        Text(s.t("Checking your plan…", "Проверяем тариф…"))
      }
      NavigationLink {
        PlansView()
      } label: {
        Label(s.t("See plans", "Посмотреть планы"), systemImage: "sparkles")
      }
    } header: {
      Text(session.signedIn ? s.t("Today's limits", "Лимиты на сегодня") : s.t("Plans", "Тарифы"))
    }
  }
}

private struct ProfileQuotaRow: View {
  @EnvironmentObject var s: Store
  let quota: Entitlements.Quota

  var body: some View {
    HStack {
      Text(PlanCatalog.featureName(quota.feature, ru: s.russian))
      Spacer()
      Text(
        s.t(
          "\(quota.remaining) of \(quota.daily_limit) left",
          "осталось \(quota.remaining) из \(quota.daily_limit)")
      )
      .font(.subheadline.bold().monospacedDigit())
    }
    .accessibilityElement(children: .combine)
  }
}

/// The offline Aqua model, kept from the guest-only profile.
private struct ProfileAquaSection: View {
  @EnvironmentObject var s: Store
  @State private var installed = Aqua.installed
  @State private var fetching = false

  var body: some View {
    Section("Aqua 2.7.5") {
      if installed {
        Label(s.t("Available offline", "Доступно офлайн"), systemImage: "checkmark.circle")
        Button(s.t("Remove model", "Удалить модель"), role: .destructive) {
          do {
            try FileManager.default.removeItem(at: Aqua.path)
            installed = false
          } catch { s.report(error) }
        }
      } else if fetching {
        ProgressView()
      } else {
        Button(s.t("Download offline model", "Скачать офлайн-модель")) {
          fetching = true
          Task {
            defer { fetching = false }
            do {
              try await Aqua.install()
              installed = true
            } catch { s.report(error) }
          }
        }
      }
    }
  }
}

private struct ProfileAboutSection: View {
  @EnvironmentObject var s: Store

  var body: some View {
    Section {
      NavigationLink {
        CommunityRulesView()
      } label: {
        Label(s.t("Community Rules", "Правила сообщества"), systemImage: "book")
      }
      Link(destination: AccountTexts.privacyURL) {
        Label(s.t("Privacy policy", "Политика конфиденциальности"), systemImage: "hand.raised")
      }
      Text(
        s.t(
          "Photos, scans and plants are stored on this device.",
          "Снимки, сканы и растения хранятся на устройстве."))
    }
  }
}

/// A member's round profile photo, or a person symbol.
struct AccountAvatar: View {
  let url: URL?
  var size: CGFloat = Metrics.thumb

  var body: some View {
    AsyncImage(url: url) { phase in
      if let image = phase.image {
        image.resizable().scaledToFill()
      } else {
        Image(systemName: "person.crop.circle.fill")
          .resizable().scaledToFit()
          .foregroundStyle(leaf)
      }
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .accessibilityHidden(true)
  }
}
