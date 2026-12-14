import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

struct Capabilities: Decodable {
  struct Family: Decodable {
    let id: String
    let available: Bool
  }
  let families: [Family]
  var frontier: Bool { families.contains { $0.id == "frontier" && $0.available } }
}

struct Plan: Decodable {
  struct Checkpoint: Decodable {
    let day: Int
    let check: String
  }
  let checkpoints: [Checkpoint]?
  let key_action: String?
  let light_tier: String?
  let humidity_target: String?
  let treatment: [String]?
  let follow_up_days: Int?
  let watering_days: Days?
  enum Days: Decodable {
    case interval(Int)
    case asNeeded
    init(from decoder: Decoder) throws {
      let value = try decoder.singleValueContainer()
      if let n = try? value.decode(Int.self), n > 0 {
        self = .interval(n)
      } else if try value.decode(String.self) == "as_needed" {
        self = .asNeeded
      } else {
        throw APIError.invalid
      }
    }
  }
}

struct Post: Decodable, Identifiable {
  struct Answer: Decodable, Identifiable {
    let id: String
    let body: String
    let state: String?
  }
  let id: String
  let title: String
  let body: String
  let answer_count: Int?
  let answers: [Answer]?
  let state: String?
}
struct Feed: Decodable {
  let items: [Post]
  let next_cursor: String?
}
struct ChatReply: Decodable {
  let reply: String?
  let fallback: String?
  let available: Bool
}
struct Identification: Decodable {
  struct Match: Decodable {
    let scientific_name: String?
    let common_names: [String]?
    let score: Float
  }
  let available: Bool
  let results: [Match]?
}

struct API {
  static let root = URL(string: "https://pdis.arbuz.lol/api/")!
  static func request(
    _ path: String, query: [String: String] = [:], body: Data? = nil,
    type: String = "application/json"
  ) -> URLRequest {
    var parts = URLComponents(
      url: root.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
    if !query.isEmpty {
      parts.queryItems = query.sorted { $0.key < $1.key }.map {
        URLQueryItem(name: $0.key, value: $0.value)
      }
    }
    var request = URLRequest(
      url: parts.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
    request.setValue("PlantDiseases-iOS", forHTTPHeaderField: "User-Agent")
    if let body {
      request.httpMethod = "POST"
      request.httpBody = body
      request.setValue(type, forHTTPHeaderField: "Content-Type")
      request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Idempotency-Key")
    }
    return request
  }

  static func photo(_ image: Data, locale: String, family: String = "gamma", identify: Bool = false)
    -> URLRequest
  {
    let boundary = UUID().uuidString
    var body = Data(
      "--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"leaf.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"
        .utf8)
    body.append(image)
    body.append(Data("\r\n--\(boundary)--\r\n".utf8))
    let query =
      identify
      ? ["locale": locale, "organ": "leaf"]
      : ["locale": locale, "family": family, "training_consent": "false"]
    return request(
      identify ? "identify" : "analyze", query: query, body: body,
      type: "multipart/form-data; boundary=\(boundary)")
  }

  static func json(_ path: String, _ body: [String: Any]) throws -> URLRequest {
    request(path, body: try JSONSerialization.data(withJSONObject: body))
  }

  static func fetch<T: Decodable>(_ request: URLRequest) async throws -> T {
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw APIError.invalid }
    if http.statusCode == 429 { throw APIError.quota }
    guard http.statusCode == 200 else { throw APIError.server(http.statusCode) }
    return try JSONDecoder().decode(T.self, from: data)
  }
}
