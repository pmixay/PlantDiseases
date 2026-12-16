import PhotosUI
import SwiftUI
import UIKit

/// The camera page (fragment_camera.xml, CameraFragment), shared by the scan tab and species
/// identification as on Android: the live picture edge to edge, the rule-of-thirds guide
/// when it is turned on, the offline strip at the top, the zoom pill, and the gallery,
/// shutter and flash buttons floating over the picture as Liquid Glass. Without camera
/// access the page says so and offers "Allow Camera". A photo, taken or picked, goes to
/// `photo` for cropping.
struct ScannerCameraScreen: View {
  @EnvironmentObject var s: Store
  @StateObject private var camera = ScannerCamera()
  @ObservedObject private var network = ScannerConnectivity.shared
  /// Android reads this key (`grid_overlay_enabled`, off by default) for the thirds guide.
  @AppStorage("grid_overlay_enabled") private var grid = false
  @Environment(\.scenePhase) private var phase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Species identification: no on-device model, and the offline strip says a connection
  /// is needed.
  var identify: Bool = false
  /// False while the crop or analysis screen covers the camera: the camera is closed then.
  var active: Bool = true
  let photo: (UIImage) -> Void

  @State private var asked = false
  @State private var picking = false
  @State private var item: PhotosPickerItem?
  @State private var zoomText: String?
  @State private var zoomShown = 0
  @State private var flash = false
  @State private var busy = false
  @State private var lastTap = Date.distantPast
  @State private var toast: String?
  @State private var turn: Double = 0
  @State private var core: CGFloat = 0
  @State private var dip: CGFloat = 1

  var body: some View {
    ZStack {
      ScannerPreview(camera: camera, zoomed: showZoom).ignoresSafeArea()
      if grid && !needsPermission { ScannerGrid().ignoresSafeArea() }
      VStack(spacing: 0) {
        if !network.online { OfflineNotice(text: offlineText) }
        if needsPermission {
          permissionPage
        } else {
          Spacer(minLength: 0)
          zoomPill
        }
        controls
      }
      if flash {
        Color.white.opacity(0.7).ignoresSafeArea().allowsHitTesting(false)
          .transition(.opacity)
      }
    }
    .background(Color.black.ignoresSafeArea())
    .snackbar($toast)
    .photosPicker(isPresented: $picking, selection: $item, matching: .images)
    .onAppear { activate() }
    .onDisappear { camera.stop() }
    .onChange(of: active) { _, now in
      if now { activate() } else { camera.stop() }
    }
    .onChange(of: phase) { _, now in
      if now == .active { activate() } else { camera.stop() }
    }
    .onChange(of: camera.failed) { _, failed in
      if failed { toast = s.r("camera_error") }
    }
    .onChange(of: item) { _, picked in
      if let picked { load(picked) }
    }
  }

  // MARK: pieces

  private var needsPermission: Bool { !s.demo && camera.access == .denied }

  private var offlineText: String {
    if identify { return s.r("offline_notice_needs_connection") }
    return s.aqua.installed
      ? s.r("offline_notice_scan_on_device") : s.r("offline_notice_scan_unavailable")
  }

  /// The permission page: `ic_camera_permission` 80pt in `primary`, the line in 16 medium,
  /// and "Allow Camera", on the `surface` colour above the controls.
  private var permissionPage: some View {
    VStack(spacing: 0) {
      Icon("ic_camera_permission", size: 80).foregroundStyle(tone("primary"))
      Text(s.r("camera_permission_needed"))
        .appFont(size: TextSize.titleSmall, weight: .medium).foregroundStyle(ink)
        .multilineTextAlignment(.center)
        .padding(.top, Space.lg)
      Button {
        Task {
          await camera.requestAccess()
          activate()
        }
      } label: {
        Text(s.r("grant_permission"))
      }
      .appButton(.filled)
      .accessibilityIdentifier("grantCamera")
      .padding(.top, Space.lg)
    }
    .padding(.horizontal, Space.xl2)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(tone("surface"))
  }

  /// The zoom ratio while pinching, gone two seconds after the last change.
  @ViewBuilder private var zoomPill: some View {
    HStack {
      Spacer(minLength: 0)
      if let zoomText {
        PhotoChip(zoomText).transition(.opacity)
      }
    }
    .padding(.trailing, Space.lg).padding(.bottom, Space.lg)
    .animation(.easeOut(duration: 0.3), value: zoomText)
  }

