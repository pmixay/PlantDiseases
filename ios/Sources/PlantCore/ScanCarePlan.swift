import Foundation

/// The answer of POST /api/care-plan, read tolerantly: every field is optional and an
/// unreadable one is dropped, so a server that adds or reshapes a key cannot break the card.
struct ScanCarePlan: Decodable, Equatable {
  struct Checkpoint: Decodable, Equatable {
    var day: Int?
    var check: String?
  }
  var available: Bool?
  var species: String?
  var key_action: String?
  var summary_md: String?
  /// Days between waterings, or nil when the plan says "as needed".
  var wateringDays: Int?
  var asNeeded = false
  var fertilise_weeks: Int?
  var humidity_target: String?
  var light_tier: String?
  var temperature_c: String?
  var follow_up_days: Int?
  var treatment: [String]?
  var sanitation: [String]?
  var red_flags: [String]?
  var isolation: Bool?
  var checkpoints: [Checkpoint]?
  var season_note: String?

  private enum Keys: String, CodingKey {
    case available, species, key_action, summary_md, watering_days, fertilise_weeks
    case humidity_target, light_tier, temperature_c, follow_up_days, treatment, sanitation
    case red_flags, isolation, checkpoints, season_note
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Keys.self)
    available = try? c.decode(Bool.self, forKey: .available)
    species = try? c.decode(String.self, forKey: .species)
    key_action = try? c.decode(String.self, forKey: .key_action)
    summary_md = try? c.decode(String.self, forKey: .summary_md)
    if let days = try? c.decode(Int.self, forKey: .watering_days), days > 0 {
      wateringDays = days
    } else if let text = try? c.decode(String.self, forKey: .watering_days) {
      asNeeded = text == "as_needed"
      wateringDays = Int(text)
    }
    fertilise_weeks = try? c.decode(Int.self, forKey: .fertilise_weeks)
    humidity_target = try? c.decode(String.self, forKey: .humidity_target)
    light_tier = try? c.decode(String.self, forKey: .light_tier)
    temperature_c = try? c.decode(String.self, forKey: .temperature_c)
    follow_up_days = try? c.decode(Int.self, forKey: .follow_up_days)
    treatment = try? c.decode([String].self, forKey: .treatment)
    sanitation = try? c.decode([String].self, forKey: .sanitation)
    red_flags = try? c.decode([String].self, forKey: .red_flags)
    isolation = try? c.decode(Bool.self, forKey: .isolation)
    checkpoints = try? c.decode([Checkpoint].self, forKey: .checkpoints)
    season_note = try? c.decode(String.self, forKey: .season_note)
  }

  /// The pills of the card, as (icon, text) pairs in the language asked for.
  func facts(_ russian: Bool) -> [(icon: String, text: String)] {
    var rows = [(icon: String, text: String)]()
    if let days = wateringDays {
      rows.append(("drop", russian ? "Полив: раз в \(days) дн." : "Water every \(days) days"))
    } else if asNeeded {
      rows.append(("drop", russian ? "Полив по необходимости" : "Water as needed"))
    }
    if let humidity = humidity_target, !humidity.isEmpty {
      rows.append(("humidity", (russian ? "Влажность: " : "Humidity: ") + humidity))
    }
    if let light = light_tier {
      rows.append(("sun.max", ScanCarePlan.lightText(light, russian)))
    }
    if let weeks = fertilise_weeks, weeks > 0 {
      rows.append(
        ("sparkles", russian ? "Подкормка: раз в \(weeks) нед." : "Feed every \(weeks) weeks"))
    }
    if let days = follow_up_days, days > 0 {
      rows.append(
        ("calendar", russian ? "Повторный осмотр через \(days) дн." : "Check again in \(days) days"))
    }
    return rows
  }

  static func lightText(_ tier: String, _ russian: Bool) -> String {
    switch tier {
    case "bright_indirect": return russian ? "Свет: яркий рассеянный" : "Light: bright, indirect"
    case "direct": return russian ? "Свет: прямой" : "Light: direct"
    case "low": return russian ? "Свет: слабый" : "Light: low"
    default: return (russian ? "Свет: " : "Light: ") + tier.replacingOccurrences(of: "_", with: " ")
    }
  }

  /// The summary without Markdown marks, for a Text view.
  var summary: String? {
    guard let raw = summary_md else { return nil }
    let text = MarkupText.plain(raw).trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : text
  }
}
