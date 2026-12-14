import SwiftUI

/// Email sign-in, registration and password reset (Android `EmailAuthController`).
struct AccountForm: View {
  enum Mode: Equatable { case signIn, register, reset, resetConfirm }

  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Binding var mode: Mode
  @State private var email = ""
  @State private var password = ""
  @State private var confirm = ""
  @State private var code = ""
  @State private var busy = false
  @State private var problem: AccountProblem?
  @State private var notice: String?
  @State private var resetMinutes = 15
  @FocusState private var focus: AccountPolicy.Field?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      #if YANDEX_SIGN_IN
        if mode == .signIn { AccountYandexButton() }
      #endif
      AccountHeader(title: title, subtitle: subtitle)
      if let notice { AccountNoticeRow(text: notice) }
      fields
      if let problem, problem.field == nil { AccountProblemRow(text: problem.text) }
      AccountBusyButton(title: submitTitle, busy: busy, action: submit)
      links
    }
    .onChange(of: mode) { _, _ in
      problem = nil
      focus = nil
    }
  }

  @ViewBuilder private var fields: some View {
    if mode != .resetConfirm {
      AccountField(
        title: s.t("Email address", "Адрес электронной почты"), text: $email, field: .email,
        focus: $focus, content: .emailAddress, keyboard: .emailAddress, problem: problem
      )
      .submitLabel(mode == .reset ? .send : .next)
      .onSubmit {
        if mode == .reset { submit() } else { focus = .password }
      }
    }
    if mode == .resetConfirm {
      AccountField(
        title: s.t("6-digit code", "6-значный код"), text: $code, field: .code, focus: $focus,
        content: .oneTimeCode, keyboard: .numberPad, problem: problem)
    }
    if mode != .reset {
      AccountField(
        title: mode == .resetConfirm
          ? s.t("New password", "Новый пароль") : s.t("Password", "Пароль"),
        text: $password, field: .password, focus: $focus, secure: true,
        content: mode == .signIn ? UITextContentType.password : UITextContentType.newPassword, problem: problem,
        caption: mode == .signIn
          ? nil : s.t("At least 8 characters, not a common password.", "Не менее 8 символов, не распространённый пароль.")
      )
      .submitLabel(mode == .signIn ? .go : .next)
      .onSubmit {
        if mode == .signIn { submit() } else { focus = .confirm }
      }
    }
    if mode == .register || mode == .resetConfirm {
      AccountField(
        title: s.t("Confirm password", "Повторите пароль"), text: $confirm, field: .confirm,
        focus: $focus, secure: true, content: .newPassword, problem: problem
      )
      .submitLabel(.go)
      .onSubmit(submit)
    }
  }

  @ViewBuilder private var links: some View {
    switch mode {
    case .signIn:
      AccountLinkButton(title: s.t("Forgot password?", "Забыли пароль?")) { mode = .reset }
      AccountLinkButton(title: s.t("Create account", "Создать аккаунт")) { mode = .register }
    case .register:
      AccountLinkButton(title: s.t("I have an account: sign in", "У меня есть аккаунт: войти")) { mode = .signIn }
    case .reset:
      AccountLinkButton(title: s.t("I already have a code", "У меня уже есть код")) { mode = .resetConfirm }
      AccountLinkButton(title: s.t("Back to sign in", "Вернуться ко входу")) { mode = .signIn }
    case .resetConfirm:
      AccountLinkButton(title: s.t("Request a new code", "Запросить новый код")) { mode = .reset }
    }
  }

  private var title: String {
    switch mode {
    case .signIn: return s.t("Sign in with email", "Вход по почте")
    case .register: return s.t("Create account", "Регистрация по почте")
    case .reset: return s.t("Reset password", "Сброс пароля")
    case .resetConfirm: return s.t("Set a new password", "Новый пароль")
    }
  }

  private var subtitle: String {
    switch mode {
    case .signIn:
      return s.t(
        "Enter your email address and password to continue.",
        "Введите адрес почты и пароль, чтобы продолжить.")
    case .register:
      return s.t(
        "We will email a 6-digit verification code to confirm your address.",
        "Мы отправим 6-значный код на почту для подтверждения адреса.")
    case .reset:
      return s.t(
        "Enter your email address. If it is registered, we will send a 6-digit code.",
        "Введите адрес почты. Если аккаунт существует, мы отправим 6-значный код.")
    case .resetConfirm:
      let address = email.trimmingCharacters(in: .whitespaces)
      return s.t(
        "If \(address) is registered, a 6-digit code was sent (valid for \(resetMinutes) minutes). Changing your password signs out all devices.",
        "Если адрес \(address) зарегистрирован, на него отправлен 6-значный код (действует \(resetMinutes) мин.). Смена пароля завершит сессии на всех устройствах."
      )
    }
  }

  private var submitTitle: String {
    switch mode {
    case .signIn: return s.t("Sign in", "Войти")
    case .register: return s.t("Send verification code", "Отправить код")
    case .reset: return s.t("Send reset code", "Отправить код сброса")
    case .resetConfirm: return s.t("Change password", "Изменить пароль")
    }
  }

  private func submit() {
    problem = nil
    notice = nil
    switch mode {
    case .signIn:
      if let issue = AccountPolicy.credentialIssue(email: email, password: password) {
        return show(issue.1, at: issue.0)
      }
      run(.signIn) { try await session.signIn(email: email, password: password) }
    case .register:
      if let issue = AccountPolicy.credentialIssue(email: email, password: password)
        ?? AccountPolicy.newPasswordIssue(password, confirm: confirm)
      {
        return show(issue.1, at: issue.0)
      }
      run(.register) { try await session.register(email: email, password: password) }
    case .reset:
      guard AccountPolicy.emailIsValid(email) else { return show(.emailInvalid, at: .email) }
      run(.resetRequest) {
        let seconds = try await session.requestPasswordReset(email: email)
        resetMinutes = max(1, (seconds + 59) / 60)
        mode = .resetConfirm
        focus = .code
      }
    case .resetConfirm:
      guard AccountPolicy.codeIsValid(code) else { return show(.codeInvalid, at: .code) }
      if let issue = AccountPolicy.newPasswordIssue(password, confirm: confirm) {
        return show(issue.1, at: issue.0)
      }
      run(.resetConfirm) {
        try await session.confirmPasswordReset(email: email, code: code, newPassword: password)
        password = ""
        confirm = ""
        code = ""
        mode = .signIn
        notice = AccountMessage.resetDone.text(ru: s.russian)
      }
    }
  }

  private func show(_ message: AccountMessage, at field: AccountPolicy.Field?) {
    problem = AccountProblem(field: field, text: message.text(ru: s.russian))
    focus = field
  }

  private func run(_ action: AccountAction, _ work: @escaping () async throws -> Void) {
    guard !busy else { return }
    if session.demo { return show(.unavailable, at: nil) }
    busy = true
    focus = nil
    Task {
      do {
        try await work()
      } catch {
        let message = AccountMessage.of(AccountError.from(error), action: action)
        show(message, at: AccountProblem.field(for: message))
      }
      busy = false
    }
  }
}