  /// Gallery, shutter and flash in one row, the shutter in the middle; the flash keeps its
  /// place when the camera has none, so the shutter stays centred.
  private var controls: some View {
    GlassGroup(spacing: Space.lg) {
      HStack(spacing: 0) {
        Button(action: openGallery) {
          Icon("ic_gallery", size: 24).frame(width: 32, height: 32)
        }
        .glassButton()
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityLabel(Text(s.r("gallery")))
        .accessibilityIdentifier("library")
        Spacer(minLength: Space.lg)
        shutter
        Spacer(minLength: Space.lg)
        Button(action: toggleTorch) {
          Icon(camera.torchOn ? "ic_flash_on" : "ic_flash_off", size: 24)
            .frame(width: 32, height: 32)
        }
        .glassButton()
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .opacity(camera.hasTorch ? 1 : 0)
        .disabled(!camera.hasTorch)
        .accessibilityHidden(!camera.hasTorch)
        .accessibilityLabel(Text(s.r("flash")))
        .accessibilityIdentifier("flash")
      }
    }
    .padding(.horizontal, Space.xl2)
    .padding(.top, Space.xl)
    .padding(.bottom, Space.md)
  }

  /// The 72pt shutter in `primary` with Android's ring icon: on a tap the ring turns a
  /// quarter while its hole closes and reopens, and the button dips.
  private var shutter: some View {
    Button(action: shoot) {
      ZStack {
        Icon("ic_scan_shutter", size: 36)
        Circle().frame(width: 13, height: 13).scaleEffect(core)
      }
      .foregroundStyle(tone("on_primary"))
      .rotationEffect(.degrees(turn))
      .frame(width: 48, height: 48)
    }
    .glassButton(prominent: true)
    .buttonBorderShape(.circle)
    .controlSize(.large)
    .scaleEffect(dip)
    .disabled(busy)
    .accessibilityLabel(Text(s.r("take_photo")))
    .accessibilityIdentifier(identify ? "identify" : "camera")
  }

  // MARK: camera

  /// Opens the camera, asking for it the first time this page is shown. Demo mode has no
  /// camera and never asks.
  private func activate() {
    guard active, !s.demo, phase == .active else { return }
    camera.refreshAccess()
    if camera.access == .unknown && !asked {
      asked = true
      Task {
        await camera.requestAccess()
        camera.start()
      }
    } else {
      camera.start()
    }
    busy = false
  }

  private func showZoom(_ factor: CGFloat) {
    zoomText = ScannerModelChoice.zoomLabel(Double(factor))
    zoomShown += 1
    let shown = zoomShown
    Task {
      try? await Task.sleep(nanoseconds: 2_000_000_000)
      if shown == zoomShown { zoomText = nil }
    }
  }

  private func toggleTorch() {
    camera.setTorch(!camera.torchOn)
  }

  /// True, with the toast Android shows, when this photo has nowhere to go offline.
  private func refusedOffline() -> Bool {
    let online = network.online
    if online || (!identify && s.aqua.installed) { return false }
    toast = identify ? s.r("offline_action_unavailable") : s.r("offline_scan_needs_model")
    return true
  }

  private func shoot() {
    let now = Date()
    guard now.timeIntervalSince(lastTap) >= ScannerModelChoice.shutterDebounce else { return }
    lastTap = now
    if refusedOffline() || busy { return }
    guard !s.demo, camera.access == .granted else { return }
    busy = true
    playShutter()
    camera.capture { data in
      busy = false
      guard let data, let image = UIImage(data: data) else {
        toast = s.r("capture_error")
        return
      }
      photo(image)
    }
  }

  private func playShutter() {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    withAnimation(.easeOut(duration: 0.05)) { flash = true }
    Task {
      try? await Task.sleep(nanoseconds: 50_000_000)
      withAnimation(.easeIn(duration: 0.1)) { flash = false }
    }
    guard !reduceMotion else { return }
    withAnimation(.easeInOut(duration: 0.15)) {
      dip = 0.93
      core = 1
      turn += 90
    }
    Task {
      try? await Task.sleep(nanoseconds: 150_000_000)
      withAnimation(.easeOut(duration: 0.23)) {
        dip = 1
        core = 0
      }
    }
  }

  // MARK: gallery

  private func openGallery() {
    if refusedOffline() { return }
    picking = true
  }

  /// The picked photo goes to the cropper; one that cannot be read says so.
  private func load(_ picked: PhotosPickerItem) {
    Task {
      let data = try? await picked.loadTransferable(type: Data.self)
      item = nil
      if let data, let image = UIImage(data: data) {
        photo(image)
      } else {
        toast = s.r("image_load_error")
      }
    }
  }
}
