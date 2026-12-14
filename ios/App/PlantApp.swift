import SwiftUI
import UserNotifications

@MainActor
final class Store: ObservableObject {
  @Published var garden = Garden()
  @Published var tab = 0
  @Published var message: String?
  @Published var selected: Scan?
  @Published var busy = false
  @Published var frontier = false
  @Published var russian =
    UserDefaults.standard.object(forKey: "ru") as? Bool
    ?? (Locale.preferredLanguages.first?.hasPrefix("ru") == true)
  {
    didSet { if !demo { UserDefaults.standard.set(russian, forKey: "ru") } }
  }
  let root: URL
  let demo: Bool
  private var readable = true
  var locale: String { russian ? "ru" : "en" }
  func t(_ en: String, _ ru: String) -> String { russian ? ru : en }
  var manifest: URL { root.appendingPathComponent("garden.json") }

  init() {
    #if DEBUG
      demo = ProcessInfo.processInfo.arguments.contains("-UITest")
    #else
      demo = false
    #endif
    root = URL.applicationSupportDirectory.appendingPathComponent(demo ? "simulation" : "garden")
    do {
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      if demo { russian = false }
      if !demo && FileManager.default.fileExists(atPath: manifest.path) {
        garden = try JSONDecoder().decode(Garden.self, from: Data(contentsOf: manifest))
      }
    } catch {
      readable = false
      message = t(
        "Could not open the garden. The saved file is unchanged.",
        "Не удалось открыть сад. Файл сохранён без изменений.")
    }
  }

  @discardableResult func update(_ change: (inout Garden) -> Void) -> Bool {
    guard readable else {
      message = t("Garden unavailable", "Сад недоступен")
      return false
    }
    var copy = garden
    change(&copy)
    do {
      try JSONEncoder().encode(copy).write(
        to: manifest, options: [.atomic, .completeFileProtection])
      garden = copy
      return true
    } catch {
      message = t("Unable to save changes", "Не удалось сохранить изменения")
      return false
    }
  }

  func photo(_ scan: Scan) -> URL { root.appendingPathComponent(scan.filename) }
  func image(_ scan: Scan) -> UIImage? { UIImage(contentsOfFile: photo(scan).path) }

  func save(_ result: Diagnosis, jpeg: Data) throws {
    let scan = Scan(result: result)
    try jpeg.write(to: photo(scan), options: [.atomic, .completeFileProtection])
    guard update({ $0.scans.insert(scan, at: 0) }) else {
      try? FileManager.default.removeItem(at: photo(scan))
      return
    }
    selected = scan
  }

  func analyze(
    _ jpeg: Data, family: String = "gamma", local: Bool = false, allowFallback: Bool = true
  ) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let result: Diagnosis
      if local {
        result = try await Aqua.predict(jpeg)
      } else {
        do {
          let response: Diagnosis = try await API.fetch(
            API.photo(jpeg, locale: locale, family: family))
          result = try response.validated()
        } catch let error as URLError
          where allowFallback && family == "gamma"
          && [
            .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
          ].contains(error.code)
        {
          result = try await Aqua.predict(jpeg)
        }
      }
      try save(result, jpeg: jpeg)
    } catch { report(error) }
  }

  func report(_ error: Error) {
    switch error {
    case APIError.quota:
      message = t("Request limit reached. Try later.", "Лимит запросов исчерпан. Попробуйте позже.")
    case APIError.unavailable:
      message = t(
        "Model unavailable. Check your connection or download Aqua in Profile.",
        "Модель недоступна. Проверьте подключение или скачайте Aqua в профиле.")
    case APIError.signInRequired:
      message = t("Sign in to continue.", "Войдите, чтобы продолжить.")
    case APIError.invalid, is DecodingError:
      message = t(
        "Unreadable result. No diagnosis was saved.",
        "Не удалось прочитать результат. Диагноз не сохранён.")
    default:
      message = t(
        "Could not complete this request. Please try again.",
        "Не удалось выполнить запрос. Повторите попытку.")
    }
  }

  func refresh() async {
    if !demo, let caps: Capabilities = try? await API.fetch(API.request("capabilities")) {
      frontier = caps.frontier
    }
  }
}

