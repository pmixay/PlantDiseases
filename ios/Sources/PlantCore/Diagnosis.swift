import Foundation

struct Diagnosis: Codable {
  struct Candidate: Codable {
    let `class`: String
    let confidence: Float
  }
  struct Prediction: Codable { let classes: [String]? }
  static let labels = [
    "gray_mold_botrytis", "healthy", "leaf_scorch_underwatering", "leaf_spot",
    "not_a_plant", "nutrient_deficiency", "pests", "powdery_mildew", "viral_disease",
  ]
  var available: Bool?
  var class_name: String?
  var disease_name: String?
  var disease_name_ru: String?
  var confidence: Float?
  var description: String?
  var description_ru: String?
  var treatment: [String]?
  var treatment_ru: [String]?
  var prevention: [String]?
  var prevention_ru: [String]?
  var all_probs: [String: Float]?
  var top_k: [Candidate]?
  var prediction_set: Prediction?
  var warnings: [String]?
  var abstained: Bool?
  var abstention_reason: String?
  var verdict_status: String?
  var family: String?
  var is_healthy: Bool?

  var reason: String? {
    let flags = (warnings ?? []).map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
    if flags.contains("nap_ood_gated") { return "ood" }
    if flags.contains("blurry_image") { return "image_quality" }
    if let reason = abstention_reason?.trimmingCharacters(in: .whitespacesAndNewlines),
      !reason.isEmpty
    {
      return reason.lowercased()
    }
    if class_name == "not_a_plant" { return "not_a_plant" }
    return abstained == true || verdict_status?.lowercased() == "abstained" ? "unknown" : nil
  }
  var offline: Bool { warnings?.contains("offline_aqua") == true }
  var canAssign: Bool { reason == nil && !offline }
  var offersFrontier: Bool {
    let flags = warnings ?? []
    if offline || family == "frontier" || flags.contains("served_family:frontier") { return false }
    if let reason { return !["not_a_plant", "image_quality"].contains(reason) }
    return (confidence ?? 0) < 0.5 || (prediction_set?.classes?.count ?? 0) >= 2
      || flags.contains {
        ["low_confidence", "very_low_confidence", "uncertain_healthy"].contains($0)
          || $0.hasPrefix("disease_suspected:")
      }
  }

  func validated() throws -> Self {
    guard available != false else { throw APIError.unavailable }
    if reason == "image_quality" {
      guard ["", "unknown"].contains(class_name ?? ""), confidence ?? 0 == 0,
        all_probs?.isEmpty != false, top_k?.isEmpty != false
      else { throw APIError.invalid }
      return self
    }
    let tolerance: Float = 0.0011
    guard let key = class_name, let score = confidence, (0...1).contains(score),
      let name = disease_name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      let probs = all_probs, Set(probs.keys) == Set(Self.labels),
      probs.values.allSatisfy({ (0...1).contains($0) }),
      abs(probs.values.reduce(0, +) - 1) <= 0.005,
      let probability = probs[key], abs(probability - score) <= tolerance,
      let best = probs.values.max(), best - probability <= tolerance,
      let top = top_k, top.first?.class == key
    else { throw APIError.invalid }
    var seen = Set<String>()
    var previous: Float = 1
    for candidate in top {
      guard let value = probs[candidate.class], seen.insert(candidate.class).inserted,
        (0...1).contains(candidate.confidence), abs(value - candidate.confidence) <= tolerance,
        candidate.confidence <= previous + tolerance
      else { throw APIError.invalid }
      previous = candidate.confidence
    }
    return self
  }
}

enum APIError: Error {
  case unavailable, invalid, quota
  case server(Int)
}

struct Scan: Identifiable, Codable {
  var id = UUID()
  var date = Date()
  var plantID: UUID?
  let result: Diagnosis
  var filename: String { id.uuidString + ".jpg" }
}

struct Plant: Identifiable, Codable {
  var id = UUID()
  var name: String
  var species = ""
  var room = ""
  var interval = 7
  var lastWatered = Date()
  var notes = ""
  var treatment: Treatment?
  var wateringReminder: Bool?
  func reminderDate(now: Date = Date(), calendar: Calendar = .current) -> Date? {
    guard wateringReminder == true else { return nil }
    let due = nextWatering(in: calendar)
    guard let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: due) else {
      return nil
    }
    return max(morning, now.addingTimeInterval(60))
  }
  func nextWatering(in calendar: Calendar = .current) -> Date {
    calendar.date(byAdding: .day, value: interval, to: lastWatered) ?? lastWatered
  }
}

struct Garden: Codable {
  var plants = [Plant]()
  var scans = [Scan]()
  func health(_ id: UUID, now: Date = Date()) -> Health {
    let treatment = plants.first { $0.id == id }?.treatment
    let due = treatment?.steps.filter { $0.date <= now } ?? []
    return Health(
      scans.compactMap { scan in
        guard scan.plantID == id, scan.result.canAssign, let score = scan.result.confidence else {
          return nil
        }
        return Health.Reading(
          date: scan.date, healthy: scan.result.is_healthy ?? (scan.result.class_name == "healthy"),
          confidence: score)
      }, now: now, active: treatment?.active == true, due: due.count, done: due.filter(\.done).count
    )
  }
}
