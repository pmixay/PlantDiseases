import SwiftUI

/// The add and edit plant dialog (PlantDialogs.showAddEditPlantDialog): the header with the
/// garden icon, the title and its line, then the name, the species and the room picker. Save
/// checks the name; with a `scanID` it attaches that scan and moves to the Garden tab.
/// It is pushed from a result's "Add to garden" and shown as a sheet (`sheet: true`, with a
/// Cancel button) from the Garden tab, a room and the plant screen.
struct PlantEditor: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var plant: Plant
  var scanID: UUID? = nil
  var sheet: Bool = false
  @State private var species: String
  @State private var nameError: String?
  @State private var addingRoom = false
  private let startSpecies: String

  init(plant: Plant, scanID: UUID? = nil, sheet: Bool = false) {
    _plant = State(initialValue: plant)
    self.scanID = scanID
    self.sheet = sheet
    let shown = plant.species.isEmpty ? (plant.scientificName ?? "") : plant.species
    _species = State(initialValue: shown)
    startSpecies = shown
  }

  var existing: Bool { s.garden.plants.contains { $0.id == plant.id } }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        header
        VStack(alignment: .leading, spacing: 10) {
          OutlinedField(
            label: s.r("plant_name"), text: $plant.name, error: nameError, identifier: "plantName")
          OutlinedField(
            label: s.r("plant_species"), text: $species, identifier: "plantSpecies")
          roomPicker
        }
        .padding(18)
      }
    }
    .pageTitle(existing ? s.r("edit_plant") : s.r("add_plant"))
    .toolbar {
      if sheet {
        ToolbarItem(placement: .cancellationAction) {
          Button(s.r("cancel")) { dismiss() }.accessibilityIdentifier("formCancel")
        }
      }
      // Save stays in the bar: it is in reach while the keyboard is up.
      ToolbarItem(placement: .confirmationAction) {
        Button(s.r("save"), action: save).accessibilityIdentifier("savePlant")
      }
    }
    .onChange(of: plant.name) { _, _ in nameError = nil }
    .sheet(isPresented: $addingRoom) {
      RoomNameSheet(existing: nil) { saved in plant.room = saved }
    }
  }

  /// The dialog's header: `ic_garden` in `primary` (28 in a 52 frame), the title in 20
  /// black and the line under it.
  var header: some View {
    HStack(spacing: 14) {
      Icon("ic_garden", size: 28).foregroundStyle(leaf).frame(width: 52, height: 52)
      VStack(alignment: .leading, spacing: 3) {
        Text(existing ? s.r("edit_plant") : s.r("add_plant"))
          .appFont(size: TextSize.title, weight: .black).foregroundStyle(ink)
        Text(existing ? s.r("plant_dialog_edit_subtitle") : s.r("plant_dialog_add_subtitle"))
          .appFont(.bodySmall).foregroundStyle(ink)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(18)
  }

  /// The tap-to-pick room row (buildRoomPickerRow): `ic_room`, "Room (optional)" over the
  /// current choice, a chevron. The menu lists Unassigned, every room and "Add room".
  var roomPicker: some View {
    Menu {
      Picker(selection: roomChoice) {
        Text(s.r("plant_room_unassigned")).tag("")
        ForEach(s.garden.roomNames, id: \.self) { name in Text(name).tag(GardenRooms.key(name)) }
      } label: {
        Text(s.r("plant_room"))
      }
      Button {
        addingRoom = true
      } label: {
        Label {
          Text(s.r("room_add"))
        } icon: {
          Icon("ic_add", size: 18)
        }
      }
    } label: {
      HStack(spacing: 10) {
        Icon("ic_room", size: 20).foregroundStyle(mutedInk)
        VStack(alignment: .leading, spacing: 0) {
          Text(s.r("plant_room")).appFont(.caption).foregroundStyle(ink)
          Text(roomLabel).appFont(.bodySmall).foregroundStyle(ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Icon("ic_chevron_down", size: 18).foregroundStyle(mutedInk)
      }
      .padding(14)
      .background(tone("icon_bg"), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("plantRoom")
  }

  var roomLabel: String {
    s.garden.room(named: plant.room) ?? (plant.room.trimmingCharacters(in: .whitespaces).isEmpty
      ? s.r("plant_room_unassigned") : plant.room)
  }

  /// The picker works on room keys, so "kitchen" and "Kitchen" are one choice.
  var roomChoice: Binding<String> {
    Binding(
      get: { GardenRooms.key(plant.room) },
      set: { key in
        plant.room = s.garden.roomNames.first { GardenRooms.key($0) == key } ?? ""
      })
  }

  func save() {
    let name = plant.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else {
      nameError = s.r("plant_name_required")
      return
    }
    var saved = plant
    saved.name = name
    saved.room = plant.room.trimmingCharacters(in: .whitespacesAndNewlines)
    let typed = species.trimmingCharacters(in: .whitespacesAndNewlines)
    // A changed species is the owner's own text: it replaces the name a scan filled in.
    if typed != startSpecies.trimmingCharacters(in: .whitespacesAndNewlines) {
      saved.species = typed
      saved.scientificName = nil
    }
    let scanID = scanID
    if s.update({ garden in
      if let i = garden.plants.firstIndex(where: { $0.id == saved.id }) {
        garden.plants[i].name = saved.name
        garden.plants[i].species = saved.species
        garden.plants[i].scientificName = saved.scientificName
        garden.plants[i].room = saved.room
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
