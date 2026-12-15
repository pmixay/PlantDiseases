import SwiftUI

// The treatment step row (detail_treatment_step_row), shared with the care calendar, and the
// plant's schedule sheet opened from More, Reminders.

/// A step of a treatment course: the glyph (a green check when done, the disease mark in red
/// for the current or an overdue step, muted for later ones), the step and its date line.
/// A tap ticks it off or back on.
struct TreatmentRow: View {
  @EnvironmentObject var s: Store
  let plantID: UUID
  let step: Treatment.Step

  init(plantID: UUID, step: Treatment.Step) {
    self.plantID = plantID
    self.step = step
  }

  var body: some View {
    let course = s.garden.plant(plantID)?.treatment
    let state = course?.state(of: step) ?? .due
    let current = course.flatMap { c in c.currentIndex.map { c.steps[$0].id } } == step.id
    Button {
      s.update { $0.toggle(step, for: plantID) }
      s.scheduleCare(plantID)
    } label: {
      HStack(alignment: .top, spacing: Space.md) {
        Icon(step.done ? "ic_check" : "ic_disease", size: 22)
          .foregroundStyle(glyphTone(state, current: current))
        VStack(alignment: .leading, spacing: Space.xxs) {
          Text(step.text).appFont(.body).foregroundStyle(ink).multilineTextAlignment(.leading)
          Text(line(state)).appFont(.caption)
            .foregroundStyle(state == .overdue ? tone("disease_red") : ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(Text(line(state)))
  }

  private func glyphTone(_ state: Treatment.StepState, current: Bool) -> Color {
    switch state {
    case .done: return tone("healthy_green")
    case .overdue: return tone("disease_red")
    case .due: return current ? tone("disease_red") : mutedInk
    }
  }

  private func line(_ state: Treatment.StepState) -> String {
    switch state {
    case .done: return s.r("treatment_step_done", s.relativeDay(step.doneAt ?? step.date))
    case .overdue: return s.r("treatment_step_overdue", s.relativeDay(step.date))
    case .due: return s.r("treatment_step_due", s.relativeDay(step.date))
    }
  }
}

/// The plant's schedule (Android's ReminderScheduleSheet, opened from More, Reminders):
/// watering and feeding intervals and their 9 AM reminders, then the plant's own reminders.
struct PlantCareSchedule: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let plantID: UUID
  @State private var plant: Plant?

  var body: some View {
    NavigationStack {
      Group {
        if let binding = Binding($plant) {
          form(binding)
        } else {
          Color.clear
        }
      }
      .pageTitle(s.r("reminders"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(s.r("cancel")) { dismiss() }.accessibilityIdentifier("formCancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(s.r("reminder_save"), action: save).accessibilityIdentifier("formConfirm")
        }
      }
    }
    .onAppear { if plant == nil { plant = s.garden.plant(plantID) } }
  }

  private func form(_ plant: Binding<Plant>) -> some View {
    Form {
      Section {
        Text(s.r("reminder_subtitle")).appFont(.body).foregroundStyle(ink)
      }
      Section(s.r("reminder_watering")) {
        Stepper(
          s.r("reminder_every_days", plant.wrappedValue.interval),
          value: plant.interval, in: 1...180)
        DatePicker(
          s.t("Last watered", "Последний полив"), selection: plant.lastWatered, in: ...Date(),
          displayedComponents: .date)
        Toggle(
          s.r("reminder_at_time", 9, 0),
          isOn: Binding(
            get: { plant.wrappedValue.wateringReminder == true },
            set: { plant.wrappedValue.wateringReminder = $0 }))
      }
      Section(s.r("reminder_fertilize")) {
        Toggle(
          s.t("Feed regularly", "Подкармливать регулярно"),
          isOn: Binding(
            get: { plant.wrappedValue.feeds },
            set: { on in
              if on {
                plant.wrappedValue.fertilizeInterval =
                  plant.wrappedValue.fertilizeInterval
                  ?? FeedingGuide.forCategory(plant.wrappedValue.category).intervalDays
                plant.wrappedValue.lastFed = plant.wrappedValue.lastFed ?? Date()
              } else {
                plant.wrappedValue.fertilizeInterval = nil
                plant.wrappedValue.feedingReminder = false
              }
            }))
        if plant.wrappedValue.feeds {
          Stepper(
            s.r("reminder_every_days", plant.wrappedValue.fertilizeInterval ?? 14),
            value: Binding(
              get: { plant.wrappedValue.fertilizeInterval ?? 14 },
              set: { plant.wrappedValue.fertilizeInterval = $0 }),
            in: 1...90)
          Toggle(
            s.r("reminder_at_time", 9, 0),
            isOn: Binding(
              get: { plant.wrappedValue.feedingReminder == true },
              set: { plant.wrappedValue.feedingReminder = $0 }))
        }
      }
      PlantRemindersSection(plant: plant)
    }
    .scrollContentBackground(.hidden)
    .pageBackground()
  }

  /// Only the schedule fields are written back, so a journal entry or treatment step saved
  /// while the sheet was open is kept.
  private func save() {
    guard let edited = plant else { return }
    if s.update({ garden in
      guard let i = garden.plants.firstIndex(where: { $0.id == plantID }) else { return }
      garden.plants[i].interval = edited.interval
      garden.plants[i].lastWatered = edited.lastWatered
      garden.plants[i].wateringReminder = edited.wateringReminder
      garden.plants[i].fertilizeInterval = edited.fertilizeInterval
      garden.plants[i].lastFed = edited.lastFed
      garden.plants[i].feedingReminder = edited.feedingReminder
      garden.plants[i].reminders = edited.reminders
    }) {
      s.scheduleCare(plantID)
      dismiss()
    }
  }
}
