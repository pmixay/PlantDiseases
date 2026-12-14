import Foundation

/// What one calendar day holds: the open care jobs (watering, feeding, the other reminders),
/// the treatment steps and what was finished that day. Built on `CareQueue`, so a plant's
/// recurring care follows Android's occurrence rules: the first occurrence lies one interval
/// after the last care, the next one interval later, and today also lists what was missed.
struct CareDay {
  enum State { case empty, overdue, pending, done }

  /// An open recurring job on this day.
  struct Job: Identifiable {
    let plant: Plant
    /// `CareQueue.Reminder.id`: "watering", "fertilize" or a reminder's UUID string.
    let item: String
    let type: String
    let title: String
    let due: Date
    let overdue: Bool
    var id: String { plant.id.uuidString + "/" + item + "/" + String(Int(due.timeIntervalSince1970)) }
  }

  /// A finished job of this day.
  struct Finished: Identifiable {
    let plant: Plant
    let item: String
    let type: String
    let title: String
    let at: Date
    var id: String { plant.id.uuidString + "/" + item + "/" + String(Int(at.timeIntervalSince1970)) }
  }

  let jobs: [Job]
  let finished: [Finished]
  let checks: [(plant: Plant, step: Treatment.Step)]
  let state: State

  /// The plants with open watering on this day.
  var watering: [Plant] { jobs.filter { $0.item == ReminderPresets.watering }.map(\.plant) }
  var feeding: [Plant] { jobs.filter { $0.item == ReminderPresets.fertilize }.map(\.plant) }
  /// Open work of any kind.
  var openCount: Int { jobs.count + checks.filter { !$0.step.done }.count }

  init(
    _ garden: Garden, date: Date, today: Date = Date(), calendar: Calendar = .current,
    russian: Bool = false
  ) {
    let day = calendar.startOfDay(for: date)
    let dayKey = CareQueue.epochDay(of: day, calendar: calendar)
    let todayKey = CareQueue.epochDay(of: today, calendar: calendar)
    let nextDay = CareQueue.dayStart(dayKey + 1, calendar: calendar)
    let now = calendar.startOfDay(for: today)
    var open = [Job]()
    var closed = [Finished]()
    var tasks = [(Plant, Treatment.Step)]()
    var overdue = false
    for plant in garden.plants {
      for job in plant.careJobs(russian: russian) where job.enabled {
        // Today also lists work that was missed on an earlier day, dated by when it first
        // fell due, so a plant that has waited a week reads as a week overdue.
        var hit = CareQueue.project([job], from: day, to: nextDay, calendar: calendar).first
        if dayKey == todayKey {
          let first = CareQueue.dueAt(job, occurrence: 0, calendar: calendar)
          if first < day {
            hit = CareQueue.Occurrence(
              reminderID: job.id, plantID: job.plantID, type: job.type, title: job.title,
              dueAt: first, status: .pending)
          }
        }
        guard let hit else { continue }
        let late = hit.dueAt <= today
        open.append(
          Job(
            plant: plant, item: job.id, type: job.type, title: job.title, due: hit.dueAt,
            overdue: late))
        if late { overdue = true }
      }
      let titles = Dictionary(
        plant.careJobs(russian: russian).map { ($0.id, ($0.type, $0.title)) },
        uniquingKeysWith: { first, _ in first })
      for event in plant.careLog
      where CareQueue.epochDay(of: event.at, calendar: calendar) == dayKey {
        let label = titles[event.item]
        closed.append(
          Finished(
            plant: plant, item: event.item, type: label?.0 ?? ReminderPresets.custom,
            title: label?.1 ?? "", at: event.at))
      }
      for step in plant.treatment?.steps ?? [] {
        let due = calendar.startOfDay(for: step.date)
        if due == day || (day == now && due < now && !step.done) {
          tasks.append((plant, step))
          if !step.done && due < now { overdue = true }
        }
      }
    }
    jobs = open.sorted { ($0.due, $0.plant.name) < ($1.due, $1.plant.name) }
    finished = closed.sorted { $0.at < $1.at }
    checks = tasks
    if overdue {
      state = .overdue
    } else if !open.isEmpty || tasks.contains(where: { !$0.1.done }) {
      state = .pending
    } else {
      state = tasks.isEmpty && closed.isEmpty ? .empty : .done
    }
  }
}
