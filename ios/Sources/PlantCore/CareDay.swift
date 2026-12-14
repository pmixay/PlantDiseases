import Foundation

struct CareDay {
  enum State { case empty, overdue, pending, done }
  let watering: [Plant]
  let checks: [(plant: Plant, step: Treatment.Step)]
  let state: State

  init(_ garden: Garden, date: Date, today: Date = Date(), calendar: Calendar = .current) {
    let day = calendar.startOfDay(for: date)
    let now = calendar.startOfDay(for: today)
    var water = [Plant]()
    var tasks = [(Plant, Treatment.Step)]()
    var overdue = false
    for plant in garden.plants {
      let first = calendar.startOfDay(for: plant.nextWatering(in: calendar))
      let days = calendar.dateComponents([.day], from: first, to: day).day ?? 0
      if days >= 0 && plant.interval > 0 && (day == now || days.isMultiple(of: plant.interval)) {
        water.append(plant)
        if first < now && day <= now { overdue = true }
      }
      for step in plant.treatment?.steps ?? [] {
        let due = calendar.startOfDay(for: step.date)
        if due == day || (day == now && due < now && !step.done) {
          tasks.append((plant, step))
          if !step.done && due < now { overdue = true }
        }
      }
    }
    watering = water
    checks = tasks
    if overdue {
      state = .overdue
    } else if !water.isEmpty || tasks.contains(where: { !$0.1.done }) {
      state = .pending
    } else {
      state = tasks.isEmpty ? .empty : .done
    }
  }
}
