import SwiftUI

/// The plant form, reached from "Add plant", from a scan's assignment and from the detail
/// screen. Saving with a `scanID` attaches that scan and moves to the Garden tab.
struct PlantEditor: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var plant: Plant
  var scanID: UUID? = nil
  var existing: Bool { s.garden.plants.contains { $0.id == plant.id } }
  var valid: Bool { !plant.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    Form {
      basics
      watering
      WateringEstimate(plant: $plant)
      feeding
      PlantRemindersSection(plant: $plant)
    }
    .navigationTitle(existing ? plant.name : s.t("Add plant", "Добавить растение"))
    .navigationBarTitleDisplayMode(.inline)
    // Save stays in the bar: the form is long, and a button at its end is out of reach
    // while the keyboard is up.
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button(s.t("Save", "Сохранить"), action: save)
          .accessibilityIdentifier("savePlant").disabled(!valid)
      }
    }
  }

  var basics: some View {
    Section {
      TextField(s.t("Name", "Название"), text: $plant.name).accessibilityIdentifier("plantName")
      TextField(s.t("Species", "Вид"), text: $plant.species)
      TextField(s.t("Room", "Комната"), text: $plant.room)
      RoomChoices(room: $plant.room)
      TextField(s.t("Notes", "Заметки"), text: $plant.notes, axis: .vertical)
    }
  }

  var watering: some View {
    Section(s.t("Watering", "Полив")) {
      Stepper(
        CareText.every(plant.interval, russian: s.russian), value: $plant.interval, in: 1...180)
      DatePicker(
        s.t("Last watered", "Последний полив"), selection: $plant.lastWatered, in: ...Date(),
        displayedComponents: .date)
      LabeledContent(s.t("Next watering", "Следующий полив")) {
        Text(plant.nextWatering(), style: .date).foregroundStyle(.primary)
      }
      Toggle(
        s.t("Remind me at 9 AM", "Напомнить в 9 утра"),
        isOn: Binding(get: { plant.wateringReminder == true }, set: { plant.wateringReminder = $0 })
      )
    }
  }

  var feeding: some View {
    Section(s.t("Feeding", "Подкормка")) {
      Toggle(
        s.t("Feed regularly", "Подкармливать регулярно"),
        isOn: Binding(
          get: { plant.feeds },
          set: { on in
            if on {
              plant.fertilizeInterval = plant.fertilizeInterval ?? FeedingGuide.forCategory(plant.category).intervalDays
              plant.lastFed = plant.lastFed ?? Date()
            } else {
              plant.fertilizeInterval = nil
              plant.feedingReminder = false
            }
          }))
      if plant.feeds {
        Stepper(
          CareText.every(plant.fertilizeInterval ?? 14, russian: s.russian),
          value: Binding(get: { plant.fertilizeInterval ?? 14 }, set: { plant.fertilizeInterval = $0 }),
          in: 1...90)
        DatePicker(
          s.t("Last fed", "Последняя подкормка"),
          selection: Binding(get: { plant.lastFed ?? Date() }, set: { plant.lastFed = $0 }),
          in: ...Date(), displayedComponents: .date)
        if let next = plant.nextFeeding() {
          LabeledContent(s.t("Next feeding", "Следующая подкормка")) {
            Text(next, style: .date).foregroundStyle(.primary)
          }
        }
        Toggle(
          s.t("Remind me at 9 AM", "Напомнить в 9 утра"),
          isOn: Binding(
            get: { plant.feedingReminder == true }, set: { plant.feedingReminder = $0 }))
      }
    }
  }

  func save() {
    plant.name = plant.name.trimmingCharacters(in: .whitespacesAndNewlines)
    plant.room = plant.room.trimmingCharacters(in: .whitespacesAndNewlines)
    guard valid else { return }
    let saved = plant
    if s.update({ garden in
      if let i = garden.plants.firstIndex(where: { $0.id == saved.id }) {
        var next = saved
        next.treatment = garden.plants[i].treatment
        next.log = garden.plants[i].log
        next.created = garden.plants[i].created
        garden.plants[i] = next
      } else {
        var next = saved
        next.created = Date()
        garden.plants.append(next)
      }
      if let scanID, let i = garden.scans.firstIndex(where: { $0.id == scanID }) {
        garden.scans[i].plantID = saved.id
      }
    }) {
      s.scheduleCare(saved.id)
      if scanID != nil {
        s.selected = nil
        s.tab = 3
      }
      dismiss()
    }
  }
}

/// One-tap room names: the rooms of the garden first, then the usual ones.
struct RoomChoices: View {
  @EnvironmentObject var s: Store
  @Binding var room: String
  var body: some View {
    let names = RoomPresets.choices(existing: s.garden.plants.map(\.room), russian: s.russian)
    ScrollView(.horizontal, showsIndicators: false) {
      HStack {
        ForEach(names, id: \.self) { name in
          Button {
            room = name
          } label: {
            Chip(text: name, tint: name.lowercased() == room.lowercased() ? leaf : .primary)
          }.buttonStyle(.plain)
        }
      }
    }
  }
}

/// The pot-size calculator of Android's water screen, offered as a way to pick the interval.
struct WateringEstimate: View {
  @EnvironmentObject var s: Store
  @Binding var plant: Plant
  @State private var type = WateringType.general
  @State private var light = WateringLight.medium
  @State private var pot = WateringAdvice.defaultPot
  @State private var typed = false

  var estimate: WateringAdvice.Estimate {
    let month = Calendar.current.component(.month, from: Date())
    let dormant = Hemisphere.defaultDormant(southern: Hemisphere.isSouthern(), month: month)
    return WateringAdvice.estimate(potDiameter: pot, type: type, light: light, dormant: dormant)
  }

  var body: some View {
    Section {
      DisclosureGroup(s.t("Suggest an interval", "Подобрать интервал")) {
        Picker(s.t("Plant type", "Тип растения"), selection: $type) {
          ForEach(WateringType.allCases, id: \.self) { Text($0.name(ru: s.russian)).tag($0) }
        }
        Picker(s.t("Light", "Освещение"), selection: $light) {
          ForEach(WateringLight.allCases, id: \.self) { Text($0.name(ru: s.russian)).tag($0) }
        }
        Stepper(
          s.t("Pot \(pot) cm", "Горшок \(pot) см"), value: $pot,
          in: WateringAdvice.minPot...WateringAdvice.maxPot)
        let result = estimate
        Text(
          s.t(
            "About \(result.milliliters) ml every \(CareText.days(result.days, russian: false))",
            "Около \(result.milliliters) мл каждые \(CareText.days(result.days, russian: true))"))
        Button(s.t("Use \(result.days) days", "Выбрать \(result.days) дн.")) {
          plant.interval = result.days
        }
      }
    }
    .onAppear {
      guard !typed else { return }
      typed = true
      if !plant.speciesQuery.isEmpty { type = WateringType.from(scientificName: plant.speciesQuery) }
    }
  }
}
