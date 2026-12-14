import SwiftUI

struct Profile: View {
  @EnvironmentObject var s: Store
  @State private var installed = Aqua.installed
  @State private var fetching = false
  var body: some View {
    Form {
      Section(s.t("Language", "Язык")) {
        Picker(s.t("Language", "Язык"), selection: $s.russian) {
          Text("English").tag(false)
          Text("Русский").tag(true)
        }.pickerStyle(.segmented)
      }
      Section("Aqua 2.7.5") {
        if installed {
          Label(s.t("Available offline", "Доступно офлайн"), systemImage: "checkmark.circle")
          Button(s.t("Remove model", "Удалить модель"), role: .destructive) {
            do {
              try FileManager.default.removeItem(at: Aqua.path)
              installed = false
            } catch { s.report(error) }
          }
        } else if fetching {
          ProgressView()
        } else {
          Button(s.t("Download offline model", "Скачать офлайн-модель")) {
            fetching = true
            Task {
              defer { fetching = false }
              do {
                try await Aqua.install()
                installed = true
              } catch { s.report(error) }
            }
          }
        }
      }
      Section {
        Link(
          s.t("Privacy policy", "Политика конфиденциальности"),
          destination: URL(string: "https://pdis.arbuz.lol/privacy.html")!)
        Text(
          s.t(
            "Guest • Photos and plants are stored on this device.",
            "Гость • Снимки и растения хранятся на устройстве."))
      }
    }.navigationTitle(s.t("Profile", "Профиль"))
  }
}
