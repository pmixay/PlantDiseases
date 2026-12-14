import CoreLocation
import MapKit
import SwiftUI

// MARK: approximate location

/// Asks for the phone's position only when a person taps a location feature, rounds it to
/// about 1 km and keeps nothing: every answer is used once and dropped.
final class CoarseLocator: NSObject, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private var waiting: CheckedContinuation<CLLocation?, Never>?

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyReduced
  }

  /// Nil when the person declines, location is off or the fix fails.
  @MainActor
  func locate() async -> CoarseLocation? {
    guard let place = await current() else { return nil }
    var country: String?
    var city: String?
    if let mark = try? await CLGeocoder().reverseGeocodeLocation(place).first {
      country = mark.isoCountryCode
      city = mark.locality
    }
    return CoarseLocation(
      lat: place.coordinate.latitude, lon: place.coordinate.longitude,
      country: country, city: city)
  }

  @MainActor
  private func current() async -> CLLocation? {
    guard waiting == nil else { return nil }
    return await withCheckedContinuation { (continuation: CheckedContinuation<CLLocation?, Never>) in
      waiting = continuation
      switch manager.authorizationStatus {
      case .notDetermined: manager.requestWhenInUseAuthorization()
      case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
      default: finish(nil)
      }
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard waiting != nil else { return }
    switch manager.authorizationStatus {
    case .notDetermined: return
    case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
    default: finish(nil)
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    finish(locations.last)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    finish(nil)
  }

  private func finish(_ location: CLLocation?) {
    let continuation = waiting
    waiting = nil
    continuation?.resume(returning: location)
  }
}

private let locationDenied = Phrase(
  "Location is off for PlantDiseases. You can turn it on in Settings.",
  "Доступ к местоположению выключен. Его можно включить в Настройках.")

// MARK: map

/// What the map shows for the visible area: heat cells far out, scans close in.
struct MapQuery: Equatable {
  var lat: Double
  var lon: Double
  var latDelta: Double
  var lonDelta: Double
  var disease: String?

  init(_ region: MKCoordinateRegion, disease: String?) {
    lat = region.center.latitude
    lon = region.center.longitude
    latDelta = region.span.latitudeDelta
    lonDelta = region.span.longitudeDelta
    self.disease = disease
  }

  var box: GeoBox { GeoBox(centerLat: lat, centerLon: lon, latDelta: latDelta, lonDelta: lonDelta) }
  var markers: Bool { MapClusters.showsMarkers(lonDelta: lonDelta) }
}

struct ScanCluster: Identifiable {
  let id: String
  let items: [CommunityScanItem]
  let coordinate: CLLocationCoordinate2D
}

struct HeatSquare: Identifiable {
  let id: Int
  let corners: [CLLocationCoordinate2D]
  let heat: Double
}

@MainActor
final class CommunityMapModel: ObservableObject {
  @Published private(set) var scans = [CommunityScanItem]()
  @Published private(set) var heat: CommunityHeatmap?
  @Published private(set) var markers = false
  @Published private(set) var truncated = false
  @Published private(set) var loading = false
  @Published private(set) var failed = false
  private var generation = 0

  func load(_ query: MapQuery) async {
    generation += 1
    let mine = generation
    loading = true
    defer { if mine == generation { loading = false } }
    do {
      if query.markers {
        let page: CommunityScans = try await API.fetch(
          CommunityAPI.map(query.box, disease: query.disease))
        guard mine == generation else { return }
        scans = page.items
        truncated = page.truncated ?? false
        heat = nil
      } else {
        let grid: CommunityHeatmap = try await API.fetch(
          CommunityAPI.heatmap(query.box, disease: query.disease))
        guard mine == generation else { return }
        heat = grid
        scans = []
        truncated = false
      }
      markers = query.markers
      failed = false
    } catch {
      if mine == generation && !CommunityFeedModel.cancelled(error) { failed = true }
    }
  }

  var empty: Bool { markers ? scans.isEmpty : (heat?.cells.isEmpty ?? true) }

  func clusters(_ query: MapQuery, size: CGSize) -> [ScanCluster] {
    let groups = MapClusters.group(
      scans, latDelta: query.latDelta, lonDelta: query.lonDelta,
      width: Double(size.width), height: Double(size.height))
    return groups.compactMap { group -> ScanCluster? in
      guard let first = group.first, let center = MapClusters.center(group) else { return nil }
      return ScanCluster(
        id: first.id + ".\(group.count)", items: group,
        coordinate: CLLocationCoordinate2D(latitude: center.lat, longitude: center.lon))
    }
  }

  var squares: [HeatSquare] {
    guard let heat else { return [] }
    let size = heat.cell_size_deg ?? 0.05
    return heat.cells.enumerated().map { index, cell in
      // The server sends each cell's south-west corner.
      let corners = [
        CLLocationCoordinate2D(latitude: cell.lat, longitude: cell.lon),
        CLLocationCoordinate2D(latitude: cell.lat, longitude: cell.lon + size),
        CLLocationCoordinate2D(latitude: cell.lat + size, longitude: cell.lon + size),
        CLLocationCoordinate2D(latitude: cell.lat + size, longitude: cell.lon),
      ]
      return HeatSquare(id: index, corners: corners, heat: MapClusters.heat(cell, max: heat.max_count))
    }
  }

  /// Counts a view of the scans a member opened; guests' views are not counted.
  func countViews(_ items: [CommunityScanItem]) {
    let ids = items.compactMap(\.scan_id)
    guard !ids.isEmpty, let request = try? CommunityAPI.view(ids) else { return }
    Task { _ = try? await API.send(request) }
  }
}

/// The scans people shared, on a map: a heat layer far out, photos close in.
struct CommunityMapView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @StateObject private var model = CommunityMapModel()
  @State private var locator = CoarseLocator()
  @State private var position = MapCameraPosition.region(
    MKCoordinateRegion(
      center: CLLocationCoordinate2D(latitude: 55.75, longitude: 37.62),
      span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 30)))
  @State private var query: MapQuery?
  @State private var disease: String?
  @State private var opened: [CommunityScanItem]?
  @State private var note: String?
  @State private var size = CGSize.zero

  var body: some View {
    GeometryReader { proxy in
      map
        .onAppear { size = proxy.size }
        .onChange(of: proxy.size) { _, new in size = new }
    }
    .ignoresSafeArea(edges: .bottom)
    .safeAreaInset(edge: .top) { hint }
    .overlay(alignment: .bottomTrailing) { locateButton }
    .navigationTitle(s.t("Community map", "Карта сообщества"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { ToolbarItem(placement: .topBarTrailing) { filterMenu } }
    .task(id: query) {
      guard let query, !s.demo else { return }
      try? await Task.sleep(for: .milliseconds(400))
      guard !Task.isCancelled else { return }
      await model.load(query)
    }
    .onChange(of: disease) { _, new in query?.disease = new }
    .sheet(item: Binding(get: { opened.map(ScanGroup.init) }, set: { opened = $0?.items })) {
      ScanGroupSheet(items: $0.items)
    }
    .alert(note ?? "", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) {
      Button("OK", role: .cancel) {}
    }
  }

  private var map: some View {
    let current = query
    return Map(position: $position) {
      if let current, model.markers {
        ForEach(model.clusters(current, size: size)) { cluster in
          Annotation("", coordinate: cluster.coordinate) {
            Button {
              opened = cluster.items
              if session.signedIn { model.countViews(cluster.items) }
            } label: {
              ScanPin(items: cluster.items)
            }
            .buttonStyle(.plain)
          }
        }
      } else {
        ForEach(model.squares) { square in
          MapPolygon(coordinates: square.corners)
            .foregroundStyle(heatColor(square.heat))
        }
      }
    }
    .mapStyle(.standard(pointsOfInterest: .excludingAll))
    .onMapCameraChange(frequency: .onEnd) { context in
      query = MapQuery(context.region, disease: disease)
    }
  }

  /// Green when sparse, through amber, to red when dense, as on Android.
  private func heatColor(_ heat: Double) -> Color {
    Color(red: heat, green: 0.78 * (1 - heat), blue: 0.16).opacity(0.35 + 0.47 * heat)
  }

  @ViewBuilder private var hint: some View {
    if let text = hintText {
      Text(s.t(text))
        .font(.subheadline.bold())
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassCapsule()
        .padding(.top, 8)
    }
  }

  private var hintText: Phrase? {
    guard query != nil, !model.loading else { return nil }
    if model.failed {
      return Phrase("Couldn't load the map. Try again.", "Не удалось загрузить карту. Повторите.")
    }
    if model.empty {
      return Phrase("No community scans in this area yet", "В этой области пока нет сканов сообщества")
    }
    if !model.markers {
      return Phrase("Zoom in to see individual scans", "Приблизьте, чтобы увидеть отдельные сканы")
    }
    if model.truncated {
      return Phrase(
        "Showing the latest scans - zoom in to see all",
        "Показаны последние сканы - приблизьте, чтобы увидеть все")
    }
    return nil
  }

  private var locateButton: some View {
    Button {
      Task { await locate() }
    } label: {
      Image(systemName: "location.fill")
        .font(.title3.bold())
        .frame(width: 52, height: 52)
    }
    .glassButton(prominent: true)
    .accessibilityLabel(s.t("Near me", "Рядом со мной"))
    .padding(20)
    .padding(.bottom, 24)
  }

  private var filterMenu: some View {
    Menu {
      Picker(s.t("Diagnosis", "Диагноз"), selection: $disease) {
        Text(s.t("All diagnoses", "Все диагнозы")).tag(String?.none)
        ForEach(mapDiseases, id: \.self) { key in
          Text(s.t(ForumLabels.condition(key))).tag(String?.some(key))
        }
      }
    } label: {
      Image(systemName: disease == nil
        ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
    }
    .accessibilityLabel(s.t("Filter", "Фильтр"))
  }

  private var mapDiseases: [String] {
    ForumLabels.diagnosisKeys.filter { $0 != "not_a_plant" && $0 != "other" }
  }

  private func locate() async {
    guard let here = await locator.locate() else {
      note = s.t(locationDenied)
      return
    }
    withAnimation {
      position = .region(
        MKCoordinateRegion(
          center: CLLocationCoordinate2D(latitude: here.lat, longitude: here.lon),
          span: MKCoordinateSpan(latitudeDelta: 0.15, longitudeDelta: 0.15)))
    }
  }
}

/// Shared scans only have their thumbnail public; scans without one open nothing.
enum ScanPhotos {
  static func urls(_ items: [CommunityScanItem]) -> [URL] {
    items.compactMap { CommunityAPI.thumbURL($0.thumb_path) }
  }

  static func index(of row: Int, in items: [CommunityScanItem]) -> PhotoIndex? {
    guard items.indices.contains(row), CommunityAPI.thumbURL(items[row].thumb_path) != nil
    else { return nil }
    return PhotoIndex(id: urls(Array(items.prefix(row))).count)
  }
}

struct ScanGroup: Identifiable {
  let items: [CommunityScanItem]
  var id: String { items.map(\.id).joined(separator: "|") }
}

/// A map pin: the scan's thumbnail, with a count when several scans share the spot.
struct ScanPin: View {
  let items: [CommunityScanItem]
  var side: CGFloat = 40
  var body: some View {
    ZStack(alignment: .topTrailing) {
      thumb
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white, lineWidth: 2))
        .shadow(radius: 2)
      if items.count > 1 {
        Text("\(items.count)")
          .font(.caption.bold())
          .foregroundStyle(Color.white)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Capsule().fill(leaf))
          .offset(x: 8, y: -8)
      }
    }
  }

  @ViewBuilder private var thumb: some View {
    if let url = CommunityAPI.thumbURL(items.first?.thumb_path) {
      AsyncImage(url: url) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        leaf.opacity(0.3)
      }
    } else {
      Image(systemName: "leaf.fill")
        .foregroundStyle(Color.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(leaf)
    }
  }
}

