import Foundation

/// Labels of the community screens, worded as the Android strings
/// (`strings_forum.xml`, `util/DiseaseLabels.kt`, `ForumUi.kt`).
enum ForumLabels {
  /// Diagnosis tags offered on posts and answers, in Android's order. All are labels the
  /// server accepts (`FEEDBACK_ALLOWED_CORRECTIONS`).
  static let diagnosisKeys = [
    "pests", "powdery_mildew", "gray_mold_botrytis", "leaf_spot", "leaf_scorch_underwatering",
    "nutrient_deficiency", "viral_disease", "edema", "sunburn_or_scorch", "healthy",
    "not_a_plant", "other",
  ]

  static func condition(_ key: String?) -> Phrase {
    guard let key, !key.isEmpty else { return Phrase("Not sure", "Не знаю") }
    switch key {
    case "healthy": return Phrase("Healthy Plant", "Здоровое растение")
    case "powdery_mildew": return Phrase("Powdery Mildew", "Мучнистая роса")
    case "gray_mold_botrytis": return Phrase("Gray Mold (Botrytis)", "Серая гниль (ботритис)")
    case "leaf_spot": return Phrase("Leaf Spot", "Пятнистость листьев")
    case "pests": return Phrase("Sap-sucking Pests", "Сосущие вредители")
    case "mealybug", "mealybugs": return Phrase("Mealybugs", "Мучнистые червецы")
    case "scale", "scale_insects": return Phrase("Scale Insects", "Щитовки")
    case "viral_disease": return Phrase("Viral Disease", "Вирусное заболевание")
    case "edema": return Phrase("Edema (Oedema)", "Эдема (отёчность)")
    case "sunburn_or_scorch": return Phrase("Sunburn / Light Scorch", "Солнечный ожог")
    case "leaf_scorch_underwatering":
      return Phrase("Leaf Scorch (Under-watering)", "Краевой ожог (недолив)")
    case "nutrient_deficiency": return Phrase("Nutrient Deficiency", "Дефицит питания")
    case "not_a_plant": return Phrase("Not a Plant", "Не растение")
    case "other": return Phrase("Something else", "Что-то другое")
    case "is_a_plant": return Phrase("It is a plant", "Это растение")
    default:
      let words = key.replacingOccurrences(of: "_", with: " ")
      return Phrase(words.prefix(1).uppercased() + words.dropFirst(), words)
    }
  }

  static func space(_ slug: String?, in spaces: [ForumSpace]) -> Phrase {
    let slug = slug ?? "general"
    if let space = spaces.first(where: { $0.slug == slug }) {
      let en = space.name_en ?? slug
      let ru = (space.name_ru?.isEmpty == false ? space.name_ru : nil) ?? en
      return Phrase(en, ru)
    }
    let words = slug.replacingOccurrences(of: "_", with: " ")
    let name = words.prefix(1).uppercased() + words.dropFirst()
    return Phrase(name, name)
  }

  /// SF Symbol for a space's `icon` (Android's `ForumUi.spaceIcon`).
  static func spaceSymbol(_ icon: String?) -> String {
    switch icon {
    case "bug": return "ant"
    case "spores": return "aqi.medium"
    case "flower": return "camera.macro"
    case "sprout", "succulent", "fern", "palm": return "leaf.circle"
    default: return "leaf"
    }
  }

  static func kind(_ kind: String?) -> Phrase {
    switch kind {
    case "scan": return Phrase("Scan", "Скан")
    case "recovery": return Phrase("Recovery update", "Как дела у растения")
    case "tip": return Phrase("Tip", "Совет")
    default: return Phrase("Question", "Вопрос")
    }
  }

  /// A post's title; a shared scan may have none.
  static func title(_ post: ForumPost) -> Phrase {
    let title = (post.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty { return Phrase(title, title) }
    if post.postKind == "scan", let disease = post.ai?.disease, !disease.isEmpty {
      let label = condition(disease)
      return Phrase(
        "Is the AI right? It says \(label.en)", "Прав ли ИИ? Он говорит: \(label.ru)")
    }
    return kind(post.kind)
  }

  /// "PlantVision: Leaf Spot, 82%".
  static func verdict(_ ai: ForumAIVerdict?) -> Phrase? {
    guard let ai, !ai.disease.isEmpty else { return nil }
    let label = condition(ai.disease)
    let percent = Int(((ai.confidence ?? 0) * 100).rounded(.down))
    return Phrase("PlantVision: \(label.en), \(percent)%", "PlantVision: \(label.ru), \(percent)%")
  }

  enum Status: String {
    case solved, urgent, unanswered, pinned, locked, hidden
    var label: Phrase {
      switch self {
      case .solved: return Phrase("Solved", "Решено")
      case .urgent: return Phrase("Urgent", "Срочно")
      case .unanswered: return Phrase("No answers yet", "Пока без ответов")
      case .pinned: return Phrase("Pinned", "Закреплено")
      case .locked: return Phrase("Locked", "Ответы закрыты")
      case .hidden: return Phrase("Hidden while reviewed", "Скрыто на проверку")
      }
    }
    var symbol: String {
      switch self {
      case .solved: return "checkmark"
      case .urgent: return "clock"
      case .unanswered: return "questionmark.bubble"
      case .pinned: return "pin"
      case .locked: return "lock"
      case .hidden: return "eye.slash"
      }
    }
  }

  /// Feed order of importance (Android `ForumViews.feedStatus`).
  static func feedStatus(_ post: ForumPost) -> Status? {
    if post.state == "hidden" { return .hidden }
    if post.solved == true { return .solved }
    if post.urgent == true { return .urgent }
    if (post.answer_count ?? 0) == 0 && ["question", "scan"].contains(post.postKind) {
      return .unanswered
    }
    if post.pinned == true { return .pinned }
    return nil
  }

  /// Thread header: moderation states first (Android `ForumViews.threadStatus`).
  static func threadStatus(_ post: ForumPost) -> Status? {
    if post.solved == true { return .solved }
    if post.locked == true { return .locked }
    if post.state == "hidden" { return .hidden }
    if post.urgent == true { return .urgent }
    return nil
  }

  /// Whether the card invites an answer (Android's Help button).
  static func needsHelp(_ post: ForumPost) -> Bool {
    ["question", "scan"].contains(post.postKind) && post.solved != true && post.locked != true
      && (post.answer_count ?? 0) == 0 && !post.mine
  }

  static func answers(_ count: Int) -> Phrase {
    let mod10 = count % 10
    let mod100 = count % 100
    let ru: String
    if mod10 == 1 && mod100 != 11 {
      ru = "\(count) ответ"
    } else if (2...4).contains(mod10) && !(12...14).contains(mod100) {
      ru = "\(count) ответа"
    } else {
      ru = "\(count) ответов"
    }
    return Phrase(count == 1 ? "1 answer" : "\(count) answers", ru)
  }

  // MARK: shared scans

  static func place(_ item: CommunityScanItem, ru: Bool) -> String {
    let city = (item.city?.isEmpty == false ? item.city : item.region) ?? ""
    let country = (ru ? item.country_name_ru : item.country_name_en) ?? item.country ?? ""
    return [city, country].filter { !$0.isEmpty }.joined(separator: ", ")
  }
}
