#if YANDEX_SIGN_IN
  import AuthenticationServices
  import UIKit

  /// Yandex ID in the system web sheet: authorization code with PKCE (S256), the state
  /// checked, the code exchanged for a Yandex token without a client secret. Compiled only
  /// under the Swift condition `YANDEX_SIGN_IN`, once `YandexOAuth.redirectURI` is registered
  /// on the Yandex OAuth client.
  @MainActor
  final class YandexWebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    /// A Yandex access token for the account service's exchange.
    static func token() async throws -> String {
      let attempt = YandexOAuth.Attempt()
      let flow = YandexWebSignIn()
      let callback = try await flow.authorize(attempt.authorizeURL)
      let code = try attempt.code(from: callback)
      let (data, response) = try await URLSession.shared.data(for: attempt.tokenRequest(code: code))
      guard (response as? HTTPURLResponse)?.statusCode == 200,
        let token = try? JSONDecoder().decode(YandexOAuth.Token.self, from: data),
        !token.access_token.isEmpty
      else { throw AccountError.server(503, "provider_unavailable") }
      return token.access_token
    }

    private func authorize(_ url: URL) async throws -> URL {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
        let web = ASWebAuthenticationSession(
          url: url, callbackURLScheme: YandexOAuth.callbackScheme
        ) { callback, error in
          if let callback {
            continuation.resume(returning: callback)
          } else if let error = error as? ASWebAuthenticationSessionError,
            error.code == .canceledLogin
          {
            continuation.resume(throwing: AccountError.cancelled)
          } else {
            continuation.resume(throwing: AccountError.network)
          }
        }
        web.presentationContextProvider = self
        web.prefersEphemeralWebBrowserSession = true
        session = web
        if !web.start() { continuation.resume(throwing: AccountError.server(503, "provider_unavailable")) }
      }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
      MainActor.assumeIsolated {
        let windows = UIApplication.shared.connectedScenes
          .compactMap { $0 as? UIWindowScene }
          .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
      }
    }
  }
#endif
