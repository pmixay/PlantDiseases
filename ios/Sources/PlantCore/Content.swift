import Foundation

struct AndroidContent: Decodable {
  struct Question: Decodable, Identifiable {
    struct Option: Decodable, Identifiable {
      let id, label: String
    }
    let id, label: String
    let options: [Option]
  }
  struct Card: Decodable {
    let descriptionEn, descriptionRu: String
    let treatmentEn, treatmentRu, preventionEn, preventionRu: [String]
    let days, follow: Int
    let light, humidity, actionEn, actionRu: String
  }
  func label(_ key: String, ru: Bool) -> String {
    labels[ru ? 1 : 0]["symptom_" + key] ?? key
  }
  let questions: [Question]
  let labels: [[String: String]]
  let cards: [String: Card]
}

struct SymptomReply: Decodable {
  struct Match: Decodable, Identifiable {
    let rank: Int
    var id: Int { rank }
    let name_en, name_ru, description, description_ru: String
    let treatment, treatment_ru, prevention, prevention_ru: [String]
  }
  let results: [Match]
  let low_confidence: Bool
}
