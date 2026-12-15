import PhotosUI
import SwiftUI

// The plant screen (PlantDetailActivity): the header (DetailHeaderController), the four
// action tiles, then the Overview, Care, History and Gallery tabs. The tabs' cards live in
// PlantDetailOverview.swift, PlantDetailCare.swift and PlantHistory.swift.

/// The plant screen's tabs, in Android's order.
enum PlantDetailTab: Int, CaseIterable, Hashable {
  case overview, care, history, gallery
}

/// Photos the full-screen viewer opens: garden files and the page to start on.
struct PlantPhotoSet: Identifiable {
  let id = UUID()
  let files: [String]
  var start = 0
}

/// Two garden photos for the before and after screen.
struct PlantPhotoPair: Identifiable {
  let id = UUID()
  let before: String
  let after: String
}

struct PlantDetail: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let plantID: UUID
  @State private var tab = PlantDetailTab.overview
  @State private var message: String?
  @State private var editing = false
  @State private var deleting: Plant?
  @State private var more = false
  @State private var schedule = false
  @State private var logging: PlantJournalKind?
  @State private var newScan = false
  @State private var pickingCover = false
  @State private var coverItem: PhotosPickerItem?
  @State private var viewer: PlantPhotoSet?
  @State private var compare: PlantPhotoPair?

  init(plantID: UUID) { self.plantID = plantID }

  var body: some View {
    Group {
      if let plant = s.garden.plant(plantID) {
        page(plant)
      } else {
        VStack(spacing: Space.md) {
          Icon("ic_garden", size: 40).foregroundStyle(leaf)
          Text(s.r("plant_no_longer_available")).appFont(.body).foregroundStyle(ink)
            .multilineTextAlignment(.center)
        }
        .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity).pageBackground()
      }
    }
    .snackbar($message)
  }

  private func page(_ plant: Plant) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        PlantDetailHeader(plant: plant) { openHero() }
        PlantActionTiles { action in run(action) }
          .padding(.top, Space.md)
        SegmentedChoice(
          options: PlantDetailTab.allCases, selection: $tab, label: { tabTitle($0) }
        )
        .padding(.top, Space.lg)
        .accessibilityIdentifier("plantTabs")
        content(plant).padding(.top, Space.lg)
      }
      .padding(.horizontal, Space.gutter).padding(.bottom, Space.xl3)
    }
    .pageBackground()
    .navigationTitle(plant.name)
    .pushedPage()
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      // Android's toolbar has no title here: the name is the header's. The bar keeps the
      // title for VoiceOver and the back stack only.
      ToolbarItem(placement: .principal) { Text(plant.name).hidden() }
      ToolbarItem(placement: .primaryAction) { menu(plant) }
    }
    .sheet(isPresented: $editing) {
      NavigationStack { PlantEditor(plant: plant, sheet: true) }
    }
    .sheet(isPresented: $more) {
      PlantMoreSheet { action in
        more = false
        // The next sheet waits for this one to close.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { run(action) }
      }
      .presentationDetents([.medium])
    }
    .sheet(isPresented: $schedule) { ReminderScheduleSheet(plantID: plantID) }
    .sheet(item: $logging) { kind in
      PlantLogSheet(plantID: plantID, kind: kind) { text in logged(kind, text) }
    }
    .fullScreenCover(item: $viewer) { set in
      PhotoViewer(files: set.files.map(s.gardenFile), start: set.start)
    }
    .fullScreenCover(item: $compare) { pair in
      PhotoCompareView(before: s.gardenFile(pair.before), after: s.gardenFile(pair.after))
    }
    .confirmationDialog(s.r("new_scan"), isPresented: $newScan, titleVisibility: .visible) {
      // The scanner takes the photo or the gallery pick; the accepted result joins this plant.
      Button(s.r("take_photo")) { scanForPlant() }
      Button(s.r("gallery")) { scanForPlant() }
      Button(s.r("cancel"), role: .cancel) {}
    } message: {
      Text(s.r("new_scan_hint"))
    }
    .photosPicker(isPresented: $pickingCover, selection: $coverItem, matching: .images)
    .onChange(of: coverItem) { _, item in
      guard let item else { return }
      coverItem = nil
      Task { await saveCover(item) }
    }
    .modifier(PlantDeleteConfirm(plant: $deleting) { dismiss() })
  }

  @ViewBuilder private func content(_ plant: Plant) -> some View {
    switch tab {
    case .overview:
      PlantOverviewTab(plant: plant, addObservation: { logging = .note }, message: $message)
    case .care:
      PlantCareTab(plant: plant, message: $message, openSchedule: { schedule = true })
    case .history:
      PlantHistoryTab(plant: plant, message: $message) { files, start in
        viewer = PlantPhotoSet(files: files, start: start)
      }
    case .gallery:
      PlantGallery(plantID: plant.id, message: $message) { files, start in
        viewer = PlantPhotoSet(files: files, start: start)
      } compare: { before, after in
        compare = PlantPhotoPair(before: before, after: after)
      }
    }
  }

  private func tabTitle(_ tab: PlantDetailTab) -> String {
    switch tab {
    case .overview: return s.r("plant_tab_overview")
    case .care: return s.r("plant_tab_care")
    case .history: return s.r("plant_tab_history")
    case .gallery: return s.r("plant_tab_gallery")
    }
  }

  private func menu(_ plant: Plant) -> some View {
    Menu {
      Button {
        pickingCover = true
      } label: {
        Text(s.r("cover_photo_set"))
      }
      if plant.cover != nil {
        Button {
          clearCover(plant)
        } label: {
          Text(s.r("cover_photo_clear"))
        }
      }
      Button {
        editing = true
      } label: {
        Text(s.r("edit_plant"))
      }
      Button(role: .destructive) {
        deleting = plant
      } label: {
        Text(s.r("delete_plant"))
      }
    } label: {
      Icon("ic_more_horiz", size: 22).foregroundStyle(ink)
    }
    .accessibilityLabel(Text(s.r("action_more")))
    .accessibilityIdentifier("plantMenu")
  }

  private func run(_ action: PlantAction) {
    switch action {
    case .log(let kind): logging = kind
    case .newScan: newScan = true
    case .more: more = true
    case .reminders: schedule = true
    }
  }

  private func openHero() {
    let files = s.garden.heroPhotos(of: plantID)
    if !files.isEmpty { viewer = PlantPhotoSet(files: files) }
  }

  private func scanForPlant() {
    s.scanTarget = plantID
    s.tab = 2
  }

  /// A logged action: the journal entry, then for watering and feeding the schedule moves on
  /// and the snackbar says when the next reminder comes.
  private func logged(_ kind: PlantJournalKind, _ text: String) {
    var interval: Int?
    let ok = s.update { garden in
      garden.addJournal(kind, text: text, to: plantID)
      guard let plant = garden.plant(plantID) else { return }
      switch kind {
      case .watering:
        garden.markWatered(plantID)
        interval = plant.interval
      case .fertilising where plant.feeds:
        garden.markFed(plantID)
        interval = plant.fertilizeInterval
      default: break
      }
    }
    guard ok else { return }
    if let interval {
      s.scheduleCare(plantID)
      message = s.rq("care_reminder_rescheduled", interval)
    }
  }

  private func clearCover(_ plant: Plant) {
    let old = plant.cover
    if s.update({ $0.setCover(nil, of: plantID) }), let old {
      try? FileManager.default.removeItem(at: s.gardenFile(old))
    }
  }

  /// The picked photo is stored as a JPEG in the garden folder and becomes the cover.
  private func saveCover(_ item: PhotosPickerItem) async {
    guard let data = try? await item.loadTransferable(type: Data.self),
      let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.85)
    else { return }
    let name = "cover-" + UUID().uuidString + ".jpg"
    do {
      try jpeg.write(to: s.gardenFile(name), options: .atomic)
    } catch {
      s.report(error)
      return
    }
    let old = s.garden.plant(plantID)?.cover
    if s.update({ $0.setCover(name, of: plantID) }) {
      if let old { try? FileManager.default.removeItem(at: s.gardenFile(old)) }
      message = s.r("cover_photo_updated")
    } else {
      try? FileManager.default.removeItem(at: s.gardenFile(name))
    }
  }
}

