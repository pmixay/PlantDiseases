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
  @State private var camera = false
  @State private var item: PhotosPickerItem?
  @State private var jpeg: Data?
  @State private var matches = [Identification.Match]()

  func prepare(_ image: UIImage) {
    // A fresh buffer removes source filenames, GPS and EXIF.
    let size = image.size
    let ratio = min(1, 1600 / max(size.width, size.height))
    let target = CGSize(width: max(1, size.width * ratio), height: max(1, size.height * ratio))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let clean = UIGraphicsImageRenderer(size: target, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
    matches = []
    jpeg = clean.jpegData(compressionQuality: 0.9)
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 18) {
        if let jpeg, let image = UIImage(data: jpeg) {
          Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 350).clipShape(
            RoundedRectangle(cornerRadius: 22))
        } else {
          VStack(spacing: 16) {
            Image(systemName: "leaf.fill").font(.system(size: 68)).foregroundStyle(leaf)
            Text(
              s.t(
                "Fill the frame with one leaf in even light.",
                "Снимите один лист крупно при ровном освещении.")
            ).multilineTextAlignment(.center)
          }.padding(36).frame(maxWidth: .infinity, minHeight: 260).background(
            soft, in: RoundedRectangle(cornerRadius: 24))
        }
        HStack {
          if UIImagePickerController.isSourceTypeAvailable(.camera) {
            Button {
              camera = true
            } label: {
              Label(s.t("Camera", "Камера"), systemImage: "camera")
            }
          }
          let choose = s.t("Choose photo", "Выбрать фото")
          PhotosPicker(selection: $item, matching: .images) {
            Label(choose, systemImage: "photo")
          }
        }.buttonStyle(.bordered)
        if let jpeg { actions(jpeg) }
        if s.busy { ProgressView() }
        #if DEBUG
          if s.demo {
            Button("Example") {
              if let photo = UIImage(named: "leaf_spot.jpg"),
                let data = photo.jpegData(compressionQuality: 0.9)
              {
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
            }.accessibilityIdentifier("demoScan")
          }
        #endif
      }.padding().disabled(s.busy).controlSize(.large)
    }.navigationTitle(s.t("Scan", "Сканер"))
      .fullScreenCover(isPresented: $camera) { Camera(receive: prepare) }
      .task(id: item) {
        guard let item else { return }
        jpeg = nil
        do {
          guard let data = try await item.loadTransferable(type: Data.self),
            let image = UIImage(data: data)
          else { throw APIError.invalid }
          if !Task.isCancelled { prepare(image) }
        } catch { if !Task.isCancelled { s.report(error) } }
      }
  }

  @ViewBuilder func actions(_ data: Data) -> some View {
    Text(
      s.t(
        "Online checks send this photo to the server. Training is off.",
        "Онлайн-проверка отправит фото на сервер. Обучение отключено.")
    ).font(.footnote).foregroundStyle(.secondary)
    Button {
      Task { await s.analyze(data) }
    } label: {
      Text(s.t("Analyze", "Анализировать")).frame(maxWidth: .infinity)
    }.buttonStyle(.borderedProminent)
    Button(s.t("Identify species", "Определить вид")) {
      Task {
        s.busy = true
        defer { s.busy = false }
        do {
          let reply: Identification = try await API.fetch(
            API.photo(data, locale: s.locale, identify: true))
          guard reply.available else { throw APIError.unavailable }
          matches = reply.results ?? []
          if matches.isEmpty { s.message = s.t("No species found.", "Вид не определён.") }
        } catch { s.report(error) }
      }
    }
    ForEach(matches.indices, id: \.self) { i in
      let match = matches[i]
      LabeledContent(
        match.scientific_name ?? match.common_names?.first ?? "?",
        value: match.score.formatted(.percent.precision(.fractionLength(0))))
    }
    if Aqua.installed {
      Button(s.t("Analyze offline with Aqua", "Проверить офлайн в Aqua")) {
        Task { await s.analyze(data, local: true) }
      }
    }
  }
}
