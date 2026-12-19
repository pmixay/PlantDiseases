import CoreLocation
import MapKit
import Network
import SwiftUI

// The community scans map (Android's `CommunityMapActivity`, `activity_community_map`).
// Zoomed out it paints the k-anonymous density heat (`/community/heatmap`); zoomed in one
// pin per scan (`/community/map`), grouped where pins would overlap. A tap on a scan opens
// its photo, a tap on a group lists its scans. The map is members-only: opening it asks to
// join, declining closes it. Positions are the server's, rounded to about 1 km; the
// person's own position is asked only for "Near me" and rounded the same way.

// MARK: approximate location

/// Asks for the phone's position only when a person taps a location feature, rounds it to
/// about 1 km (two decimals, as Android's `RegionResolver`) and keeps nothing: every answer
/// is used once and dropped.
final class CoarseLocator: NSObject, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private var waiting: CheckedContinuation<CLLocation?, Never>?
  private var asking: CheckedContinuation<Bool, Never>?

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyReduced
  }

  /// Whether the person allowed location for this app.
  static var authorized: Bool {
    switch CLLocationManager().authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways: return true
    default: return false
    }
  }

  /// Shows the system prompt when the person has not answered yet. True when location is
  /// allowed.
  @MainActor
  func authorize() async -> Bool {
    switch manager.authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways: return true
    case .notDetermined:
      guard asking == nil else { return false }
      return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
        asking = continuation
        manager.requestWhenInUseAuthorization()
      }
    default: return false
    }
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
    let status = manager.authorizationStatus
    if status != .notDetermined, let asking {
      self.asking = nil
      asking.resume(returning: status == .authorizedWhenInUse || status == .authorizedAlways)
    }
    guard waiting != nil else { return }
    switch status {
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

// MARK: connection

/// Whether the phone has a network path, for the screens that need the server (Android's
/// `ConnectivityObserver`): the offline strip, and no request while offline.
@MainActor
final class CommunityMapNetwork: ObservableObject {
  static let shared = CommunityMapNetwork()
  @Published private(set) var online = true
  private let monitor = NWPathMonitor()

  init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let up = path.status == .satisfied
      Task { @MainActor in self?.online = up }
    }
    monitor.start(queue: DispatchQueue(label: "community.network"))
  }
}

// MARK: map

/// What the map shows for the visible area: heat cells far out, scans close in.
struct MapQuery: Equatable {
  var lat: Double
  var lon: Double
  var latDelta: Double
  var lonDelta: Double

