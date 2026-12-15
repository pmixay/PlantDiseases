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

/// The Garden tab (GardenFragment, fragment_garden.xml): the plain header with the search
/// action and the summary, the care calendar and "Add room" pair, the "Do today" card, the
/// search field when it is open, the room cards with the unassigned bucket last, the empty
/// state of a garden with nothing in it, and the "Add plant" button floating above.
struct GardenView: View {
  @EnvironmentObject var s: Store
  @State private var searching = false
  @State private var query = ""
  @State private var adding = false
  @State private var addingRoom = false
  @State private var renaming: String?
  @State private var deleting: String?

  /// Rooms or plants: the empty state shows only for a garden with neither.
  var hasContent: Bool { !s.garden.plants.isEmpty || !s.garden.roomNames.isEmpty }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        PageHeader(s.r("garden_title"), subtitle: hasContent ? summary : nil) {
          HeaderIconButton(icon: "ic_search", label: s.r("garden_search_hint")) {
            searching.toggle()
            if !searching { query = "" }
          }
          .accessibilityIdentifier("gardenSearchToggle")
        }
        VStack(alignment: .leading, spacing: 0) {
          if hasContent {
            actions.padding(.top, Space.lg)
          }
          if !s.garden.plants.isEmpty {
            GardenDoTodayCard().padding(.top, Space.lg)
          }
          if searching {
            SearchField(text: $query, prompt: s.r("garden_search_hint"), identifier: "gardenSearch")
              .padding(.top, Space.md)
          }
          if hasContent {
            rooms.padding(.top, Space.lg)
          } else {
            empty.padding(.top, Space.xl2)
          }
        }
        .padding(.horizontal, Space.gutter)
      }
      .padding(.bottom, 96)
    }
    .tabPage()
    .overlay(alignment: .bottomTrailing) {
      if hasContent {
        FloatingButton(icon: "ic_garden", label: s.r("add_plant"), identifier: "addPlant") {
          adding = true
        }
        .padding(.trailing, Space.lg).padding(.bottom, Space.xl)
      }
    }
    .sheet(isPresented: $adding) {
      NavigationStack { PlantEditor(plant: Plant(name: ""), sheet: true) }
    }
    .sheet(isPresented: $addingRoom) { RoomNameSheet(existing: nil) }
    .sheet(item: renamingItem) { item in RoomNameSheet(existing: item.name) }
    .modifier(RoomDeleteConfirm(room: $deleting))
  }

  var renamingItem: Binding<GardenRoomName?> {
    Binding(
      get: { renaming.map { GardenRoomName(name: $0) } },
      set: { renaming = $0?.name })
  }

  /// "2 rooms, 3 plants watched with 5 scans".
  var summary: String {
    let rooms = s.garden.roomNames.count
    let plants = s.garden.plants.count
    let scans = s.garden.scans.filter { $0.plantID != nil }.count
    return s.r(
      "garden_subtitle_combined", s.rq("room_count", rooms),
      s.rq("garden_summary", plants, plants, s.rq("scan_count", scans)))
  }

  /// The care calendar and "Add room", paired at a fixed place under the header.
  var actions: some View {
    HStack(spacing: Space.sm) {
      NavigationLink {
        CalendarView()
      } label: {
        ButtonLabel(s.r("garden_care_calendar"), icon: "ic_calendar")
      }
      .appButton(.outlined, fullWidth: true)
      .accessibilityIdentifier("calendar")
      Button {
        addingRoom = true
      } label: {
        ButtonLabel(s.r("room_add"), icon: "ic_add")
      }
      .appButton(.outlined, fullWidth: true)
      .accessibilityIdentifier("addRoom")
    }
  }

  @ViewBuilder var rooms: some View {
    let cards = s.garden.roomCards(matching: searching ? query : "")
    let needle = searching ? query.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    if cards.isEmpty && !needle.isEmpty {
      Text(s.r("garden_search_empty", needle)).appFont(.body).foregroundStyle(ink)
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        .padding(.horizontal, Space.sm).padding(.vertical, Space.xl2)
    } else {
      VStack(alignment: .leading, spacing: Space.md) {
        if s.garden.roomNames.isEmpty && needle.isEmpty {
          // Plants but no rooms yet: a nudge, not an error.
          Text(s.r("room_why_hint")).appFont(.bodySmall).foregroundStyle(ink)
            .padding(.horizontal, Space.xs)
        }
        ForEach(cards) { card in roomCard(card) }
      }
    }
  }

  func roomCard(_ card: GardenRoomSummary) -> some View {
    NavigationLink {
      RoomDetailView(room: card.name)
    } label: {
      GardenRoomCard(room: card)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(card.name.map { "room." + $0 } ?? "room.unassigned")
    .contextMenu {
      if let name = card.name {
        Button(s.r("room_rename")) { renaming = name }
        Button(s.r("room_delete"), role: .destructive) { deleting = name }
      }
    }
  }

  /// garden_empty_state: the picture, the title and hint, "Add your first plant" and the
  /// "Add room" text button.
  var empty: some View {
    EmptyState(
      illustration: "illustration_empty_garden", title: s.r("empty_garden_title"),
      text: s.r("empty_garden_hint"), action: s.r("empty_garden_cta_add"), actionIcon: "ic_garden",
      actionIdentifier: "addPlant", run: { adding = true }, secondary: s.r("room_add"),
      secondaryIcon: "ic_add", runSecondary: { addingRoom = true })
  }
}

/// A room name as a sheet item.
struct GardenRoomName: Identifiable {
  let name: String
  var id: String { name }
}
