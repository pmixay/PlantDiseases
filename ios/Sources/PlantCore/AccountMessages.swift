import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A refused or failed account request.
enum AccountError: Error, Equatable {
  /// The service answered with an error status and its `error.code`.
  case server(Int, String?)
  /// No answer: offline, timed out, or the connection dropped.
  case network
  /// The action needs a signed-in member and there is none.
  case signedOut
  /// The account cannot be trusted right now (a refresh failed for a transient reason).
  case unavailable
  /// The answer did not have the expected shape.
  case invalid
  /// The Keychain refused to keep or remove a credential.
  case storage
  /// Signed out on this phone, but the server revocation could neither run nor be queued.
  case logoutNotDurable
  /// The account had already been created when the user tried to finish or cancel it.
  case signupAlreadyConfirmed
  /// A signup is in progress; it must be finished or cancelled first.
  case signupInProgress
  /// The user closed the Yandex page.
  case cancelled

  var code: String? {
    if case .server(_, let code) = self { return code }
    return nil
  }
  var status: Int? {
    if case .server(let status, _) = self { return status }
    return nil
  }

  /// Network trouble, a server error or a rate limit: the request may work later.
  var isTransient: Bool {
    switch self {
    case .network: return true
    case .server(let status, _): return status >= 500 || status == 429 || status == 408
    default: return false
    }
  }

  /// A 401 that says the access token or its session is no longer valid (as opposed to a
  /// wrong password on a reauthentication, which is also a 401).
  var isSessionRejection: Bool {
    guard case .server(401, let code) = self else { return false }
    return code == nil || code == "auth_required" || code == "session_revoked"
  }

  /// A refresh failure after which the stored credential can never work again.
  var endsSession: Bool {
    switch self {
    case .server(401, _): return true
    case .server(409, let code): return code == "deletion_pending" || code == "signup_confirmation_required"
    default: return false
    }
  }

  static func from(status: Int, body: Data) -> AccountError {
    let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
    let code = (json?["error"] as? [String: Any])?["code"] as? String
    return .server(status, code)
  }

  static func from(_ error: Error) -> AccountError {
    if let error = error as? AccountError { return error }
    if error is URLError { return .network }
    if error is DecodingError { return .invalid }
    return .network
  }
}

/// The step a failure happened in: some codes read differently per step (Android
/// `emailAuthErrorMessage` and `accountErrorMessage`).
enum AccountAction {
  case signIn, register, verify, resetRequest, resetConfirm, nickname, profile, reauth, other
}

/// Every account message the app shows, in both languages. The wording is Android's
/// (`res/values/strings.xml` and `values-ru/strings.xml`).
enum AccountMessage: Equatable {
  case emailInvalid, passwordInvalid, passwordsDiffer, codeInvalid, nicknameRequired
  case nicknameInvalid, nicknameTaken, nicknameCooldown
  case credentials, registration, reauthPassword
  case rateLimited, emailUnavailable, deletionPending, invalidCode, codeExpired
  case alreadyRegistered, providerUnavailable, identityLinked, retryOnline, generic
  case logoutNotDurable, alreadyConfirmed, unavailable, signedOut, cancelled
  case resetDone

  func text(ru: Bool) -> String {
    let pair = strings
    return ru ? pair.1 : pair.0
  }

