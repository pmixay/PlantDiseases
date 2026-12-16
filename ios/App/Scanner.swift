import SwiftUI
import UIKit

/// Where the scan tab is: the live camera, the crop editor over it, or the analysis screen.
enum ScannerStage {
  case camera
  case crop(UIImage)
  case analysis(Data, onPhone: Bool)
}

/// The scan tab, as Android's: the camera page (CameraFragment) with no title bar, then the
/// crop screen (CropActivity) and the analysis screen (AnalysisActivity) in its place, with
/// the tab bar hidden while they show. The model is chosen on its own (ModelSelector):
/// offline with Aqua installed the scan runs on the phone, otherwise on the server with Aqua
/// as the fallback when the connection drops. An accepted answer opens the result screen.
struct ScannerView: View {
  @EnvironmentObject var s: Store
  @ObservedObject private var network = ScannerConnectivity.shared
  @State private var stage: ScannerStage = .camera
  /// A new crop editor for every photo, so no crop carries over from the last one.
  @State private var round = 0

  private var onCamera: Bool {
    if case .camera = stage { return true }
    return false
  }

  var body: some View {
    ZStack {
      // The camera closes while the crop, analysis or result screen covers it.
      ScannerCameraScreen(active: onCamera && s.selected == nil) { image in
        round += 1
        stage = .crop(image)
      }
      #if DEBUG
        if s.demo && onCamera { demoButton }
      #endif
      cover
    }
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(onCamera ? .visible : .hidden, for: .tabBar)
  }

  @ViewBuilder private var cover: some View {
    switch stage {
    case .camera:
      EmptyView()
    case .crop(let image):
      CropEditor(
        image: image,
        done: { (data: Data) in
          let onPhone = ScannerModelChoice.runsOnPhone(
            online: network.online, aquaInstalled: s.aqua.installed)
          stage = .analysis(data, onPhone: onPhone)
        },
        cancel: { stage = .camera }
      )
      .id(round)
    case .analysis(let data, let onPhone):
      AnalysisView(jpeg: data, local: onPhone) { stage = .camera }
        .id(round)
    }
  }

  #if DEBUG
    /// Demo mode only (UI tests): saves a canned answer without camera or server.
    private var demoButton: some View {
      VStack {
        HStack {
          Spacer()
          Button("Example") { runDemo() }
            .glassButton()
            .accessibilityIdentifier("demoScan")
        }
        Spacer()
      }
      .padding(Space.lg)
    }

    private func runDemo() {
      guard let photo = UIImage(named: "leaf_spot.jpg"),
        let data = photo.jpegData(compressionQuality: 0.9)
      else { return }
      var example = Diagnosis(
        class_name: "leaf_spot", disease_name: "Leaf spot",
        disease_name_ru: "Пятнистость листьев", confidence: 0.93,
        treatment: ["Keep the foliage dry."], family: "gamma")
      let args = ProcessInfo.processInfo.arguments
      if args.contains("-healthy") {
        example = Diagnosis(class_name: "healthy", confidence: 0.91, is_healthy: true)
      } else if args.contains("-nonplant") {
        example = Diagnosis(class_name: "not_a_plant", abstained: true)
      } else if args.contains("-blur") {
        example = Diagnosis(warnings: ["blurry_image"])
      } else if args.contains("-ood") {
        example.warnings = ["nap_ood_gated"]
      } else if args.contains("-offline") {
        example.warnings = ["offline_aqua"]
        example.family = "aqua"
      } else if args.contains("-uncertain") {
        example.confidence = 0.42
        example.warnings = ["low_confidence"]
        s.frontier = args.contains("-frontier")
      }
      let image = args.contains("-healthy") ? UIImage(named: "healthy.jpg") : nil
      do {
        try s.save(example, jpeg: image?.jpegData(compressionQuality: 0.9) ?? data)
      } catch { s.report(error) }
    }
  #endif
}
