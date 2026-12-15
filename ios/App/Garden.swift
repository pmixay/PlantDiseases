import SwiftUI

/// The Home tab: what needs care today, the ways into a check, and the scan history.
struct Home: View {
  @EnvironmentObject var s: Store
  @State private var deleting: Scan?

  var body: some View {
    List {
      Section {
        HomeHeader()
        Button {
          s.tab = 2
        } label: {
          Label(s.t("Check a leaf", "Проверить лист"), systemImage: "viewfinder")
            .frame(maxWidth: .infinity)
        }.glassButton(prominent: true).controlSize(.large)
      }.listRowBackground(Color.clear).listRowSeparator(.hidden)
      HomeCare()
      Section {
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
      history
    }
    .navigationTitle("PlantDiseases")
    .confirmationDialog(
      s.t("Delete this scan?", "Удалить этот анализ?"),
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      titleVisibility: .visible
    ) {
      Button(s.t("Delete", "Удалить"), role: .destructive) {
        if let scan = deleting { remove(scan) }
        deleting = nil
      }
    }
  }

  var history: some View {
    Section(s.t("Scan history", "История анализов")) {
      if s.garden.scans.isEmpty {
        Text(s.t("Your first result will appear here.", "Здесь появится первый результат."))
      }
      ForEach(s.garden.scans) { scan in
        ScanRow(scan: scan).swipeActions {
          Button(role: .destructive) {
            deleting = scan
          } label: {
            Label(s.t("Delete", "Удалить"), systemImage: "trash")
          }
        }
      }
    }
  }

  func remove(_ scan: Scan) {
    let file = s.photo(scan)
    if s.update({ garden in garden.scans.removeAll { $0.id == scan.id } }) {
      try? FileManager.default.removeItem(at: file)
    }
  }
}

/// A greeting and one line about the garden.
struct HomeHeader: View {
  @EnvironmentObject var s: Store
  var body: some View {
    let hour = Calendar.current.component(.hour, from: Date())
    let open = CareDay(s.garden, date: Date(), russian: s.russian).openCount
    VStack(alignment: .leading, spacing: 4) {
      Text(CareText.greeting(hour: hour, russian: s.russian)).font(.title2.bold())
      Text(line(open))
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  func line(_ open: Int) -> String {
    if s.garden.plants.isEmpty {
      return s.t(
        "Add a plant to see its care here.", "Добавьте растение, чтобы видеть уход здесь.")
    }
    if open == 0 { return s.t("Nothing needs care today.", "Сегодня уход не нужен.") }
    return s.t(
      "Today: \(CareText.tasks(open, russian: false))", "Сегодня: \(CareText.tasks(open, russian: true))")
  }
}

/// The work due today (and anything missed), with the done buttons.
struct HomeCare: View {
  @EnvironmentObject var s: Store
  var body: some View {
    let today = CareDay(s.garden, date: Date(), russian: s.russian)
    if today.openCount > 0 {
      Section(s.t("Do today", "На сегодня")) {
        CareTasks(day: today, today: true)
      }
    }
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
        VStack(alignment: .leading, spacing: 2) {
          Text(scan.result.title(s.russian)).bold()
          if let plant = scan.plantID.flatMap({ s.garden.plant($0) }) {
            Text(plant.name).font(.caption.bold())
          }
          Text(scan.date, style: .date).font(.caption.bold())
        }
        Spacer()
        Image(systemName: "chevron.right").font(.caption)
      }.foregroundStyle(.primary)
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

/// The Garden tab: plants by room with what is due, search once the list is long.
struct GardenView: View {
  @EnvironmentObject var s: Store
  @State private var query = ""
  static let searchFrom = 8

  var plants: [Plant] { query.isEmpty ? s.garden.plants : s.garden.plants(matching: query) }

  var body: some View {
    Group {
      if s.garden.plants.isEmpty {
        empty
      } else {
        list
      }
    }
    .navigationTitle(s.t("My Garden", "Мой сад"))
    .modifier(LongListSearch(enabled: s.garden.plants.count >= Self.searchFrom, text: $query))
  }

  var empty: some View {
    // Not `ContentUnavailableView`: it draws its description grey.
    VStack(spacing: 12) {
      Image(systemName: "leaf").font(.system(size: 44)).foregroundStyle(leaf)
      Text(s.t("Your garden is ready", "Ваш сад готов")).font(.title3.bold())
      Text(
        s.t(
          "Add your first plant to keep scans, care notes and watering history together.",
          "Добавьте первое растение, чтобы хранить сканы, заметки и полив вместе.")
      ).multilineTextAlignment(.center)
      NavigationLink {
        PlantEditor(plant: Plant(name: ""))
      } label: {
        Text(s.t("Add your first plant", "Добавить первое растение")).padding(.horizontal, 8)
      }
      .glassButton(prominent: true).controlSize(.large).padding(.top, 8)
      .accessibilityIdentifier("addPlant")
    }
    .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  var list: some View {
    List {
      summary
      CalendarLink()
      HomeCare()
      if plants.isEmpty {
        StateNote(
          icon: "magnifyingglass",
          text: s.t("No plants match \"\(query)\".", "Нет растений по запросу \"\(query)\"."))
          .listRowBackground(Color.clear)
      }
      ForEach(Garden.groups(plants)) { group in
        Section(group.room.isEmpty ? s.t("Unassigned", "Без комнаты") : group.room) {
          ForEach(group.plantIDs, id: \.self) { id in
            if let plant = s.garden.plant(id) { GardenRow(plant: plant) }
          }
        }
      }
      NavigationLink {
        PlantEditor(plant: Plant(name: ""))
      } label: {
        Label(s.t("Add plant", "Добавить растение"), systemImage: "plus")
      }.accessibilityIdentifier("addPlant")
    }
  }

  var summary: some View {
    let plants = CareText.plants(s.garden.plants.count, russian: s.russian)
    let scans = CareText.scans(s.garden.scans.count, russian: s.russian)
    return Text(plants + ", " + scans).font(.subheadline).listRowBackground(Color.clear)
  }
}

/// `.searchable` only when the list is long enough to need it.
struct LongListSearch: ViewModifier {
  let enabled: Bool
  @Binding var text: String
  @EnvironmentObject var s: Store
  func body(content: Content) -> some View {
    if enabled {
      content.searchable(
        text: $text, prompt: s.t("Search plants", "Поиск растений"))
    } else {
      content
    }
  }
}

struct GardenRow: View {
  @EnvironmentObject var s: Store
  let plant: Plant

  var body: some View {
    NavigationLink {
      PlantDetail(plantID: plant.id)
    } label: {
      HStack(spacing: 12) {
        thumb
        VStack(alignment: .leading, spacing: 2) {
          Text(plant.name).bold()
          if !plant.species.isEmpty { Text(plant.species).font(.caption.bold()) }
          if let line = next { Text(line).font(.caption.bold()) }
        }
        Spacer()
        if let score = s.garden.health(plant.id).score { Chip(text: "\(score)%", icon: "heart") }
      }
    }
    .accessibilityIdentifier("plant." + plant.name)
    .swipeActions(edge: .leading) {
      Button {
        if s.update({ $0.markWatered(plant.id) }) { s.scheduleCare(plant.id) }
      } label: {
        Label(s.t("Watered", "Полито"), systemImage: "drop")
      }.tint(leaf)
    }
  }

  @ViewBuilder var thumb: some View {
    if let scan = s.garden.scans(of: plant.id).first, let image = s.image(scan) {
      Image(uiImage: image).resizable().scaledToFill().frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    } else {
      Image(systemName: "leaf.fill").foregroundStyle(leaf).frame(width: 48, height: 48)
        .background(soft, in: Circle())
    }
  }

  var next: String? {
    guard let item = plant.nextCare() else { return nil }
    let title = ReminderPresets.preset(forType: item.type).label(ru: s.russian)
    return CareText.due(title, days: item.days, russian: s.russian)
  }
}
