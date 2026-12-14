import Foundation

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