/// The scans behind one pin.
struct ScanGroupSheet: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let items: [CommunityScanItem]
  @State private var photo: PhotoIndex?

  var body: some View {
    NavigationStack {
      List {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          Button {
            photo = ScanPhotos.index(of: index, in: items)
          } label: {
            SharedScanRow(item: item)
          }
          .buttonStyle(.plain)
        }
      }
      .listStyle(.plain)
      .navigationTitle(
        items.count == 1
          ? s.t("Scan", "Скан") : s.t("\(items.count) scans here", "Сканов здесь: \(items.count)"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(s.t("Close", "Закрыть")) { dismiss() }
        }
      }
      .fullScreenCover(item: $photo) { index in
        CommunityPhotoViewer(urls: urls, start: index.id)
      }
    }
    .presentationDetents([.medium, .large])
  }

  private var urls: [URL] { ScanPhotos.urls(items) }
}

/// One shared scan: photo, diagnosis, area and age. Never an author.
struct SharedScanRow: View {
  @EnvironmentObject var s: Store
  let item: CommunityScanItem

  var body: some View {
    HStack(spacing: 12) {
      ScanPin(items: [item], side: 52)
      VStack(alignment: .leading, spacing: 4) {
        Text(s.t(ForumLabels.condition(item.disease)))
          .font(.headline)
        if let confidence = item.confidence {
          Text("PlantVision: \(Int((confidence * 100).rounded()))%")
            .font(.caption.bold())
        }
        Text(details)
          .font(.caption.bold())
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 4)
    .contentShape(Rectangle())
  }

  private var details: String {
    var parts = [String]()
    let place = ForumLabels.place(item, ru: s.locale == "ru")
    if !place.isEmpty { parts.append(place) }
    if let km = item.distance_km { parts.append(s.t("≈ \(Int(km.rounded())) km", "≈ \(Int(km.rounded())) км")) }
    let age = s.ago(item.created_at)
    if !age.isEmpty { parts.append(age) }
    if let views = item.view_count, views > 0 {
      parts.append(s.t("\(views) views", "Просмотров: \(views)"))
    }
    return parts.joined(separator: ", ")
  }
}

// MARK: nearby

@MainActor
final class NearbyScansModel: ObservableObject {
  @Published var scope = NearbyScope.worldwide
  @Published private(set) var items = [CommunityScanItem]()
  @Published private(set) var summary: CommunityRegionSummary?
  @Published private(set) var cursor: String?
  @Published private(set) var loading = false
  @Published private(set) var failed = false
  @Published private(set) var needsLocation = false
  var location: CoarseLocation?
  private var generation = 0