  private var strings: (String, String) {
    switch self {
    case .emailInvalid:
      return ("Enter a valid email address.", "Введите корректный адрес электронной почты.")
    case .passwordInvalid:
      return (
        "Use at least 8 characters, not a common password.",
        "Введите не менее 8 символов, не распространённый пароль."
      )
    case .passwordsDiffer: return ("Passwords do not match.", "Пароли не совпадают.")
    case .codeInvalid:
      return ("Enter the 6-digit code from the email.", "Введите 6-значный код из письма.")
    case .nicknameRequired: return ("Enter a nickname", "Введите псевдоним")
    case .nicknameInvalid:
      return (
        "Choose a different nickname and try again.",
        "Выберите другой псевдоним и повторите попытку."
      )
    case .nicknameTaken: return ("That nickname is already in use.", "Этот псевдоним уже занят.")
    case .nicknameCooldown:
      return (
        "Your nickname can be changed once every 30 days.", "Псевдоним можно менять раз в 30 дней."
      )
    case .credentials:
      return (
        "The email address or password was not accepted.", "Адрес почты или пароль не принят."
      )
    case .registration:
      return (
        "Couldn't create an account with those details. Check them or sign in instead.",
        "Не удалось создать аккаунт с этими данными. Проверьте их или попробуйте войти."
      )
    case .reauthPassword: return ("That password was not accepted.", "Пароль не принят.")
    case .rateLimited:
      return (
        "Too many attempts. Wait a few minutes and try again.",
        "Слишком много попыток. Подождите несколько минут и попробуйте снова."
      )
    case .emailUnavailable:
      return (
        "Email sign-in is temporarily unavailable. Try again later.",
        "Вход по почте временно недоступен. Попробуйте позже."
      )
    case .deletionPending:
      return (
        "This account is scheduled for deletion and cannot sign in.",
        "Этот аккаунт поставлен на удаление, вход недоступен."
      )
    case .invalidCode:
      return (
        "That code did not work. Check the 6 digits or request a new code.",
        "Код не подошёл. Проверьте 6 цифр или запросите новый код."
      )
    case .codeExpired:
      return (
        "That code has expired. Start again to get a new code.",
        "Срок действия кода истёк. Начните заново, чтобы получить новый код."
      )
    case .alreadyRegistered:
      return (
        "This email is already registered. Sign in with it, or reset the password if you forgot it.",
        "Эта почта уже зарегистрирована. Войдите с ней или сбросьте пароль, если забыли его."
      )
    case .providerUnavailable:
      return (
        "The sign-in provider is temporarily unavailable.", "Провайдер входа временно недоступен."
      )
    case .identityLinked:
      return (
        "That sign-in identity already belongs to an account.",
        "Эти данные входа уже принадлежат аккаунту."
      )
    case .retryOnline:
      return (
        "The account request is still pending. Check your connection and try again.",
        "Запрос аккаунта ещё не завершён. Проверьте подключение и повторите попытку."
      )
    case .generic:
      return (
        "The account request could not be completed.", "Не удалось выполнить запрос аккаунта."
      )
    case .logoutNotDurable:
      return (
        "Signed out for now, but the app could not securely save or finish sign-out. Reopen the app while online and try again.",
        "Текущий выход выполнен, но приложению не удалось надёжно сохранить или завершить его. Откройте приложение при подключении к интернету и повторите попытку."
      )
    case .alreadyConfirmed:
      return (
        "Account creation had already completed. If the account is not shown, sign in again to manage or delete it.",
        "Создание аккаунта уже завершилось. Если аккаунт не отображается, войдите снова, чтобы управлять им или удалить его."
      )
    case .unavailable:
      return (
        "Account temporarily unavailable. Check your connection and try again later.",
        "Аккаунт временно недоступен. Проверьте подключение и повторите попытку позже."
      )
    case .signedOut: return ("Sign in to continue.", "Войдите, чтобы продолжить.")
    case .cancelled: return ("Sign-in cancelled", "Вход отменён")
    case .resetDone:
      return (
        "Password updated. Sign in with your new password.",
        "Пароль обновлён. Войдите с новым паролем."
      )
    }
  }

  /// The message for a failed request in the given step.
  static func of(_ error: AccountError, action: AccountAction = .other) -> AccountMessage {
    switch error {
    case .network: return .retryOnline
    case .logoutNotDurable: return .logoutNotDurable
    case .signupAlreadyConfirmed: return .alreadyConfirmed
    case .unavailable: return .unavailable
    case .signedOut: return .signedOut
    case .cancelled: return .cancelled
    case .server(let status, let code): return of(status: status, code: code, action: action)
    default: return .generic
    }
  }

  private static func of(status: Int, code: String?, action: AccountAction) -> AccountMessage {
    switch code {
    case "rate_limited": return .rateLimited
    case "email_auth_unavailable": return .emailUnavailable
    case "deletion_pending": return .deletionPending
    case "identity_already_linked": return .identityLinked
    case "invalid_code": return .invalidCode
    case "pending_signup_expired", "pending_signup_replayed", "signup_completion_expired":
      return .codeExpired
    case "email_already_registered": return .alreadyRegistered
    case "invalid_password": return .passwordInvalid
    case "invalid_email": return .emailInvalid
    case "nickname_invalid": return .nicknameInvalid
    case "nickname_taken": return .nicknameTaken
    case "nickname_cooldown": return .nicknameCooldown
    case "provider_unavailable": return .providerUnavailable
    case "invalid_credentials": return action == .signIn ? .credentials : .generic
    case "invalid_registration", "registration_unavailable":
      return action == .register ? .registration : .generic
    case "reauth_required", "reauth_expired": return action == .reauth ? .reauthPassword : .generic
    default: return status == 429 ? .rateLimited : (status >= 500 ? .retryOnline : .generic)
    }
  }
}
