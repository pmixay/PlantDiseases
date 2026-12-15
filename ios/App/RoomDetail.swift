import SwiftUI

/// One room's plants, or the unassigned ones when `room` is nil (RoomDetailActivity,
/// activity_room_detail.xml): the room's name with its plant count in the bar, "Add plant"
/// beside it and Rename and Delete in the menu (not for the unassigned bucket), the plant
/// cards (item_plant_card) with Edit and Delete on a long press, and the empty room's
/// picture, text and "Add plant" button.
struct RoomDetailView: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let room: String?
  @State private var name: String?
  @State private var adding = false
  @State private var editing: Plant?
  @State private var deletingPlant: Plant?
  @State private var renaming = false
  @State private var deletingRoom: String?
  @State private var toast: String?

  init(room: String?) {
    self.room = room
    _name = State(initialValue: room)
  }

  var plants: [Plant] { s.garden.plants(inRoom: name) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if plants.isEmpty {
          empty.padding(.top, Space.xl2)
        } else {
          ForEach(plants) { plant in card(plant).padding(.bottom, Space.md) }
        }
      }
      .padding(.horizontal, Space.gutter).padding(.top, Space.lg).padding(.bottom, Space.xl3)
    }
    .navigationTitle(title)
    .pushedPage()
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .principal) { header }
      ToolbarItemGroup(placement: .primaryAction) {
        Button {
          adding = true
        } label: {
          Icon("ic_add", size: 24).foregroundStyle(tone("toolbar_title"))
        }
        .accessibilityLabel(Text(s.r("add_plant")))
        .accessibilityIdentifier("roomAddPlant")
        if let current = name {
          Menu {
            Button(s.r("room_rename")) { renaming = true }
            Button(s.r("room_delete"), role: .destructive) { deletingRoom = current }
          } label: {
            Icon("ic_more_horiz", size: 24).foregroundStyle(tone("toolbar_title"))
          }
          .accessibilityLabel(Text(s.r("action_more")))
        }
      }
    }
    .pageBackground()
    .sheet(isPresented: $adding) {
      NavigationStack { PlantEditor(plant: newPlant, sheet: true) }
    }
    .sheet(item: $editing) { plant in
      NavigationStack { PlantEditor(plant: plant, sheet: true) }
    }
    .sheet(isPresented: $renaming) {
      RoomNameSheet(existing: name) { saved in name = saved }
    }
    .modifier(RoomDeleteConfirm(room: $deletingRoom) { dismiss() })
    .modifier(PlantDeleteConfirm(plant: $deletingPlant) { toast = s.r("plant_deleted") })
    .snackbar($toast)
    .onChange(of: s.garden.roomNames) { _, names in
      // Renamed or deleted from another screen: follow the new name, or leave.
      guard let current = name else { return }
      if let found = names.first(where: { GardenRooms.key($0) == GardenRooms.key(current) }) {
        name = found
      } else {
        dismiss()
      }
    }
  }

  var title: String { name ?? s.r("plant_room_unassigned") }

  /// The bar's title block: the room's name (20 black) over its plant count.
  var header: some View {
    VStack(spacing: 0) {
      Text(title).appFont(.toolbar).foregroundStyle(tone("toolbar_title")).lineLimit(1)
      Text(s.rq("room_plants_count", plants.count)).appFont(.bodySmall)
        .foregroundStyle(tone("toolbar_title")).lineLimit(1)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  var newPlant: Plant {
    var plant = Plant(name: "")
    plant.room = name ?? ""
    return plant
  }

  func card(_ plant: Plant) -> some View {
    NavigationLink {
      PlantDetail(plantID: plant.id)
    } label: {
      GardenRow(plant: plant)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("plant." + plant.name)
    .contextMenu {
      Button(s.r("edit_plant")) { editing = plant }
      Button(s.r("delete_plant"), role: .destructive) { deletingPlant = plant }
    }
  }

  /// room_detail_empty_state: the faint room icon, the hint and "Add plant".
  var empty: some View {
    VStack(spacing: 0) {
      Icon("ic_room", size: 96).foregroundStyle(mutedInk.opacity(0.4))
      Text(s.r("room_empty_plants")).appFont(.body).foregroundStyle(ink)
        .multilineTextAlignment(.center).padding(.top, Space.md)
      Button {
        adding = true
      } label: {
        ButtonLabel(s.r("add_plant"), icon: "ic_add")
      }
      .appButton(.filled)
      .padding(.top, Space.lg)
    }
    .padding(.horizontal, Space.xl2)
    .frame(maxWidth: .infinity)
  }
}

/// PlantDialogs.confirmDeletePlantDialog: the plant's name as the title, what is removed,
/// Cancel and Delete. The plant's reminders are cancelled and its cover photo removed; its
/// scans stay, unlinked.
struct PlantDeleteConfirm: ViewModifier {
  @EnvironmentObject var s: Store
  @Binding var plant: Plant?
  var deleted: () -> Void = {}

  func body(content: Content) -> some View {
    content.alert(
      plant?.name ?? "",
      isPresented: Binding(get: { plant != nil }, set: { if !$0 { plant = nil } })
    ) {
      Button(s.r("cancel"), role: .cancel) { plant = nil }
      Button(s.r("delete"), role: .destructive) {
        if let gone = plant { remove(gone) }
        plant = nil
      }
    } message: {
      Text(s.r("delete_plant_confirm"))
    }
  }

  private func remove(_ gone: Plant) {
    let cover = gone.cover
    guard s.update({ $0.removePlant(gone.id) }) else { return }
    s.scheduleCare(gone.id)
    if let cover, !cover.isEmpty { try? FileManager.default.removeItem(at: s.gardenFile(cover)) }
    deleted()
  }
}
