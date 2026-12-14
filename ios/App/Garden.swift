import SwiftUI

struct Home: View {
  @EnvironmentObject var s: Store
  var body: some View {
    List {
      Section {
        Button {
          s.tab = 2
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 8) {
              Text(s.t("Check a leaf", "Проверить лист")).font(.title2.bold())
              Text(s.t("Camera or photo library", "Камера или галерея")).font(.subheadline)
            }
            Spacer()
            Image(systemName: "viewfinder").font(.largeTitle)
          }.padding(.vertical, 16)
        }.listRowBackground(soft)
        if let content = AndroidContent.bundled {
          NavigationLink {
            Symptoms(content: content)
          } label: {
            Label(content.label("checker_entry_title", ru: s.russian), systemImage: "checklist")
          }.accessibilityIdentifier("symptoms")
        }
        CalendarLink()
        NavigationLink {
          Guide()
        } label: {
          Label(s.t("Disease guide", "Справочник болезней"), systemImage: "book")
        }
      }
      Section(s.t("Scan history", "История анализов")) {
        if s.garden.scans.isEmpty {
          Text(s.t("Your first result will appear here.", "Здесь появится первый результат."))
            .foregroundStyle(.secondary)
        }
        ForEach(s.garden.scans) { scan in ScanRow(scan: scan) }
          .onDelete { indices in
            let files = indices.map { s.photo(s.garden.scans[$0]) }
            if s.update({ $0.scans.remove(atOffsets: indices) }) {
              files.forEach { try? FileManager.default.removeItem(at: $0) }
            }
          }
      }
    }.navigationTitle("PlantDiseases")
  }
}

struct ScanRow: View {
  @EnvironmentObject var s: Store
  let scan: Scan
  var body: some View {
    Button {
      s.selected = scan
    } label: {
      HStack(spacing: 14) {
        if let image = s.image(scan) {
          Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(
            RoundedRectangle(cornerRadius: 12))
        }
        VStack(alignment: .leading) {
          Text(scan.result.title(s.russian)).bold()
          Text(scan.date, style: .date).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.caption)
      }
    }.buttonStyle(.plain)
  }
}

struct CalendarLink: View {
  @EnvironmentObject var s: Store
  var body: some View {
    NavigationLink {
      CalendarView()
    } label: {
      Label(s.t("Care calendar", "Календарь ухода"), systemImage: "calendar")
    }.accessibilityIdentifier("calendar")
  }
}

struct GardenView: View {
  @EnvironmentObject var s: Store
  var rooms: [String] { Set(s.garden.plants.map(\.room)).sorted() }
  var body: some View {
    List {
      CalendarLink()
      ForEach(rooms, id: \.self) { room in
        Section(room.isEmpty ? s.t("Unassigned", "Без комнаты") : room) {
          ForEach(s.garden.plants.filter { $0.room == room }) { plant in
            NavigationLink {
              PlantEditor(plant: plant)
            } label: {
              HStack {
                Image(systemName: "leaf.fill").foregroundStyle(leaf).padding(10).background(
                  soft, in: Circle())
                VStack(alignment: .leading) {
                  Text(plant.name).bold()
                  Text(plant.species).font(.caption)
                }
                Spacer()
                if let score = s.garden.health(plant.id).score { Text("\(score)%") }
              }
            }.accessibilityIdentifier("plant." + plant.name)
          }
        }
      }
      NavigationLink {
        PlantEditor(plant: Plant(name: ""))
      } label: {
        Label(s.t("Add plant", "Добавить растение"), systemImage: "plus")
      }.accessibilityIdentifier("addPlant")
    }.navigationTitle(s.t("My Garden", "Мой сад"))
  }
}

