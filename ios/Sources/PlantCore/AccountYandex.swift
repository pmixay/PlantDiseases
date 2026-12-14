import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Yandex ID sign-in as an OAuth authorization code with PKCE (RFC 7636, S256) and no client
/// secret. The app compiles the button only under `YANDEX_SIGN_IN`, because the redirect URI
/// must first be registered on the Yandex OAuth client; this part is plain Foundation so it
/// is tested either way.
enum YandexOAuth {
  /// The public client id of the Android app (`yandexClientId` in
  /// `android/app/build.gradle.kts`). The account service accepts only tokens of this client.
  static let clientID = "2b439944bb4c4e33b85e20290aca6c7f"
  static let callbackScheme = "plantdiseases"
  /// The one redirect URI; it must be registered on the Yandex client.
  static let redirectURI = "plantdiseases://oauth/yandex"
  static let authorizeURL = URL(string: "https://oauth.yandex.ru/authorize")!
  static let tokenURL = URL(string: "https://oauth.yandex.ru/token")!

  /// One sign-in attempt: the secret verifier and the state that ties the answer to it.
  struct Attempt: Equatable {
    let verifier: String
    let state: String

    init(verifier: String, state: String) {
      self.verifier = verifier
      self.state = state
    }

    /// Fresh random values: a 43-character verifier (32 random bytes) and a 22-character state.
    init() {
      var generator = SystemRandomNumberGenerator()
      verifier = YandexOAuth.base64URL((0..<32).map { _ in UInt8.random(in: 0...255, using: &generator) })
      state = YandexOAuth.base64URL((0..<16).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    var challenge: String { YandexOAuth.challenge(for: verifier) }

    var authorizeURL: URL {
      var parts = URLComponents(url: YandexOAuth.authorizeURL, resolvingAgainstBaseURL: false)!
      parts.queryItems = [
        URLQueryItem(name: "response_type", value: "code"),
        URLQueryItem(name: "client_id", value: YandexOAuth.clientID),
        URLQueryItem(name: "redirect_uri", value: YandexOAuth.redirectURI),
        URLQueryItem(name: "code_challenge", value: challenge),
        URLQueryItem(name: "code_challenge_method", value: "S256"),
        URLQueryItem(name: "state", value: state),
      ]
      return parts.url!
    }

    /// The authorization code of a redirect, after checking that it answers this attempt.
    func code(from callback: URL) throws -> String {
      guard callback.scheme == YandexOAuth.callbackScheme,
        let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false)
      else { throw AccountError.invalid }
      var query = [String: String]()
      for item in parts.queryItems ?? [] { query[item.name] = item.value ?? "" }
      // Some providers answer in the fragment.
      if let fragment = parts.fragment {
        for pair in fragment.split(separator: "&") {
          let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
          if kv.count == 2 { query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
        }
      }
      guard query["state"] == state else { throw AccountError.invalid }
      if query["error"] == "access_denied" { throw AccountError.cancelled }
      if query["error"] != nil { throw AccountError.server(400, "provider_unavailable") }
      guard let code = query["code"], !code.isEmpty else { throw AccountError.invalid }
      return code
    }

    /// `POST /token` with the verifier and no client secret.
    func tokenRequest(code: String) -> URLRequest {
      var request = URLRequest(url: YandexOAuth.tokenURL, timeoutInterval: 30)
      request.httpMethod = "POST"
      request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      request.httpBody = Data(
        YandexOAuth.form([
          ("grant_type", "authorization_code"), ("code", code),
          ("client_id", YandexOAuth.clientID), ("code_verifier", verifier),
          ("redirect_uri", YandexOAuth.redirectURI),
        ]).utf8)
      return request
    }
  }

  struct Token: Decodable {
    let access_token: String
    let token_type: String?
    let expires_in: Int?
  }

  static func challenge(for verifier: String) -> String {
    base64URL(PKCEHash.sha256(Array(verifier.utf8)))
  }

  static func base64URL(_ bytes: [UInt8]) -> String {
    Data(bytes).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  static func form(_ fields: [(String, String)]) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return fields.map { key, value in
      key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
    }.joined(separator: "&")
  }
}

/// SHA-256 (FIPS 180-4) for the PKCE challenge. CryptoKit is not available where the core
/// is tested, and this is the only hash the app needs.
enum PKCEHash {
  private static let k: [UInt32] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ]

  static func sha256(_ message: [UInt8]) -> [UInt8] {
    var h: [UInt32] = [
      0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ]
    var data = message
    let bitLength = UInt64(message.count) &* 8
    data.append(0x80)
    while data.count % 64 != 56 { data.append(0) }
    for shift in stride(from: 56, through: 0, by: -8) { data.append(UInt8((bitLength >> UInt64(shift)) & 0xff)) }

    func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    var w = [UInt32](repeating: 0, count: 64)
    for chunk in stride(from: 0, to: data.count, by: 64) {
      for i in 0..<16 {
        let b = chunk + i * 4
        w[i] = UInt32(data[b]) << 24 | UInt32(data[b + 1]) << 16 | UInt32(data[b + 2]) << 8 | UInt32(data[b + 3])
      }
      for i in 16..<64 {
        let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
        let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
        w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
      }
      var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
      for i in 0..<64 {
        let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
        let ch = (e & f) ^ (~e & g)
        let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
        let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
        let maj = (a & b) ^ (a & c) ^ (b & c)
        let t2 = s0 &+ maj
        hh = g
        g = f
        f = e
        e = d &+ t1
        d = c
        c = b
        b = a
        a = t1 &+ t2
      }
      h[0] = h[0] &+ a
      h[1] = h[1] &+ b
      h[2] = h[2] &+ c
      h[3] = h[3] &+ d
      h[4] = h[4] &+ e
      h[5] = h[5] &+ f
      h[6] = h[6] &+ g
      h[7] = h[7] &+ hh
    }
    return h.flatMap { word in (0..<4).map { UInt8((word >> UInt32(24 - $0 * 8)) & 0xff) } }
  }
}
