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

  /// What a post's title is made of; a shared scan may have none (Android
  /// `ForumUi.postTitle`). The screen words the fallbacks from Android's strings.
  enum TitleSource: Equatable {
    case text(String)
    /// "Is the AI right? It says ..." with this condition key.
    case scanFallback(String)
    /// The kind's own name ("Question", "Tip"...), by its kind key.
    case kind(String)
  }

  static func titleSource(_ post: ForumPost) -> TitleSource {
    let title = (post.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty { return .text(title) }
    if post.postKind == "scan", let disease = post.ai?.disease, !disease.isEmpty {
      return .scanFallback(disease)
    }
    return .kind(post.postKind)
  }

  /// PlantVision's verdict on a post: the condition key and the whole percent.
  static func verdict(_ ai: ForumAIVerdict?) -> (disease: String, percent: Int)? {
    guard let ai, !ai.disease.isEmpty else { return nil }
    return (ai.disease, percent(ai.confidence))
  }

  /// A confidence as a whole percent, rounded down as Android's `toInt()` does.
  static func percent(_ confidence: Double?) -> Int {
    Int(((confidence ?? 0) * 100).rounded(.down))
  }

  /// A post's state pill. The screen takes its text, icon and colours from Android.
  enum Status: String {
    case solved, urgent, unanswered, pinned, locked, hidden
  }

  /// Feed order of importance (Android `ForumViews.feedStatus`): solved, urgent, waiting
  /// for a first answer, pinned.
  static func feedStatus(_ post: ForumPost) -> Status? {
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

  // MARK: levels and achievements

  static func level(_ level: Int?) -> Phrase {
    switch level {
    case 2: return Phrase("Sprout", "Росток")
    case 3: return Phrase("Gardener", "Садовод")
    case 4: return Phrase("Botanist", "Ботаник")
    case 5: return Phrase("Plant Doctor", "Доктор растений")
    default: return Phrase("Seedling", "Семечко")
    }
  }

  static func achievement(_ key: String) -> (title: Phrase, detail: Phrase, symbol: String) {
    switch key {
    case "first_aid":
      return (
        Phrase("First Aid", "Первая помощь"),
        Phrase(
          "Your first answer that the asker accepted.",
          "Ваш первый ответ, который принял автор вопроса."), "cross.case"
      )
    case "lifeline":
      return (
        Phrase("Lifeline", "Спасательный круг"),
        Phrase(
          "You answered a question that had waited more than a day with no reply, and the asker liked or accepted it.",
          "Вы ответили на вопрос, который больше суток ждал ответа, и автору ответ понравился или он его принял."
        ), "clock"
      )
    case "rescue_ranger":
      return (
        Phrase("Rescue Ranger", "Спасатель"),
        Phrase(
          "The asker posted a recovery update on a plant you diagnosed.",
          "Автор вопроса рассказал о выздоровлении растения, которому вы поставили диагноз."),
        "heart"
      )
    case "pest_control":
      return (
        Phrase("Pest Control", "Гроза вредителей"),
        Phrase(
          "Accepted answers on pest questions.", "Принятые ответы на вопросы о вредителях."), "ant"
      )
    case "fungus_detective":
      return (
        Phrase("Fungus Detective", "Грибной детектив"),
        Phrase(
          "Accepted answers on mildew, mold and leaf spot.",
          "Принятые ответы о мучнистой росе, плесени и пятнистости."), "magnifyingglass"
      )
    case "water_whisperer":
      return (
        Phrase("Water Whisperer", "Знаток полива"),
        Phrase(
          "Accepted answers on watering, scorch and edema.",
          "Принятые ответы о поливе, ожогах и отёке."), "drop"
      )
    case "nutrient_nerd":
      return (
        Phrase("Nutrient Nerd", "Знаток питания"),
        Phrase(
          "Accepted answers on nutrient deficiency.",
          "Принятые ответы о нехватке питательных веществ."), "flask"
      )
    case "virus_hunter":
      return (
        Phrase("Virus Hunter", "Охотник за вирусами"),
        Phrase("Accepted answers on viral disease.", "Принятые ответы о вирусных болезнях."),
        "allergens"
      )
    case "model_teacher":
      return (
        Phrase("Model Teacher", "Учитель модели"),
        Phrase(
          "Your diagnosis tags matched what the community agreed on, on posts shared for training. They help train PlantVision.",
          "Ваши диагнозы совпали с мнением сообщества в публикациях, которыми поделились для обучения. Они помогают обучать PlantVision."
        ), "sparkles"
      )
    case "bilingual":
      return (
        Phrase("Bilingual", "Два языка"),
        Phrase(
          "Accepted answers in both Russian and English.",
          "Принятые ответы и на русском, и на английском."), "character.bubble"
      )
    case "welcome_wagon":
      return (
        Phrase("Welcome Wagon", "Добро пожаловать"),
        Phrase(
          "You were the first to answer 10 people's very first questions.",
          "Вы первым ответили на самые первые вопросы 10 человек."), "person.2"
      )
    case "good_question":
      return (
        Phrase("Good Question", "Хороший вопрос"),
        Phrase(
          "A question with 2 or more photos, the plant and what changed, liked by 5 or more people.",
          "Вопрос с 2 и более фото, названием растения и описанием изменений, который понравился 5 и более людям."
        ), "questionmark.circle"
      )
    case "closing_the_loop":
      return (
        Phrase("Closing the Loop", "До конца"),
        Phrase(
          "You accepted an answer and later posted a recovery update on that plant.",
          "Вы приняли ответ, а потом рассказали, как дела у этого растения."), "checkmark.circle"
      )
    case "photo_journal":
      return (
        Phrase("Photo Journal", "Фотодневник"),
        Phrase(
          "Three recovery updates on the same plant, at least a week apart.",
          "Три обновления об одном растении с интервалом не меньше недели."), "photo.on.rectangle"
      )
    default:
      return (Phrase("Achievement", "Достижение"), Phrase("", ""), "trophy")
    }
  }

  // MARK: moderation notices

  static func modReason(_ code: String?) -> Phrase {
    switch code {
    case "spam": return Phrase("Spam", "Спам")
    case "harassment": return Phrase("Harassment", "Травля")
    case "dangerous_advice": return Phrase("Dangerous advice", "Опасный совет")
    case "off_topic": return Phrase("Off topic", "Не по теме")
    case "inappropriate_image": return Phrase("Inappropriate photo", "Неподходящее фото")
    case "privacy": return Phrase("Privacy", "Личные данные")
    case "duplicate": return Phrase("Duplicate", "Повтор")
    case "other_rules": return Phrase("Breaks the rules", "Нарушение правил")
    default: return Phrase("Reported by several members", "Жалобы нескольких участников")
    }
  }

  static func modAction(_ notice: ModNotice) -> Phrase {
    switch notice.action {
    case "remove":
      return notice.target_type == "answer"
        ? Phrase("Your answer was removed", "Ваш ответ удалён")
        : Phrase("Your post was removed", "Ваша публикация удалена")
    case "hide_auto": return Phrase("Hidden after several reports", "Скрыто после нескольких жалоб")
    case "warn": return Phrase("You received a warning", "Вы получили предупреждение")
    case "mute": return Phrase("You were muted", "Вас ограничили")
    case "ban": return Phrase("You were banned from the community", "Вас заблокировали в сообществе")
    case "lock":
      return Phrase("Answers on your post were closed", "Ответы на вашу публикацию закрыты")
    case "move": return Phrase("Your post was moved", "Вашу публикацию перенесли")
    default: return Phrase("decision", "решение")
    }
  }

  /// "Your post was removed: Spam".
  static func modHeading(_ notice: ModNotice) -> Phrase {
    let action = modAction(notice)
    let reason = modReason(notice.reason_code)
    return Phrase("\(action.en): \(reason.en)", "\(action.ru): \(reason.ru)")
  }

  static func appealState(_ state: String?) -> Phrase? {
    switch state {
    case nil: return nil
    case "overturned": return Phrase("appeal accepted", "апелляция принята")
    case "upheld": return Phrase("appeal declined", "апелляция отклонена")
    default: return Phrase("appeal pending", "апелляция на рассмотрении")
    }
  }

  /// The active sanction, with the end formatted by the caller.
  static func sanction(_ sanction: ActiveSanction, until: String?) -> Phrase {
    if sanction.kind == "ban" {
      guard let until else {
        return Phrase(
          "You can't take part in the community. Reading and scanning still work.",
          "Вы не можете участвовать в сообществе. Читать и сканировать можно.")
      }
      return Phrase(
        "You can't take part in the community until \(until). Reading and scanning still work.",
        "Вы не можете участвовать в сообществе до \(until). Читать и сканировать можно.")
    }
    return Phrase(
      "You can't post or answer until \(until ?? "later"). You can still like and report.",
      "Вы не можете публиковать и отвечать до \(until ?? "снятия ограничения"). Ставить отметки и жаловаться можно."
    )
  }

  // MARK: activity

  static func activity(_ item: ForumActivityItem) -> Phrase {
    let title = item.post_title?.isEmpty == false ? item.post_title! : "..."
    let who = item.nickname?.isEmpty == false ? item.nickname! : "Plant grower"
    let whoRu = item.nickname?.isEmpty == false ? item.nickname! : "Цветовод"
    switch item.type {
    case "answer_accepted":
      return Phrase(
        "Your answer was accepted on “\(title)”", "Ваш ответ приняли в «\(title)»")
    case "reply_to_answer":
      return Phrase(
        "\(who) replied to you on “\(title)”", "\(whoRu) ответил(а) вам в «\(title)»")
    default:
      return Phrase("\(who) answered “\(title)”", "\(whoRu) ответил(а) на «\(title)»")
    }
  }

  // MARK: shared scans

  static func place(_ item: CommunityScanItem, ru: Bool) -> String {
    let city = (item.city?.isEmpty == false ? item.city : item.region) ?? ""
    let country = (ru ? item.country_name_ru : item.country_name_en) ?? item.country ?? ""
    return [city, country].filter { !$0.isEmpty }.joined(separator: ", ")
  }
}
