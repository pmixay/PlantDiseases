import SwiftUI

/// The sheet a guest sees in place when an action needs an account (Android
/// `ui/account/QuickSignIn` and `EmailAuthController`): why an account helps, the account
/// disclosure once per version, email sign-in, registration with the six-digit code,
/// password reset, then the nickname of a new account. It closes itself once the user is a
/// member, and the waiting `requireAccount` callers continue.
struct QuickSignIn: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  let reason: SignInReason
  @State private var mode = AccountForm.Mode.signIn
  @State private var confirmClose = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) { content }
          .padding(Metrics.gap)
          .animation(.default, value: session.phase)
          .animation(.default, value: mode)
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { closeButton }
      .confirmationDialog(
        s.t("Leave account creation?", "Прервать создание аккаунта?"), isPresented: $confirmClose,
        titleVisibility: .visible
      ) {
        Button(s.t("Cancel and stay Guest", "Отменить и остаться гостем"), role: .destructive) {
          Task {
            try? await session.cancelSignup()
            dismiss()
          }
        }
        Button(s.t("Finish later", "Завершить позже")) { dismiss() }
      }
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
    .onChange(of: session.signedIn) { _, signedIn in
      if signedIn { dismiss() }
    }
  }

  @ViewBuilder private var content: some View {
    switch session.phase {
    case .restoring:
      StateNote(icon: "person.crop.circle", text: s.t("Restoring account…", "Восстанавливаем аккаунт…"))
    case .verification(let step):
      AccountCodeStep(step: step)
    case .profileRequired(let frozen):
      AccountNicknameStep(frozen: frozen)
    case .member:
      StateNote(icon: "checkmark.circle", text: s.t("Signed in", "Вы вошли"))
    case .guest, .unavailable:
      start
    }
  }

  @ViewBuilder private var start: some View {
    if mode == .signIn || !session.disclosureAccepted {
      AccountHeadline(reason: reason)
    }
    if session.phase == .unavailable {
      AccountUnavailableNote()
    }
    if session.disclosureAccepted {
      AccountForm(mode: $mode)
    } else {
      AccountDisclosureCard()
    }
  }

  @ToolbarContentBuilder private var closeButton: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button(s.t("Cancel", "Отмена")) {
        switch session.phase {
        case .verification:
          Task {
            await session.cancelVerification()
            dismiss()
          }
        case .profileRequired:
          confirmClose = true
        default:
          dismiss()
        }
      }
    }
  }
}

/// What an account adds, worded for the action that asked.
private struct AccountHeadline: View {
  @EnvironmentObject var s: Store
  let reason: SignInReason

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.title2.bold())
      ForEach(benefits, id: \.self) { benefit in
        Label {
          Text(benefit)
        } icon: {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(leaf)
        }
      }
    }
  }

  private var title: String {
    switch reason {
    case .post: return s.t("Sign in to ask the community", "Войдите, чтобы спросить сообщество")
    case .answer: return s.t("Sign in to answer", "Войдите, чтобы ответить")
    case .like: return s.t("Sign in to like posts and answers", "Войдите, чтобы ставить лайки")
    case .follow: return s.t("Sign in to follow posts", "Войдите, чтобы следить за публикациями")
    case .share: return s.t("Sign in to share scans", "Войдите, чтобы делиться сканами")
    case .doctor: return s.t("Sign in to ask the AI Plant Doctor", "Войдите, чтобы спросить ИИ-врача растений")
    case .plans: return s.t("Sign in for free", "Войти бесплатно")
    case .general:
      return s.t("Sign in to take part in the community", "Войдите, чтобы участвовать в сообществе")
    }
  }

  private var benefits: [String] {
    [
      s.t("Like posts and helpful answers", "Ставить лайки постам и полезным ответам"),
      s.t("Answer questions and reply to others", "Отвечать на вопросы и комментировать"),
      s.t("Ask your own questions and share scans", "Задавать свои вопросы и делиться сканами"),
      s.t("Get the community's answers on your scans", "Получать ответы сообщества по своим сканам"),
    ]
  }
}

/// The account disclosure, accepted once per version before the first request that sends
/// an identity (Android `withAccountDisclosure`). Accepting it also accepts the rules.
private struct AccountDisclosureCard: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(s.t("Before you sign in", "Перед входом")).font(.headline)
      Text(AccountTexts.disclosure(ru: s.russian)).font(.callout)
      Text(AccountTexts.rulesAcceptance(ru: s.russian)).font(.callout.bold())
      AccountLegalLinks()
      Button {
        session.acceptDisclosure()
      } label: {
        Text(s.t("Accept and continue", "Принять и продолжить")).frame(maxWidth: .infinity)
      }
      .glassButton(prominent: true).controlSize(.large)
    }
    .card()
  }
}

/// The community rules in the app and the hosted privacy policy.
struct AccountLegalLinks: View {
  @EnvironmentObject var s: Store
  @State private var rules = false

  var body: some View {
    HStack(spacing: 10) {
      Button(s.t("Community Rules", "Правила сообщества")) { rules = true }
        .glassButton()
      Link(
        s.t("Privacy policy", "Политика конфиденциальности"),
        destination: AccountTexts.privacyURL
      )
      .glassButton()
    }
    .font(.callout)
    .sheet(isPresented: $rules) {
      NavigationStack { CommunityRulesView() }
    }
  }
}

private struct AccountUnavailableNote: View {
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
      .glassButton().disabled(busy)
    }
    .card()
  }
}

/// Wording shared by the sheet and the profile, from Android's strings.
enum AccountTexts {
  static let privacyURL = URL(string: "https://pdis.arbuz.lol/privacy.html")!

  static func disclosure(ru: Bool) -> String {
    ru
      ? "При входе через Яндекс или VK PlantDiseases получает идентификатор, отображаемое имя и аватар вашей учётной записи у провайдера. При входе по почте адрес и пароль отправляются напрямую в сервис аккаунтов PlantDiseases; пароль хранится только в виде стойкого хеша. Приложение и сервис аккаунтов используют постоянный идентификатор установки и идентификаторы сессий для защиты и управления аккаунтом. Публикации сообщества, связанные способы входа, push-уведомления аккаунта и удаление связаны с вашим аккаунтом. Локальные сканирования и записи сада остаются на устройстве."
      : "With Yandex or VK, PlantDiseases receives your provider identity, display name, and avatar. With email sign-in, your email address and password are sent directly to the PlantDiseases account service; the password is stored only as a memory-hard hash. The app and account service use stable installation and session identifiers to secure and manage your account. Community posts, linked methods, account push notifications, and deletion are associated with your account. Local scans and garden entries remain on this device."
  }

  static func rulesAcceptance(ru: Bool) -> String {
    ru
      ? "Создавая аккаунт, вы принимаете Правила сообщества: что можно публиковать в Сообществе и как работает модерация."
      : "By creating an account you accept the Community Rules: what you may publish in Community and how moderation works."
  }
}