  func reload() async {
    generation += 1
    cursor = nil
    items = []
    summary = nil
    await page(generation)
  }

  func loadMore() async {
    guard !loading, cursor != nil else { return }
    await page(generation)
  }

  private func page(_ mine: Int) async {
    if scope.needsLocation && location == nil {
      needsLocation = true
      return
    }
    needsLocation = false
    loading = true
    defer { if mine == generation { loading = false } }
    do {
      let reply: CommunityScans = try await API.fetch(
        CommunityAPI.nearby(scope: scope, location: location, cursor: cursor))
      guard mine == generation else { return }
      if reply.location_required == true {
        needsLocation = true
        return
      }
      var seen = Set(items.map(\.id))
      items += reply.items.filter { seen.insert($0.id).inserted }
      if summary == nil { summary = reply.summary }
      cursor = reply.items.isEmpty ? nil : reply.next_cursor
      failed = false
    } catch {
      if mine == generation && !CommunityFeedModel.cancelled(error) { failed = true }
    }
  }
}

/// Recent scans near the person, in their country, or worldwide.
struct NearbyScansView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @StateObject private var model = NearbyScansModel()
  @State private var locator = CoarseLocator()
  @State private var photo: PhotoIndex?
  @State private var note: String?

  var body: some View {
    List {
      Section {
        Picker(s.t("Where", "Где"), selection: $model.scope) {
          Text(s.t("Near me", "Рядом")).tag(NearbyScope.nearby)
          Text(s.t("My country", "Моя страна")).tag(NearbyScope.country)
          Text(s.t("Worldwide", "Весь мир")).tag(NearbyScope.worldwide)
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)
        if let summary = model.summary { summaryRow(summary) }
      }
      ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
        Button {
          photo = ScanPhotos.index(of: index, in: model.items)
          if session.signedIn, let id = item.scan_id, let request = try? CommunityAPI.view([id]) {
            Task { _ = try? await API.send(request) }
          }
        } label: {
          SharedScanRow(item: item)
        }
        .buttonStyle(.plain)
        .onAppear {
          if index == model.items.count - 1 { Task { await model.loadMore() } }
        }
      }
      footer
    }
    .listStyle(.plain)
    .navigationTitle(s.t("Scans nearby", "Сканы рядом"))
    .refreshable { await model.reload() }
    .task(id: model.scope) {
      guard !s.demo else { return }
      if model.scope.needsLocation && model.location == nil {
        model.location = await locator.locate()
      }
      await model.reload()
    }
    .fullScreenCover(item: $photo) { index in
      CommunityPhotoViewer(urls: urls, start: index.id)
    }
    .alert(note ?? "", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) {
      Button("OK", role: .cancel) {}
    }
  }

  private var urls: [URL] { ScanPhotos.urls(model.items) }

  private func summaryRow(_ summary: CommunityRegionSummary) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      if let total = summary.total {
        Text(s.t("\(total) scans, \(summary.last_7d ?? 0) this week", "Сканов: \(total), за неделю: \(summary.last_7d ?? 0)"))
          .font(.subheadline.bold())
      }
      let top = (summary.top_diseases ?? []).prefix(3).compactMap { entry -> String? in
        guard let disease = entry.disease else { return nil }
        return s.t(ForumLabels.condition(disease)) + " (\(entry.count ?? 0))"
      }
      if !top.isEmpty {
        Text(top.joined(separator: ", ")).font(.caption.bold())
      }
    }
  }

  @ViewBuilder private var footer: some View {
    if model.loading {
      HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
    } else if model.needsLocation {
      StateNote(
        icon: "location.slash",
        text: s.t(
          "Location is needed for scans near you. Your position is rounded to about 1 km and never stored.",
          "Для сканов рядом нужно местоположение. Оно округляется примерно до 1 км и не сохраняется."),
        action: s.t("Allow location", "Разрешить"),
        run: { Task { await retryLocation() } })
      .listRowSeparator(.hidden)
    } else if model.failed {
      StateNote(
        icon: "wifi.exclamationmark", text: s.t(ForumRefusal.offline),
        action: s.t("Retry", "Повторить"), run: { Task { await model.reload() } })
      .listRowSeparator(.hidden)
    } else if model.items.isEmpty {
      StateNote(
        icon: "map", text: s.t("No community scans in this area yet", "В этой области пока нет сканов сообщества"),
        action: nil, run: nil)
      .listRowSeparator(.hidden)
    }
  }

  private func retryLocation() async {
    model.location = await locator.locate()
    if model.location == nil {
      note = s.t(locationDenied)
      return
    }
    await model.reload()
  }
}