  init(_ region: MKCoordinateRegion) {
    lat = region.center.latitude
    lon = region.center.longitude
    latDelta = region.span.latitudeDelta
    lonDelta = region.span.longitudeDelta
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

/// The hint over the map (`tv_map_hint`).
enum CommunityMapHint {
  case zoomIn, truncated, empty
}

@MainActor
final class CommunityMapModel: ObservableObject {
  @Published private(set) var scans = [CommunityScanItem]()
  @Published private(set) var heat: CommunityHeatmap?
  @Published private(set) var markers = false
  @Published private(set) var loading = false
  @Published private(set) var hint: CommunityMapHint?
  private var generation = 0

  func load(_ query: MapQuery) async {
    generation += 1
    let mine = generation
    loading = true
    defer { if mine == generation { loading = false } }
    if query.markers {
      let page: CommunityScans? = try? await API.fetch(CommunityAPI.map(query.box))
      guard mine == generation, !Task.isCancelled else { return }
      scans = page?.items ?? []
      heat = nil
      markers = true
      if page?.truncated == true {
        hint = .truncated
      } else {
        hint = scans.isEmpty ? .empty : nil
      }
    } else {
      let grid: CommunityHeatmap? = try? await API.fetch(CommunityAPI.heatmap(query.box))
      guard mine == generation, !Task.isCancelled else { return }
      heat = grid
      scans = []
      markers = false
      hint = (grid?.cells.isEmpty ?? true) ? .empty : .zoomIn
    }
  }

  func stop() { loading = false }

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
    let size = heat.cell_size_deg ?? 0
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
}

/// The scans people shared, on a map: a heat layer far out, photos close in.
struct CommunityMapView: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  @StateObject private var model = CommunityMapModel()
  @ObservedObject private var membership = ShareMembership.shared
  @ObservedObject private var network = CommunityMapNetwork.shared
  @State private var locator = CoarseLocator()
  /// Android opens on zoom 4 over (20, 0).
  @State private var position = MapCameraPosition.region(
    MKCoordinateRegion(
      center: CLLocationCoordinate2D(latitude: 20, longitude: 0),
      span: MKCoordinateSpan(latitudeDelta: 40, longitudeDelta: 36)))
  @State private var query: MapQuery?
  @State private var group: CommunityMapGroup?
  @State private var photo: ShareSimilarPhoto?
  @State private var size = CGSize.zero
  @State private var asking = false
  @State private var opened = false
  @State private var rules = false
  @State private var leaving = false
  @State private var note: String?

  var body: some View {
    GeometryReader { proxy in
      map
        .onAppear { size = proxy.size }
        .onChange(of: proxy.size) { _, new in size = new }
    }
    .ignoresSafeArea(edges: .bottom)
    .safeAreaInset(edge: .top, spacing: 0) {
      if !network.online { OfflineNotice() }
    }
    .overlay(alignment: .top) { hint }
    .overlay(alignment: .topTrailing) { progress }
    .floatingButton(
      icon: "ic_my_location", accessibilityLabel: s.r("community_map_near_me"),
      identifier: "mapNearMe"
    ) {
      Task { await nearMe() }
    }
    .pageTitle(s.r("community_map_title"))
    .toolbar { toolbar }
    .task(id: query) {
      guard let query, !s.demo else { return }
      try? await Task.sleep(nanoseconds: 400_000_000)
      guard !Task.isCancelled else { return }
      // Offline, every pan would queue a request that cannot succeed: the strip says why.
      guard network.online else {
        model.stop()
        return
      }
      await model.load(query)
    }
    .onChange(of: network.online) { _, online in
      if online, let current = query { Task { await model.load(current) } }
    }
    .onAppear(perform: open)
    .shareJoinDialog(asking: $asking) { joined in
      if joined { Task { await center() } } else { dismiss() }
    }
    .modifier(
      ShareSafetyDialogs(rules: $rules, leaving: $leaving, note: $note) {
        if !membership.sharing { dismiss() } else if let current = query {
          Task { await model.load(current) }
        }
      }
    )
    .sheet(item: $group) { group in
      CommunityMapGroupSheet(items: group.items)
    }
    .fullScreenCover(item: $photo) { item in
      CommunityPhotoViewer(urls: [item.url], start: 0)
    }
    .snackbar($note)
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button {
        rules = true
      } label: {
        Icon("ic_shield_check").foregroundStyle(tone("toolbar_title"))
      }
      .accessibilityLabel(Text(s.r("community_rules_action")))
      .accessibilityIdentifier("mapRules")
    }
    if membership.sharing {
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button(s.r("nearby_action_disable")) { leaving = true }
        } label: {
          Image(systemName: "ellipsis").foregroundStyle(tone("toolbar_title"))
        }
        .accessibilityIdentifier("mapMenu")
      }
    }
  }

  private var map: some View {
    let current = query
    return Map(position: $position) {
      if let current, model.markers {
        ForEach(model.clusters(current, size: size)) { cluster in
          Annotation("", coordinate: cluster.coordinate, anchor: .center) {
            Button {
              tap(cluster.items)
            } label: {
              CommunityMapPin(items: cluster.items)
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
      query = MapQuery(context.region)
    }
  }

  /// Android's `heatColor`: green when sparse, through amber, to red when dense, the
  /// alpha rising with density.
  private func heatColor(_ heat: Double) -> Color {
    let t = min(1, max(0, heat))
    return Color(red: t, green: 200 * (1 - t) / 255, blue: 40.0 / 255)
      .opacity((90 + 120 * t) / 255)
  }

  /// `tv_map_hint` on `bg_species_chip`: a chip over the map, so a glass capsule.
  @ViewBuilder private var hint: some View {
    if let text = hintText, !model.loading {
      Text(text)
        .appFont(.bodySmall).foregroundStyle(ink)
        .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
        .glassCapsule()
        .padding(.top, Space.md)
        .accessibilityIdentifier("mapHint")
    }
  }

  private var hintText: String? {
    switch model.hint {
    case .zoomIn: return s.r("community_map_zoom_in")
    case .truncated: return s.r("community_map_truncated")
    case .empty: return s.r("community_map_empty")
    case nil: return nil
    }
  }

  @ViewBuilder private var progress: some View {
    if model.loading {
      ProgressView().tint(tone("primary"))
        .frame(width: 36, height: 36)
        .padding(Space.md)
    }
  }

  private func open() {
    guard !opened else { return }
    opened = true
    membership.refresh()
    if membership.isMember {
      Task { await center() }
    } else {
      asking = true
    }
  }

  /// A lone scan opens its photo; a group lists its scans.
  private func tap(_ items: [CommunityScanItem]) {
    if items.count == 1 {
      guard let url = CommunityAPI.thumbURL(items[0].thumb_path) else { return }
      photo = ShareSimilarPhoto(url: url)
    } else {
      group = CommunityMapGroup(items: items)
    }
  }

  private func nearMe() async {
    guard await locator.authorize() else {
      note = s.r("community_join_needs_location")
      return
    }
    await center()
  }

  /// Centres on the coarse position at about Android's zoom 11, where single scans show.
  private func center() async {
    guard !s.demo, let here = await locator.locate() else { return }
    withAnimation {
      position = .region(
        MKCoordinateRegion(
          center: CLLocationCoordinate2D(latitude: here.lat, longitude: here.lon),
          span: MKCoordinateSpan(latitudeDelta: 0.25, longitudeDelta: 0.3)))
    }
  }
}

struct CommunityMapGroup: Identifiable {
  let items: [CommunityScanItem]
  var id: String { items.map(\.id).joined(separator: "|") }
}

/// A map pin, 40 across: a lone scan is its photo in a white ring (the disease icon in
/// `disease_red` until the photo loads); a group is its count in white on `primary`.
struct CommunityMapPin: View {
  let items: [CommunityScanItem]

  var body: some View {
    if items.count > 1 {
      ZStack {
        Circle().fill(tone("primary"))
        Circle().strokeBorder(Color.white, lineWidth: 2)
        Text(items.count > 99 ? "99+" : "\(items.count)")
          .font(.system(size: items.count > 99 ? 12 : 15, weight: .bold))
          .foregroundStyle(Color.white)
      }
      .frame(width: 40, height: 40)
      .accessibilityElement()
      .accessibilityLabel(Text("\(items.count)"))
    } else {
      single.frame(width: 40, height: 40)
    }
  }

  @ViewBuilder private var single: some View {
    if let url = CommunityAPI.thumbURL(items.first?.thumb_path) {
      AsyncImage(url: url) { phase in
        if let image = phase.image {
          image.resizable().scaledToFill()
            .frame(width: 36, height: 36)
            .clipShape(Circle())
            .padding(2)
            .background(Circle().fill(Color.white))
        } else {
          diseaseIcon
        }
      }
    } else {
      diseaseIcon
    }
  }

  private var diseaseIcon: some View {
    CommunityMapDiseaseIcon(disease: items.first?.disease)
      .foregroundStyle(tone("disease_red"))
  }
}

/// The guide icon of a diagnosis (`DiseaseCatalog.guideItemForClass`), tinted by the caller;
/// `ic_plant_placeholder` for a diagnosis the guide has no page for.
struct CommunityMapDiseaseIcon: View {
  let disease: String?

  var body: some View {
    switch disease {
    case "powdery_mildew": Icon("ic_disease_powdery_mildew", size: 40, tinted: true)
    case "leaf_spot": Icon("ic_disease_leaf_spot", size: 40, tinted: true)
    case "gray_mold_botrytis": Icon("ic_disease_botrytis", size: 40, tinted: true)
    case "viral_disease": Icon("ic_disease_viral", size: 40, tinted: true)
    case "pests", "mealybugs", "mealybug", "scale", "scale_insects": Icon("ic_pest", size: 40)
    default: Icon("ic_plant_placeholder", size: 40)
    }
  }
}

/// The scans behind one pin (Android's bottom sheet: the `Title` "N scans here" and the
/// `item_nearby_scan` rows). A row's photo opens full screen.
struct CommunityMapGroupSheet: View {
  @EnvironmentObject var s: Store
  let items: [CommunityScanItem]
  @State private var photo: ShareSimilarPhoto?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text(s.r("community_map_group_title", items.count))
          .appFont(.title).foregroundStyle(ink)
          .padding(.leading, Space.xl2).padding(.trailing, Space.md)
          .padding(.vertical, Space.xl2)
          .accessibilityAddTraits(.isHeader)
        LazyVStack(spacing: 0) {
          ForEach(items) { item in
            NearbyScanRow(item: item) {
              if let url = CommunityAPI.thumbURL(item.thumb_path) {
                photo = ShareSimilarPhoto(url: url)
              }
            }
          }
        }
        .padding(.bottom, Space.md)
      }
    }
    .background(tone("background").ignoresSafeArea())
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
    .fullScreenCover(item: $photo) { item in
      CommunityPhotoViewer(urls: [item.url], start: 0)
    }
  }
}