@main
struct PlantApp: App {
  @StateObject private var s = Store()
  @StateObject private var session = Session()
  @AppStorage("introSeen") private var introSeen = false
  var body: some Scene {
    WindowGroup {
      Group {
        if !introSeen && !s.demo {
          Intro { introSeen = true }
        } else {
          TabView(selection: $s.tab) {
            Tab(s.t("Home", "Главная"), systemImage: "house", value: 0) {
              NavigationStack { Home() }
            }
            Tab(s.t("Community", "Сообщество"), systemImage: "person.2", value: 1) {
              NavigationStack { Community() }
            }
            Tab(s.t("Scan", "Сканер"), systemImage: "viewfinder", value: 2, role: scannerTabRole) {
              NavigationStack { ScannerView() }
            }
            Tab(s.t("Garden", "Сад"), systemImage: "leaf", value: 3) {
              NavigationStack { GardenView() }
            }
            Tab(s.t("Profile", "Профиль"), systemImage: "person.crop.circle", value: 4) {
              NavigationStack { Profile() }
            }
          }
          .tabBarShrinksOnScroll()
          .task { await s.refresh() }
          .sheet(item: $s.selected) { scan in
            NavigationStack { ResultView(scan: scan) }.signInGate()
          }
          .signInGate()
        }
      }
      .environmentObject(s)
      .environmentObject(session)
      .environment(\.locale, Locale(identifier: s.locale))
      .tint(leaf)
      .alert(
        "PlantDiseases",
        isPresented: Binding(get: { s.message != nil }, set: { if !$0 { s.message = nil } })
      ) {
        Button("OK") { s.message = nil }
      } message: {
        Text(s.message ?? "")
      }
    }
  }
}

struct Intro: View {
  @EnvironmentObject var s: Store
  let start: () -> Void
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Label("PlantDiseases", systemImage: "leaf.fill").foregroundStyle(
          Color(red: 0.74, green: 0.95, blue: 0.51)
        ).bold()
        Text(s.t("What’s wrong with my plant?", "Что с моим растением?")).font(.largeTitle.bold())
        Text(
          s.t(
            "Check what could be causing leaf spots and save the result to your garden.",
            "Узнайте возможную причину пятен по фото и сохраните результат в своём саду."))
        Image("leaf_spot.jpg").resizable().scaledToFit().frame(maxHeight: 240).clipShape(
          RoundedRectangle(cornerRadius: 22))
        Label(s.t("Example: leaf spot", "Пример: пятнистость листьев"), systemImage: "viewfinder")
        Text(
          s.t(
            "Online analysis sends the photo to the server. Training and public sharing are off.",
            "Для онлайн-анализа фото отправляется на сервер. Обучение и публикация отключены.")
        ).font(.callout)
        Link(
          s.t("Privacy policy", "Политика конфиденциальности"),
          destination: URL(string: "https://pdis.arbuz.lol/privacy.html")!
        ).foregroundStyle(.mint)
        Button(action: start) { Text(s.t("Continue", "Продолжить")).frame(maxWidth: .infinity) }
          .glassButton(prominent: true).controlSize(.large)
      }.padding(24)
    }.background(Color(red: 0.047, green: 0.11, blue: 0.078).ignoresSafeArea()).foregroundStyle(
      .white)
  }
}

extension Store {
  func scheduleWatering(_ id: UUID) {
    guard !demo else { return }
    let center = UNUserNotificationCenter.current()
    let key = "watering." + id.uuidString
    center.removePendingNotificationRequests(withIdentifiers: [key])
    guard garden.plants.first(where: { $0.id == id })?.wateringReminder == true else { return }
    Task {
      do {
        let allowed = try await center.requestAuthorization(options: [.alert, .sound])
        guard let plant = garden.plants.first(where: { $0.id == id }),
          let date = plant.reminderDate()
        else { return }
        guard allowed else { throw APIError.unavailable }
        let content = UNMutableNotificationContent()
        content.title = plant.name
        content.body = t("Check the soil before watering.", "Перед поливом проверьте почву.")
        content.sound = .default
        let parts = Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try await center.add(
          UNNotificationRequest(identifier: key, content: content, trigger: trigger))
      } catch {
        update { g in
          if let i = g.plants.firstIndex(where: { $0.id == id }) {
            g.plants[i].wateringReminder = false
          }
        }
        message = t(
          "Watering reminder unavailable. Check notification permissions in Settings.",
          "Напоминание не создано. Проверьте разрешение на уведомления в настройках.")
      }
    }
  }
}
