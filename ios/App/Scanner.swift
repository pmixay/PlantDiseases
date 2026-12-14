import PhotosUI
import SwiftUI

struct Camera: UIViewControllerRepresentable {
  let receive: (UIImage) -> Void
  func makeCoordinator() -> Delegate { Delegate(receive) }
  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.delegate = context.coordinator
    return picker
  }
  func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
  final class Delegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let receive: (UIImage) -> Void
    init(_ receive: @escaping (UIImage) -> Void) { self.receive = receive }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      picker.dismiss(animated: true)
    }
    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      if let image = info[.originalImage] as? UIImage { receive(image) }
      picker.dismiss(animated: true)
    }
  }
}

struct ScannerView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @State private var camera = false
  @State private var item: PhotosPickerItem?
  @State private var jpeg: Data?
  @State private var identified: SpeciesIdentification.Outcome?
  @State private var problem: ScanProblem?
  @State private var askBlurry = false
  @State private var identifying = false
  @State private var attempt: (() async -> Void)?

  /// Re-encodes the photo into a fresh buffer: no filename, GPS or EXIF leaves the phone.
  func prepare(_ image: UIImage) {
    let size = image.size
    let ratio = min(1, 1600 / max(size.width, size.height))
    let target = CGSize(width: max(1, size.width * ratio), height: max(1, size.height * ratio))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let clean = UIGraphicsImageRenderer(size: target, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
    identified = nil
    problem = nil
    jpeg = clean.jpegData(compressionQuality: 0.9)
  }

  var body: some View {
    ScrollView {
      VStack(spacing: Metrics.gap) {
        preview
        sources
        if let problem {
          ScanProblemCard(problem: problem, retry: attempt == nil ? nil : retryNow)
        }
        if jpeg != nil { species }
        #if DEBUG
          if s.demo { demoButton }
        #endif
      }.padding(.horizontal, Metrics.gap).padding(.top, 8)
    }
    .disabled(s.busy)
    .navigationTitle(s.t("Scan", "Сканер"))
    .navigationBarTitleDisplayMode(.large)
    .bottomBar { if let jpeg { analyzeBar(jpeg) } }
    .fullScreenCover(isPresented: $camera) {
      Camera(receive: prepare).ignoresSafeArea()
    }
    .confirmationDialog(
      ScanCopy.blurryTitle(s), isPresented: $askBlurry, titleVisibility: .visible
    ) {
      Button(ScanCopy.blurryContinue(s)) { if let jpeg { analyze(jpeg, checked: true) } }
      Button(ScanCopy.blurryRetake(s), role: .cancel) {}
    } message: {
      Text(ScanCopy.blurryBody(s))
    }
    .task(id: item) {
      guard let item else { return }
      jpeg = nil
      do {
        guard let data = try await item.loadTransferable(type: Data.self),
          let image = UIImage(data: data)
        else { throw APIError.invalid }
        if !Task.isCancelled { prepare(image) }
      } catch { if !Task.isCancelled { problem = session.problem(error) } }
    }
  }

  // MARK: pieces

  @ViewBuilder private var preview: some View {
    if let jpeg, let image = UIImage(data: jpeg) {
      Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 360)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous))
        .accessibilityLabel(s.t("Selected photo", "Выбранное фото"))
    } else {
      VStack(spacing: 14) {
        Image(systemName: "leaf.fill").font(.system(size: 64)).foregroundStyle(leaf)
        Text(ScanCopy.framingTitle(s)).font(.headline).multilineTextAlignment(.center)
        VStack(alignment: .leading, spacing: 6) {
          ForEach(ScanCopy.framingTips.indices, id: \.self) { i in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(leaf)
              Text(ScanCopy.framingTips[i](s))
            }
          }
        }
      }.padding(28).frame(maxWidth: .infinity, minHeight: 280)
        .background(soft, in: RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous))
    }
  }

  private var sources: some View {
    // Read here: the picker builds its label outside the main actor.
    let pick = s.t("Choose photo", "Выбрать фото")
    return GlassGroup(spacing: 12) {
      HStack(spacing: 12) {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
          Button {
            camera = true
          } label: {
            Label(s.t("Camera", "Камера"), systemImage: "camera").frame(maxWidth: .infinity)
          }.glassButton().accessibilityIdentifier("camera")
        }
        PhotosPicker(selection: $item, matching: .images) {
          Label(pick, systemImage: "photo").frame(maxWidth: .infinity)
        }.glassButton().accessibilityIdentifier("library")
      }.controlSize(.large)
    }
  }

  @ViewBuilder private var species: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(ScanCopy.identifyHint(s)).font(.caption.bold())
      Button {
        if let jpeg { identify(jpeg) }
      } label: {
        Label(s.t("Identify species", "Определить вид"), systemImage: "magnifyingglass")
          .frame(maxWidth: .infinity)
      }.glassButton().accessibilityIdentifier("identify")
      if identifying { ProgressView().frame(maxWidth: .infinity) }
      identification
    }.card()
  }

  @ViewBuilder private var identification: some View {
    switch identified {
    case .matches(let list)?:
      VStack(spacing: 8) {
        ForEach(list.prefix(5)) { match in
          NavigationLink {
            SpeciesDetail(name: match.scientific_name ?? match.title)
          } label: {
            HStack {
              VStack(alignment: .leading) {
                Text(match.title).font(.body.bold())
                if match.title != match.scientific_name, let latin = match.scientific_name {
                  Text(latin).italic()
                }
              }
              Spacer()
              Chip(text: "\(match.percent)%")
              Image(systemName: "chevron.right").foregroundStyle(leaf)
            }.frame(minHeight: 44)
          }.buttonStyle(.plain)
        }
      }
    case .notAPlant?:
      Text(ScanCopy.identifyNotPlant(s))
    case .none?:
      Text(s.t("No species found.", "Вид не определён."))
    case .unavailable?:
      Text(ScanCopy.identifyUnavailable(s))
    case .quota?:
      Text(MeteredRefusal.title(.identify)(s))
    case nil:
      EmptyView()
    }
  }

  private func analyzeBar(_ data: Data) -> some View {
    ActionBar {
      if Aqua.installed {
        Button {
          run { try await s.runScan(data, local: true) }
        } label: {
          Image(systemName: "iphone").frame(minWidth: 28, minHeight: 28)
        }.glassButton().accessibilityLabel(s.t("Analyze offline with Aqua", "Проверить офлайн в Aqua"))
      }
      Button {
        analyze(data, checked: false)
      } label: {
        HStack {
          if s.busy { ProgressView() }
          Text(s.busy ? ScanCopy.analyzing(s) : s.t("Analyze", "Анализировать"))
        }.frame(maxWidth: .infinity)
      }.glassButton(prominent: true).controlSize(.large).accessibilityIdentifier("analyze")
    }.disabled(s.busy)
  }

  // MARK: actions

  private func analyze(_ data: Data, checked: Bool) {
    if !checked, s.looksBlurry(data) {
      askBlurry = true
      return
    }
    run { try await s.runScan(data) }
  }

  /// Runs an analysis and shows a card with a retry when it fails.
  private func run(_ work: @escaping () async throws -> Void) {
    problem = nil
    attempt = { [work] in
      problem = nil
      do { try await work() } catch { problem = session.problem(error) }
    }
    Task { await attempt?() }
  }

  private func retryNow() { Task { await attempt?() } }

  private func identify(_ data: Data) {
    guard !s.demo, !identifying else { return }
    identifying = true
    identified = nil
    problem = nil
    Task {
      defer { identifying = false }
      do {
        let reply: SpeciesIdentification = try await API.fetch(
          ScanRequests.identify(data, locale: s.locale))
        identified = reply.outcome
      } catch {
        problem = session.problem(error, .identify)
        attempt = { identify(data) }
      }
    }
  }

  #if DEBUG
    private var demoButton: some View {
      Button("Example") {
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
      }.glassButton().accessibilityIdentifier("demoScan")
    }
  #endif
}