/// What the action tiles and the More sheet ask for.
enum PlantAction: Hashable {
  case log(PlantJournalKind)
  case newScan
  case more
  case reminders
}

extension PlantJournalKind: Identifiable {
  var id: String { rawValue }
}

/// DetailHeaderController.buildHeader: the cover (160 high, opens the viewer), the name in
/// 30 black, the species, the health pill and the three stat pills.
struct PlantDetailHeader: View {
  @EnvironmentObject var s: Store
  let plant: Plant
  var open: () -> Void

  var body: some View {
    let health = s.garden.health(plant.id)
    let readings = s.garden.readings(of: plant.id).count
    VStack(alignment: .leading, spacing: 0) {
      if let file = s.garden.photoName(of: plant.id) {
        Button(action: open) {
          PlantCover(file: file)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(s.r("result_photo_open_cd")))
        .padding(.bottom, Space.lg)
      }
      VStack(alignment: .leading, spacing: 0) {
        Text(plant.name).appFont(size: 30, weight: .black).foregroundStyle(ink).lineLimit(2)
          .accessibilityAddTraits(.isHeader)
        Text(species).appFont(size: 15, weight: .regular).foregroundStyle(ink).lineLimit(1)
          .padding(.top, Space.xs)
        HStack(spacing: 6) {
          Icon("ic_healthy", size: 16).foregroundStyle(leaf)
          Text(healthText(health, readings: readings))
            .appFont(size: TextSize.bodySmall, weight: .medium).foregroundStyle(ink)
        }
        .padding(.horizontal, Space.md).padding(.vertical, 6)
        .background(tone("surface_variant"), in: Capsule())
        .padding(.top, Space.md)
        HStack(spacing: Space.sm) {
          stat(s.r("scans"), s.garden.scans(of: plant.id).count)
          stat(s.r("journal"), plant.journal?.count ?? 0)
          stat(s.r("waterings"), s.garden.wateringCount(of: plant.id))
        }
        .padding(.top, 14)
      }
      .padding(.horizontal, Space.xs)
    }
    .padding(.bottom, Space.md)
  }

