import SwiftUI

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
