import Foundation

// The local notifications of a plant besides the watering one (which keeps its own single
// request in `Plant.reminderDate`): feeding and the custom reminders. The phone has no
// background repeat like Android's WorkManager, so the next few occurrences are scheduled in
// advance; marking a job done schedules them again from the new anchor.

struct CareNotice: Equatable {
  /// The notification request identifier, `Plant.noticePrefix` plus the job.
  var id: String
  var title: String
  var body: String
  var date: Date
  /// The job's preset type, the reminder's own non-blank name and its description: what
  /// the app words the notification from, as Android's PlantReminderWorker does.
  var type: String = ""
  var label: String? = nil
  var note: String? = nil
}

struct RoomPreset: Equatable {
  let key: String
  let en: String
  let ru: String
  func label(ru russian: Bool) -> String { russian ? ru : en }
}

/// Suggested room names (Android RoomPresets); a room is any text, a preset only seeds it.
enum RoomPresets {
  static let all = [
    RoomPreset(key: "living", en: "Living room", ru: "Гостиная"),
    RoomPreset(key: "bedroom", en: "Bedroom", ru: "Спальня"),
    RoomPreset(key: "kitchen", en: "Kitchen", ru: "Кухня"),
    RoomPreset(key: "office", en: "Office", ru: "Кабинет"),
    RoomPreset(key: "balcony", en: "Balcony", ru: "Балкон"),
    RoomPreset(key: "bathroom", en: "Bathroom", ru: "Ванная"),
    RoomPreset(key: "other", en: "Other", ru: "Другое"),
  ]

  /// The rooms to offer: those already in the garden first, then the presets not yet used
  /// (compared without case).
  static func choices(existing: [String], russian: Bool) -> [String] {
    var seen = Set<String>()
    var result = [String]()
    let named = existing.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    for name in named + all.map({ $0.label(ru: russian) }) {
      if seen.insert(name.lowercased()).inserted { result.append(name) }
    }
    return result
  }
}

extension Plant {
  static func noticePrefix(_ id: UUID) -> String { "care." + id.uuidString + "." }

  /// The notifications that should be pending for this plant's feeding and custom reminders:
  /// the next `count` occurrences of each, none in the past.
  func careNotices(
    now: Date = Date(), calendar: Calendar = .current, russian: Bool = false, count: Int = 3
  ) -> [CareNotice] {
    var notices = [CareNotice]()
    let custom = Dictionary(uniqueKeysWithValues: (reminders ?? []).map { ($0.id.uuidString, $0) })
    for job in careJobs(russian: russian) where job.enabled && job.id != ReminderPresets.watering {
      let body: String
      var label: String? = nil
      var description: String? = nil
      if job.id == ReminderPresets.fertilize {
        guard feedingReminder == true else { continue }
        body = russian ? "Пора удобрить растение." : "Time to fertilize."
      } else if let item = custom[job.id], item.notify {
        let note = item.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        body = note.isEmpty ? job.title : job.title + ", " + note
        let name = item.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        label = name.isEmpty ? nil : name
        description = note.isEmpty ? nil : note
      } else {
        continue
      }
      for k in 0..<count {
        let due = CareQueue.dueAt(job, occurrence: k, calendar: calendar)
        let date = k == 0 ? CareSchedule.fireDate(due: due, now: now) : due
        if date > now {
          notices.append(
            CareNotice(
              id: Plant.noticePrefix(id) + job.id + "." + String(k), title: name, body: body,
              date: date, type: job.type, label: label, note: description))
        }
      }
    }
    return notices
  }
}