/// The six-digit code of an email registration.
struct AccountCodeStep: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let step: VerificationStep
  @State private var code = ""
  @State private var busy = false
  @State private var problem: AccountProblem?
  @FocusState private var focus: AccountPolicy.Field?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      AccountHeader(
        title: s.t("Enter verification code", "Введите код"),
        subtitle: s.t(
          "Enter the 6-digit code sent to \(step.email). The code expires in \(step.minutes) minutes.",
          "Введите 6-значный код, отправленный на \(step.email). Код действует \(step.minutes) мин."))
      AccountField(
        title: s.t("6-digit code", "6-значный код"), text: $code, field: .code, focus: $focus,
        content: .oneTimeCode, keyboard: .numberPad, problem: problem,
        caption: s.t(
          "6 digits from the email. Check spam if you do not see it.",
          "6 цифр из письма. Если письма нет, проверьте папку Спам."))
      if let problem, problem.field == nil { AccountProblemRow(text: problem.text) }
      AccountBusyButton(title: s.t("Confirm code", "Подтвердить код"), busy: busy, action: submit)
      AccountLinkButton(title: s.t("Use a different email", "Указать другую почту")) {
        Task { await session.cancelVerification() }
      }
    }
    .onAppear { focus = .code }
  }

  private func submit() {
    guard !busy else { return }
    guard AccountPolicy.codeIsValid(code) else {
      problem = AccountProblem(field: .code, text: AccountMessage.codeInvalid.text(ru: s.russian))
      return
    }
    problem = nil
    busy = true
    Task {
      do {
        try await session.verify(code: code)
      } catch {
        let message = AccountMessage.of(AccountError.from(error), action: .verify)
        problem = AccountProblem(field: AccountProblem.field(for: message), text: message.text(ru: s.russian))
      }
      busy = false
    }
  }
}