  private var species: String {
    if !plant.species.isEmpty { return plant.species }
    if let name = plant.scientificName, !name.isEmpty { return name }
    return s.r("plant_species_unknown")
  }

  private func healthText(_ health: Health, readings: Int) -> String {
    let label = s.healthLabel(health, scanCount: readings)
    if let score = health.score { return s.r("plant_health_header_score", label, score) }
    return s.r("plant_health_header_status", label)
  }

  /// statPill: the value in 18 bold over its 12 bold label, on `bg_stat_pill`.
  private func stat(_ label: String, _ value: Int) -> some View {
    VStack(spacing: Space.xxs) {
      Text("\(value)").appFont(size: 18, weight: .bold).foregroundStyle(ink)
      Text(label).appFont(.caption).foregroundStyle(ink).lineLimit(1)
    }
    .frame(maxWidth: .infinity)
    .padding(10)
    .background(tone("surface_variant"), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .accessibilityElement(children: .combine)
  }
}

/// The 160pt cover, read from disk off the main thread.
struct PlantCover: View {
  @EnvironmentObject var s: Store
  let file: String
  @State private var image: UIImage?

  var body: some View {
    Color.clear
      .frame(maxWidth: .infinity).frame(height: 160)
      .overlay {
        if let image {
          Image(uiImage: image).resizable().scaledToFill()
        } else {
          tone("icon_bg")
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .task(id: file) {
        let url = s.gardenFile(file)
        image = await Task.detached(priority: .userInitiated) {
          guard let full = UIImage(contentsOfFile: url.path) else { return nil }
          return full.preparingThumbnail(of: CGSize(width: 1200, height: 1200)) ?? full
        }.value
      }
  }
}

/// actionRow: four equal tiles, 66 high, a 24pt icon in `primary` over a 12 medium label.
struct PlantActionTiles: View {
  @EnvironmentObject var s: Store
  var run: (PlantAction) -> Void

  var body: some View {
    HStack(spacing: Space.sm) {
      tile(s.r("log_watering"), "ic_watering", .log(.watering), id: "logWatering")
      tile(s.r("add_note"), "ic_note_pencil", .log(.note), id: "addNote")
      tile(s.r("new_scan"), "ic_scan", .newScan, id: "plantNewScan")
      tile(s.r("action_more"), "ic_clock", .more, id: "plantMore")
    }
  }

  private func tile(_ label: String, _ icon: String, _ action: PlantAction, id: String) -> some View {
    Button {
      run(action)
    } label: {
      VStack(spacing: Space.xs) {
        Icon(icon, size: 24).foregroundStyle(leaf)
        Text(label).appFont(size: TextSize.caption, weight: .medium).foregroundStyle(ink)
          .lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity).frame(height: 66)
      .background(tone("surface"), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .strokeBorder(tone("card_stroke"), lineWidth: Stroke.hairline))
      .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(id)
  }
}

/// showMoreActionsSheet: Reminders and the rarer logs.
struct PlantMoreSheet: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  var run: (PlantAction) -> Void

  var body: some View {
    SheetScaffold(s.r("action_more_title"), close: { dismiss() }) {
      VStack(spacing: 0) {
        row(s.r("reminders"), "ic_clock", .reminders)
        row(s.r("log_fertilising"), "ic_treatment", .log(.fertilising))
        row(s.r("log_pruning"), "ic_note_pencil", .log(.pruning))
        row(s.r("log_repotting"), "ic_garden", .log(.repotting))
        row(s.r("log_misting"), "ic_warning", .log(.misting))
      }
    }
  }

  private func row(_ label: String, _ icon: String, _ action: PlantAction) -> some View {
    Button {
      run(action)
    } label: {
      HStack(spacing: Space.lg) {
        Icon(icon, size: 24).foregroundStyle(leaf)
        Text(label).appFont(.bodyMedium).foregroundStyle(ink)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.vertical, 14)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// The log dialogs (dialog_gradient_input): the action's icon in a circle and its title over
/// one text field. A note needs text; the other logs may be empty.
struct PlantLogSheet: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let plantID: UUID
  let kind: PlantJournalKind
  var initial = ""
  var title: String? = nil
  var save: (String) -> Void
  @State private var text = ""
  @State private var error: String?

  var body: some View {
    FormSheet(title ?? titleText, confirm: s.r("reminder_save"), cancel: { dismiss() }) {
      let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if kind.needsText && clean.isEmpty {
        error = s.r("journal_text_required")
        return
      }
      save(clean)
      dismiss()
    } content: {
      HStack(spacing: Space.md) {
        IconBadge(icon: Self.icon(kind), size: 52, iconSize: 28)
        Text(title ?? titleText).appFont(size: TextSize.title, weight: .medium)
          .foregroundStyle(ink)
      }
      OutlinedField(
        label: hintText, text: $text, error: error, multiline: true,
        identifier: "journalText")
    }
    .onAppear { text = initial }
    .onChange(of: text) { _, _ in error = nil }
  }

  private var titleText: String {
    switch kind {
    case .note, .photo: return s.r("add_note")
    case .watering: return s.r("log_watering")
    case .fertilising: return s.r("log_fertilising")
    case .repotting: return s.r("log_repotting")
    case .pruning: return s.r("log_pruning")
    case .misting: return s.r("log_misting")
    }
  }

  private var hintText: String {
    switch kind {
    case .note, .photo: return s.r("note_hint")
    case .watering: return s.r("watering_hint")
    case .fertilising: return s.r("fertilising_hint")
    case .repotting: return s.r("repotting_hint")
    case .pruning: return s.r("pruning_hint")
    case .misting: return s.r("misting_hint")
    }
  }

  /// DetailJournalController's icon of each entry type.
  static func icon(_ kind: PlantJournalKind) -> String {
    switch kind {
    case .note: return "ic_care"
    case .photo: return "ic_gallery"
    case .watering: return "ic_watering"
    case .fertilising: return "ic_treatment"
    case .repotting: return "ic_garden"
    case .pruning: return "ic_note_pencil"
    case .misting: return "ic_warning"
    }
  }
}

extension View {
  /// The plant screen's cards (detail_*_card.xml): `surface`, radius_lg, `card_stroke`.
  func plantDetailCard(padding: CGFloat = Space.lg) -> some View {
    self.padding(.horizontal, padding).padding(.vertical, 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(tone("surface"), in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
          .strokeBorder(tone("card_stroke"), lineWidth: Stroke.hairline))
  }
}