/// One shared scan (`item_nearby_scan`): the diagnosis, the place, the distance and time,
/// the views at the end, then the photo full width, 260 high. Never an author.
struct NearbyScanRow: View {
  @EnvironmentObject var s: Store
  let item: CommunityScanItem
  let open: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .center, spacing: Space.sm) {
        VStack(alignment: .leading, spacing: 0) {
          Text(s.t(ForumLabels.condition(item.disease)))
            .appFont(size: TextSize.bodySmall, weight: .medium).foregroundStyle(ink).lineLimit(1)
          let place = ForumLabels.place(item, ru: s.russian)
          if !place.isEmpty {
            Text(place).appFont(.caption).foregroundStyle(ink).lineLimit(1)
          }
          if !when.isEmpty {
            Text(when).appFont(.caption).foregroundStyle(ink).lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: Space.xs) {
          Icon("ic_eye", size: 18).foregroundStyle(mutedInk)
          Text("\(item.view_count ?? 0)").appFont(.bodySmall).foregroundStyle(ink)
        }
        .accessibilityElement(children: .combine)
      }
      Button(action: open) {
        ShareScanPhoto(url: CommunityAPI.thumbURL(item.thumb_path))
          .frame(maxWidth: .infinity)
          .frame(height: 260)
          .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      }
      .buttonStyle(.plain)
      .padding(.top, Space.sm)
      Rectangle().fill(tone("surface_variant")).frame(height: 1)
        .padding(.top, Space.md)
        .accessibilityHidden(true)
    }
    .padding(Space.md)
  }

  /// "≈ 3 km, 2 hr. ago": the distance (nearby scope only) and the time.
  private var when: String {
    var parts = [String]()
    if let km = ShareSimilar.kilometres(item.distance_km) {
      parts.append(s.r("community_distance_near", km))
    }
    let age = s.ago(item.created_at)
    if !age.isEmpty { parts.append(age) }
    return parts.joined(separator: ", ")
  }
}
