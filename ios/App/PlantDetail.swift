import SwiftUI

/// A plant on its own screen: photo, health, care, treatment, species, moon, notes.
struct PlantDetail: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let plantID: UUID
  @State private var confirm = false
  @State private var editing = false

  var body: some View {
    if let plant = s.garden.plant(plantID) {
      ScrollView {
        VStack(alignment: .leading, spacing: Metrics.gap) {
          PlantHeader(plant: plant)
          PlantHealthCard(plantID: plantID)
          PlantCareCard(plant: plant)
          CareAdviceCard(plant: plant)
          TreatmentSection(plantID: plantID, scans: s.garden.scans(of: plantID))
          PlantScans(plantID: plantID)
          PlantSpecies(plant: plant)
          FeedingGuideCard(plant: plant)
          PlantLunar(plant: plant)
          if !plant.notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
              SectionHeader(title: s.t("Notes", "Заметки"))
              Text(plant.notes)
            }.card()
          }
        }.padding(.horizontal, Metrics.gap).padding(.bottom, 24)
      }
      .navigationTitle(plant.name).navigationBarTitleDisplayMode(.large)
      .bottomBar { PlantActions(plant: plant) }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            // A link inside a menu does not navigate: the menu sets a flag instead.
            Button {
              editing = true
            } label: {
              Label(s.t("Edit", "Изменить"), systemImage: "pencil")
            }
            Button(role: .destructive) {
              confirm = true
            } label: {
              Label(s.t("Delete plant", "Удалить растение"), systemImage: "trash")
            }
          } label: {
            Image(systemName: "ellipsis.circle")
          }.accessibilityLabel(s.t("More", "Ещё"))
        }
      }
      .navigationDestination(isPresented: $editing) { PlantEditor(plant: plant) }
      .confirmationDialog(
        s.t("Delete plant and keep scans?", "Удалить растение и оставить снимки?"),
        isPresented: $confirm, titleVisibility: .visible
      ) {
        Button(s.t("Delete", "Удалить"), role: .destructive) {
          if s.update({ $0.removePlant(plantID) }) {
            s.scheduleCare(plantID)
            dismiss()
          }
        }
      }
    } else {
      StateNote(icon: "leaf", text: s.t("This plant is gone.", "Этого растения больше нет."))
    }
  }
}

/// The floating "done" actions: one prominent, the other plain.
struct PlantActions: View {
  @EnvironmentObject var s: Store
  let plant: Plant
  var body: some View {
    ActionBar {
      GlassGroup {
        Button {
          done { $0.markWatered(plant.id) }
        } label: {
          Label(s.t("Watered", "Полито"), systemImage: "drop.fill").frame(maxWidth: .infinity)
        }.glassButton(prominent: true)
        if plant.feeds {
          Button {
            done { $0.markFed(plant.id) }
          } label: {
            Label(s.t("Fed", "Подкормлено"), systemImage: "leaf.fill").frame(maxWidth: .infinity)
          }.glassButton()
        }
      }
    }
  }

  func done(_ change: (inout Garden) -> Void) {
    if s.update(change) { s.scheduleCare(plant.id) }
  }
}

struct PlantHeader: View {
  @EnvironmentObject var s: Store
  let plant: Plant
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let scan = s.garden.scans(of: plant.id).first, let image = s.image(scan) {
        Image(uiImage: image).resizable().scaledToFill().frame(height: 220)
          .frame(maxWidth: .infinity)
          .clipShape(RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous))
          .accessibilityHidden(true)
      }
      HStack(spacing: 8) {
        if !plant.room.isEmpty { Chip(text: plant.room, icon: "house") }
        if !plant.species.isEmpty { Chip(text: plant.species, icon: "leaf") }
      }
    }
  }
}

struct PlantHealthCard: View {
  @EnvironmentObject var s: Store
  let plantID: UUID

  var body: some View {
    let health = s.garden.health(plantID)
    let count = s.garden.readings(of: plantID).count
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        SectionHeader(title: s.t("Health", "Здоровье"))
        if let score = health.score { Text("\(score)%").font(.title2.bold()) }
      }
      Label(health.label(russian: s.russian, scanCount: count), systemImage: "heart.fill")
        .foregroundStyle(.primary)
      if let score = health.score { ProgressView(value: Double(score), total: 100).tint(leaf) }
      if health.trend != nil {
        HStack {
          Image(systemName: icon(health.trend)).foregroundStyle(tint(health.trend))
          Text(health.trendLabel(russian: s.russian))
          if let delta = health.deltaText(russian: s.russian) { Text(delta).font(.caption.bold()) }
        }
      } else if health.score == nil || count < Health.minReadings {
        Text(Health.needMoreScans(russian: s.russian))
      }
      if health.series.count >= 2 { Sparkline(values: health.series).frame(height: 44) }
    }.card()
  }

  func icon(_ trend: Health.Trend?) -> String {
    switch trend {
    case .improving?: return "arrow.up.right"
    case .declining?: return "arrow.down.right"
    default: return "arrow.right"
    }
  }

  func tint(_ trend: Health.Trend?) -> Color {
    switch trend {
    case .improving?: return leaf
    case .declining?: return danger
    default: return .orange
    }
  }
}

/// The score history as a line, oldest to newest.
struct Sparkline: View {
  let values: [Int]
  var body: some View {
    GeometryReader { geo in
      let top = Double(max(100, values.max() ?? 100))
      let step = geo.size.width / CGFloat(max(1, values.count - 1))
      Path { path in
        for (i, value) in values.enumerated() {
          let point = CGPoint(
            x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat(Double(value) / top)))
          if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
      }.stroke(leaf, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }.accessibilityHidden(true)
  }
}

/// The plant's scans and the first-versus-latest comparison.
struct PlantScans: View {
  @EnvironmentObject var s: Store
  let plantID: UUID
  var body: some View {
    let scans = s.garden.scans(of: plantID)
    if !scans.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        SectionHeader(
          title: s.t("Scans", "Снимки"), caption: CareText.scans(scans.count, russian: s.russian))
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
      }.card()
    }
  }
}

/// The species line: the shared species card, and a way into its full page.
struct PlantSpecies: View {
  @EnvironmentObject var s: Store
  let plant: Plant
  var body: some View {
    if !plant.speciesQuery.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        SpeciesInfoCard(name: plant.speciesQuery)
        NavigationLink {
          SpeciesDetail(name: plant.speciesQuery)
        } label: {
          Label(s.t("About this species", "Об этом виде"), systemImage: "book")
        }
      }
    }
  }
}