/// The public nickname of a new account, with the rules it accepts.
struct AccountNicknameStep: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  /// The nickname already sent once: a retry must send exactly it.
  let frozen: String?
  @State private var nickname = ""
  @State private var busy = false
  @State private var problem: AccountProblem?
  @FocusState private var focus: AccountPolicy.Field?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      AccountHeader(
        title: s.t("Choose a nickname", "Выберите псевдоним"),
        subtitle: s.t(
          "A public nickname is required before the account is created. You can cancel and return to Guest.",
          "Публичный псевдоним нужен до создания аккаунта. Можно отменить и остаться гостем."))
      AccountField(
        title: s.t("Nickname", "Псевдоним"), text: $nickname, field: .nickname, focus: $focus,
        content: .nickname, problem: problem,
        caption: s.t(
          "3 to 24 letters of one alphabet, digits or _. Can be changed every 30 days.",
          "От 3 до 24 букв одного алфавита, цифр или _. Можно менять раз в 30 дней.")
      )
      .disabled(frozen != nil || busy)
      .submitLabel(.done)
      .onSubmit(submit)
      Text(AccountTexts.rulesAcceptance(ru: s.russian)).font(.callout)
      AccountLegalLinks()
      if let problem, problem.field == nil { AccountProblemRow(text: problem.text) }
      AccountBusyButton(
        title: frozen == nil
          ? s.t("Create account", "Создать аккаунт")
          : s.t("Finish creating account", "Завершить создание аккаунта"),
        busy: busy, action: submit)
      AccountLinkButton(title: s.t("Cancel and stay Guest", "Отменить и остаться гостем")) { cancel() }
        .disabled(busy)
    }
    .onAppear { nickname = frozen ?? nickname }
    .onChange(of: frozen) { _, value in nickname = value ?? nickname }
  }

  private func submit() {
    guard !busy else { return }
    if frozen == nil, let issue = AccountPolicy.nicknameIssue(nickname) {
      problem = AccountProblem(field: .nickname, text: issue.text(ru: s.russian))
      return
    }
    problem = nil
    busy = true
    Task {
      do {
        try await session.completeProfile(nickname: nickname)
      } catch {
        let message = AccountMessage.of(AccountError.from(error), action: .nickname)
        problem = AccountProblem(field: AccountProblem.field(for: message), text: message.text(ru: s.russian))
      }
      busy = false
    }
  }

  private func cancel() {
    busy = true
    Task {
      do {
        try await session.cancelSignup()
      } catch {
        let message = AccountMessage.of(AccountError.from(error), action: .nickname)
        problem = AccountProblem(field: nil, text: message.text(ru: s.russian))
      }
      busy = false
    }
  }
}

#if YANDEX_SIGN_IN
  /// Sign-in with Yandex ID in the system web sheet.
  private struct AccountYandexButton: View {
    @EnvironmentObject var s: Store
    @EnvironmentObject var session: Session
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
      VStack(alignment: .leading, spacing: 8) {
        Button {
          busy = true
          Task {
            do {
              try await session.signInWithYandex()
            } catch {
              let failure = AccountError.from(error)
              problem = failure == .cancelled ? nil : AccountMessage.of(failure, action: .signIn).text(ru: s.russian)
            }
            busy = false
          }
        } label: {
          Text(s.t("Sign in with Yandex ID", "Войти с Яндекс ID")).frame(maxWidth: .infinity)
        }
        .glassButton().controlSize(.large).disabled(busy || session.demo)
        if let problem { AccountProblemRow(text: problem) }
      }
    }
  }
#endif

/// A problem with a form, shown next to its field, or under the form when it has none.
struct AccountProblem: Equatable {
  let field: AccountPolicy.Field?
  let text: String

  static func field(for message: AccountMessage) -> AccountPolicy.Field? {
    switch message {
    case .emailInvalid, .alreadyRegistered: return .email
    case .passwordInvalid, .credentials, .reauthPassword: return .password
    case .passwordsDiffer: return .confirm
    case .codeInvalid, .invalidCode: return .code
    case .nicknameInvalid, .nicknameTaken, .nicknameRequired: return .nickname
    default: return nil
    }
  }
}

/// A labelled text field with its problem underneath.
struct AccountField: View {
  let title: String
  @Binding var text: String
  let field: AccountPolicy.Field
  var focus: FocusState<AccountPolicy.Field?>.Binding
  var secure = false
  var content: UITextContentType? = nil
  var keyboard: UIKeyboardType = .default
  var problem: AccountProblem? = nil
  var caption: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.subheadline.bold())
      input
        .textContentType(content)
        .keyboardType(keyboard)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .focused(focus, equals: field)
        .padding(12)
        .background(soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(message == nil ? Color.clear : danger, lineWidth: 1.5)
        }
        .accessibilityLabel(title)
      if let message {
        AccountProblemRow(text: message)
      } else if let caption {
        Text(caption).font(.caption)
      }
    }
  }

  private var message: String? { problem?.field == field ? problem?.text : nil }

  @ViewBuilder private var input: some View {
    if secure {
      SecureField("", text: $text)
    } else {
      TextField("", text: $text)
    }
  }
}

struct AccountHeader: View {
  let title: String
  let subtitle: String
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.title3.bold())
      Text(subtitle).font(.callout)
    }
  }
}

struct AccountProblemRow: View {
  let text: String
  var body: some View {
    Label {
      Text(text).font(.caption.bold())
    } icon: {
      Image(systemName: "exclamationmark.circle.fill").foregroundStyle(danger)
    }
    .accessibilityElement(children: .combine)
  }
}

struct AccountNoticeRow: View {
  let text: String
  var body: some View {
    Label {
      Text(text).font(.callout)
    } icon: {
      Image(systemName: "checkmark.circle.fill").foregroundStyle(leaf)
    }
  }
}

/// The one main action of a step. The label keeps its size while the spinner shows.
struct AccountBusyButton: View {
  let title: String
  let busy: Bool
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      ZStack {
        Text(title).opacity(busy ? 0 : 1)
        if busy { ProgressView() }
      }
      .frame(maxWidth: .infinity)
    }
    .glassButton(prominent: true)
    .controlSize(.large)
    .disabled(busy)
  }
}

struct AccountLinkButton: View {
  let title: String
  let action: () -> Void
  var body: some View {
    Button(title, action: action).font(.callout.bold()).tint(leaf)
  }
}
