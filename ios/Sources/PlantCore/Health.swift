import Foundation

// Mirror PlantHealth.kt, including rounded scores and the gentler timestamp tie-break.
struct Health {
  struct Reading {
    let date: Date
    let healthy: Bool
    let confidence: Float
    var score: Int {
      let value = confidence.isNaN ? 0 : min(1, max(0, confidence))
      return Int((50 + (healthy ? 50 : -50) * value).rounded())
    }
  }

  enum Status: String {
    case healthy, watch, poor, treatment, recovering, unknown
  }
  let status: Status
  let score: Int?
  let delta: Int?

  init(_ history: [Reading], now: Date = Date(), active: Bool = false, due: Int = 0, done: Int = 0)
  {
    let day: TimeInterval = 86400
    let rows = history.filter { now.timeIntervalSince($0.date) <= 60 * day }
      .sorted { ($0.date, $0.score) < ($1.date, $1.score) }
    guard rows.count >= 2, let last = rows.last else {
      status = active ? .treatment : .unknown
      score = nil
      delta = nil
      return
    }
    score = last.score
    let base = rows.last { last.date.timeIntervalSince($0.date) >= 7 * day }
    delta = base.map { last.score - $0.score }
    let poor = rows.reversed().prefix { $0.score < 25 }
    if active {
      let onTrack = due > 0 && Float(done) / Float(due) >= 0.7
      status = onTrack && (last.score >= 75 || (delta ?? 0) >= 10) ? .recovering : .treatment
    } else if poor.count >= 2, let first = poor.last, last.date.timeIntervalSince(first.date) >= day
    {
      status = .poor
    } else {
      status = last.score >= 75 && (delta ?? 0) > -10 ? .healthy : .watch
    }
  }
}