struct PlantEditor: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var plant: Plant
  var scanID: UUID? = nil
  @State private var confirm = false
  var existing: Bool { s.garden.plants.contains { $0.id == plant.id } }

  var body: some View {
    Form {
      Section {
        TextField(s.t("Name", "Название"), text: $plant.name).accessibilityIdentifier("plantName")
        TextField(s.t("Species", "Вид"), text: $plant.species)
        TextField(s.t("Room", "Комната"), text: $plant.room)
        TextField(s.t("Notes", "Заметки"), text: $plant.notes, axis: .vertical)
      }
      Section(s.t("Watering", "Полив")) {
        Stepper(
          s.t("Every \(plant.interval) days", "Каждые \(plant.interval) дн."),
          value: $plant.interval, in: 1...180)
        DatePicker(
          s.t("Last watered", "Последний полив"), selection: $plant.lastWatered, in: ...Date(),
          displayedComponents: .date)
        LabeledContent(s.t("Next watering", "Следующий полив")) {
          Text(plant.nextWatering(), style: .date)
        }
        Toggle(
          s.t("Remind me at 9 AM", "Напомнить в 9 утра"),
          isOn: Binding(
            get: { plant.wateringReminder == true }, set: { plant.wateringReminder = $0 }
          ))
      }
      Button(s.t("Save", "Сохранить")) {
        plant.name = plant.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plant.name.isEmpty else { return }
        if s.update({ garden in
          if let i = garden.plants.firstIndex(where: { $0.id == plant.id }) {
            let treatment = garden.plants[i].treatment
            garden.plants[i] = plant
            garden.plants[i].treatment = treatment
          } else {
            garden.plants.append(plant)
          }
          if let scanID, let i = garden.scans.firstIndex(where: { $0.id == scanID }) {
            garden.scans[i].plantID = plant.id
          }
        }) {
          s.scheduleWatering(plant.id)
          if scanID != nil {
            s.selected = nil
            s.tab = 3
          }
          dismiss()
        }
      }.accessibilityIdentifier("savePlant").disabled(
        plant.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      if existing {
        let scans = s.garden.scans.filter { $0.plantID == plant.id }.sorted { $0.date > $1.date }
        TreatmentSection(plantID: plant.id, scans: scans)
        let health = s.garden.health(plant.id)
        Section(s.t("Health", "Здоровье")) {
          let labels = [
            "healthy": "Здоровое", "watch": "Наблюдать", "poor": "Плохое состояние",
            "unknown": "Мало данных", "treatment": "На лечении", "recovering": "Восстанавливается",
          ]
          Label(
            s.t(health.status.rawValue.capitalized, labels[health.status.rawValue] ?? "—"),
            systemImage: "heart")
          if let score = health.score { ProgressView(value: Double(score), total: 100) }
          if scans.count >= 2, let first = scans.last, let latest = scans.first {
            NavigationLink {
              ComparePhotos(before: first, after: latest)
            } label: {
              Label(
                s.t("Compare first and latest photos", "Сравнить первый и последний снимки"),
                systemImage: "rectangle.split.2x1")
            }
          }
          ForEach(scans) { scan in ScanRow(scan: scan) }
        }
        Button(s.t("Delete plant", "Удалить растение"), role: .destructive) { confirm = true }
      }
    }
    .navigationTitle(existing ? plant.name : s.t("Add plant", "Добавить растение"))
    .navigationBarTitleDisplayMode(.inline)
    .confirmationDialog(
      s.t("Delete plant and keep scans?", "Удалить растение и оставить снимки?"),
      isPresented: $confirm, titleVisibility: .visible
    ) {
      Button(s.t("Delete", "Удалить"), role: .destructive) {
        if s.update({ g in
          g.plants.removeAll { $0.id == plant.id }
          for i in g.scans.indices where g.scans[i].plantID == plant.id { g.scans[i].plantID = nil }
        }) {
          s.scheduleWatering(plant.id)
          dismiss()
        }
      }
    }
  }
}

struct CalendarView: View {
  @EnvironmentObject var s: Store
  @State private var date = Date()
  private var due: [Plant] {
    let calendar = Calendar.current
    return s.garden.plants.filter { plant in
      let days =
        calendar.dateComponents(
          [.day], from: calendar.startOfDay(for: plant.lastWatered),
          to: calendar.startOfDay(for: date)
        ).day ?? 0
      return (days >= plant.interval && days.isMultiple(of: plant.interval))
        || (calendar.isDateInToday(date) && days >= plant.interval)
    }
  }
  var body: some View {
    List {
      DatePicker("", selection: $date, displayedComponents: .date).datePickerStyle(.graphical)
      Section(s.t("Watering", "Полив")) {
        if due.isEmpty {
          Text(s.t("No watering scheduled", "Полив не запланирован")).foregroundStyle(.secondary)
        }
        ForEach(due) { plant in
          HStack {
            Label(plant.name, systemImage: "drop")
            Spacer()
            if Calendar.current.isDateInToday(date) {
              Button(s.t("Watered", "Полито")) {
                if s.update({ g in
                  if let i = g.plants.firstIndex(where: { $0.id == plant.id }) {
                    g.plants[i].lastWatered = Date()
                  }
                }) {
                  s.scheduleWatering(plant.id)
                }
              }
            }
          }
        }
      }
      ForEach(s.garden.plants) { plant in
        let steps = (plant.treatment?.steps ?? []).filter {
          Calendar.current.isDate($0.date, inSameDayAs: date)
        }
        if !steps.isEmpty {
          Section(plant.name) {
            ForEach(steps) { step in TreatmentRow(plantID: plant.id, step: step) }
          }
        }
      }
    }.navigationTitle(s.t("Care calendar", "Календарь ухода")).navigationBarTitleDisplayMode(
      .inline)
  }
}
