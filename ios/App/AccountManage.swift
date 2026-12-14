import PhotosUI
import SwiftUI

/// The member's account (Android `AccountActivity`): profile photo, nickname, sign-in
/// methods, devices, sign-out and deletion.
struct AccountManageView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  @State private var me: AccountMe?
  @State private var devices = [AccountDevice]()
  @State private var loadProblem: String?
  @State private var confirmLogout = false
  @State private var deleting = false

  var body: some View {
    Form {
      AccountPhotoSection()
      AccountNicknameSection(me: me) { await load() }
      if let me { AccountMethodsSection(providers: me.providers) }
      AccountDevicesSection(devices: devices) { await load() }
      if let loadProblem {
        Section { AccountProblemRow(text: loadProblem) }
      }
      Section {
        Button(s.t("Log out", "Выйти"), role: .destructive) { confirmLogout = true }
      }
      Section {
        Text(
          s.t(
            "Sign in again to confirm. Your account data will be queued for removal. Local scans, garden entries, and reminders stay on this device.",
            "Войдите снова для подтверждения. Данные аккаунта будут поставлены в очередь на удаление. Сканирования, сад и напоминания останутся на устройстве."
          ))
        Button(s.t("Delete account", "Удалить аккаунт"), role: .destructive) { deleting = true }
      }
    }
    .navigationTitle(s.t("Account", "Аккаунт"))
    .task { await load() }
    .refreshable { await load() }
    .confirmationDialog(
      s.t("Log out of this account?", "Выйти из аккаунта?"), isPresented: $confirmLogout,
      titleVisibility: .visible
    ) {
      Button(s.t("Log out", "Выйти"), role: .destructive) { logout() }
    }
    .sheet(isPresented: $deleting) {
      AccountDeleteSheet(providers: me?.providers ?? [])
    }
    .onChange(of: session.signedIn) { _, signedIn in
      if !signedIn { dismiss() }
    }
  }

  private func load() async {
    do {
      async let profile = session.me()
      async let list = session.devices()
      me = try await profile
      devices = try await list.sorted { $0.current && !$1.current }
      loadProblem = nil
    } catch {
      loadProblem = AccountMessage.of(AccountError.from(error)).text(ru: s.russian)
    }
    await session.loadEntitlements()
  }

  private func logout() {
    Task {
      do {
        try await session.logout()
      } catch {
        s.message = AccountMessage.of(AccountError.from(error)).text(ru: s.russian)
      }
    }
  }
}

/// The community profile photo: shown beside posts and answers. A new photo is re-encoded
/// on the phone (no location or other metadata) before it is sent.
private struct AccountPhotoSection: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @State private var item: PhotosPickerItem?
  @State private var busy = false

  var body: some View {
    Section {
      HStack(spacing: 16) {
        AccountAvatar(url: session.avatarURL, size: 72)
        VStack(alignment: .leading, spacing: 10) {
          PhotosPicker(
            s.t("Change profile picture", "Изменить фото профиля"), selection: $item,
            matching: .images
          )
          .glassButton()
          .disabled(busy)
          if session.avatarURL != nil {
            Button(s.t("Remove picture", "Удалить фото"), role: .destructive) { remove() }
              .disabled(busy)
          }
        }
        if busy { ProgressView() }
      }
      .buttonStyle(.borderless)
    } header: {
      Text(s.t("Profile picture", "Фото профиля"))
    } footer: {
      Text(s.t("Shown to everyone in Community.", "Видно всем в Сообществе.")).font(.caption)
    }
    .onChange(of: item) { _, picked in
      guard let picked else { return }
      upload(picked)
    }
  }

  private func upload(_ picked: PhotosPickerItem) {
    busy = true
    Task {
      defer {
        busy = false
        item = nil
      }
      do {
        guard let data = try await picked.loadTransferable(type: Data.self),
          let jpeg = AccountAvatarImage.prepare(data)
        else { throw APIError.invalid }
        try await session.uploadAvatar(jpeg)
      } catch APIError.server(let status, _) where status == 400 || status == 413 || status == 415 {
        s.message = s.t(
          "Couldn't use that picture. Try another image.",
          "Не удалось использовать фото. Выберите другое изображение.")
      } catch APIError.invalid {
        s.message = s.t(
          "Couldn't use that picture. Try another image.",
          "Не удалось использовать фото. Выберите другое изображение.")
      } catch {
        s.report(error)
      }
    }
  }

  private func remove() {
    busy = true
    Task {
      defer { busy = false }
      do {
        try await session.removeAvatar()
      } catch {
        s.report(error)
      }
    }
  }
}

enum AccountAvatarImage {
  /// Redraws the photo (orientation applied, every metadata field dropped) at most 1024
  /// pixels on a side, as a JPEG.
  static func prepare(_ data: Data) -> Data? {
    guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else {
      return nil
    }
    let scale = min(1, 1024 / max(image.size.width, image.size.height))
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    format.opaque = true
    let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    return drawn.jpegData(compressionQuality: 0.85)
  }
}

/// The public nickname, changeable once every 30 days. The answer carries a new token.
private struct AccountNicknameSection: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let me: AccountMe?
  let reload: () async -> Void
  @State private var nickname = ""
  @State private var busy = false
  @State private var problem: String?

  var body: some View {
    Section {
      TextField("", text: $nickname)
        .textContentType(.nickname)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.done)
        .onSubmit(save)
        .disabled(locked != nil || busy)
        .accessibilityLabel(s.t("Nickname", "Псевдоним"))
      if let problem { AccountProblemRow(text: problem) }
      Button(action: save) {
        HStack {
          Text(s.t("Save nickname", "Сохранить псевдоним"))
          if busy { ProgressView() }
        }
      }
      .disabled(busy || locked != nil || trimmed == session.member?.nickname || trimmed.isEmpty)
    } header: {
      Text(s.t("Nickname", "Псевдоним"))
    } footer: {
      Text(caption).font(.caption)
    }
    .onAppear { if nickname.isEmpty { nickname = session.member?.nickname ?? "" } }
    .onChange(of: session.member?.nickname) { _, value in nickname = value ?? nickname }
  }

  private var trimmed: String { nickname.trimmingCharacters(in: .whitespaces) }
  private var locked: Date? { me?.nicknameLockedUntil(now: Date()) }

  private var caption: String {
    guard let locked else {
      return s.t("Can be changed every 30 days", "Можно менять раз в 30 дней")
    }
    let date = locked.formatted(.dateTime.day().month().year().locale(Locale(identifier: s.locale)))
    return s.t("Available \(date), every 30 days", "Можно изменить \(date), раз в 30 дней")
  }

  private func save() {
    guard !busy, locked == nil else { return }
    if let issue = AccountPolicy.nicknameIssue(trimmed) {
      problem = issue.text(ru: s.russian)
      return
    }
    problem = nil
    busy = true
    Task {
      do {
        try await session.changeNickname(trimmed)
        await reload()
      } catch {
        problem = AccountMessage.of(AccountError.from(error), action: .profile).text(ru: s.russian)
      }
      busy = false
    }
  }
}

private struct AccountMethodsSection: View {
  @EnvironmentObject var s: Store
  let providers: [String]

  var body: some View {
    Section(s.t("Linked sign-in methods", "Связанные способы входа")) {
      ForEach(providers, id: \.self) { provider in
        Label(name(provider), systemImage: provider == "email" ? "envelope" : "person.badge.key")
      }
    }
  }

  private func name(_ provider: String) -> String {
    switch provider {
    case "email": return s.t("Email", "Почта")
    case "yandex": return s.t("Yandex ID", "Яндекс ID")
    case "vk": return "VK ID"
    default: return s.t("Sign-in provider", "Провайдер входа")
    }
  }
}

/// Every signed-in device, this one first; any other can be signed out from here.
private struct AccountDevicesSection: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  let devices: [AccountDevice]
  let reload: () async -> Void
  @State private var busy: String?

  var body: some View {
    Section(s.t("Devices", "Устройства")) {
      ForEach(devices) { device in
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text(title(device)).font(.body.bold())
            Text(lastActive(device)).font(.caption.bold())
          }
          Spacer()
          if !device.current {
            Button(s.t("Sign out", "Выйти")) { revoke(device) }
              .buttonStyle(.borderless)
              .tint(danger)
              .disabled(busy != nil)
          }
        }
        .swipeActions {
          if !device.current {
            Button(s.t("Sign out", "Выйти"), role: .destructive) { revoke(device) }
          }
        }
      }
    }
  }

  private func title(_ device: AccountDevice) -> String {
    if device.current { return s.t("This device", "Это устройство") }
    let label = device.device_label ?? ""
    // The account service labels every session "Android device", an iPhone's too, so the
    // generic label says nothing about the device.
    if label == "Android device" || label.isEmpty {
      return s.t("Another device", "Другое устройство")
    }
    return label
  }

  private func lastActive(_ device: AccountDevice) -> String {
    if device.current { return s.t("Active now", "Сейчас активно") }
    guard let date = device.lastUsed else { return s.t("Unknown", "Неизвестно") }
    let text = date.formatted(
      .dateTime.day().month().year().hour().minute().locale(Locale(identifier: s.locale)))
    return s.t("Last active \(text)", "Активность: \(text)")
  }

  private func revoke(_ device: AccountDevice) {
    busy = device.session_id
    Task {
      do {
        try await session.revokeDevice(device.session_id)
      } catch {
        s.message = AccountMessage.of(AccountError.from(error)).text(ru: s.russian)
      }
      await reload()
      busy = nil
    }
  }
}

/// Deletion: a fresh proof of identity (the password, scope `deletion`), a last
/// confirmation, then `DELETE /me`. The account is queued for removal on the server and
/// forgotten on this phone.
struct AccountDeleteSheet: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  let providers: [String]
  @State private var password = ""
  @State private var busy = false
  @State private var problem: AccountProblem?
  @State private var confirm = false
  @FocusState private var focus: AccountPolicy.Field?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text(
            s.t(
              "Sign in again to confirm. Your account data will be queued for removal. Local scans, garden entries, and reminders stay on this device.",
              "Войдите снова для подтверждения. Данные аккаунта будут поставлены в очередь на удаление. Сканирования, сад и напоминания останутся на устройстве."
            ))
          proof
          if let problem, problem.field == nil { AccountProblemRow(text: problem.text) }
        }
        .padding(Metrics.gap)
      }
      .navigationTitle(s.t("Delete account", "Удалить аккаунт"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(s.t("Cancel", "Отмена")) { dismiss() }
        }
      }
      .confirmationDialog(
        s.t("Delete this account?", "Удалить этот аккаунт?"), isPresented: $confirm,
        titleVisibility: .visible
      ) {
        Button(s.t("Delete account", "Удалить аккаунт"), role: .destructive) { delete() }
      }
    }
    .presentationDetents([.medium, .large])
    .onChange(of: session.signedIn) { _, signedIn in
      if !signedIn { dismiss() }
    }
  }

  @ViewBuilder private var proof: some View {
    if providers.contains("email") {
      Text(s.t("Confirm with your password", "Подтвердите паролем")).font(.headline)
      AccountField(
        title: s.t("Password", "Пароль"), text: $password, field: .password, focus: $focus,
        secure: true, content: .password, problem: problem,
        caption: s.t(
          "Enter your PlantDiseases password. It is sent only for this confirmation and is not saved by the app.",
          "Введите пароль PlantDiseases. Приложение отправит его только для этого подтверждения и не сохранит."))
      deleteButton
    } else {
      yandexProof
    }
  }

  @ViewBuilder private var yandexProof: some View {
    #if YANDEX_SIGN_IN
      if providers.contains("yandex") {
        deleteButton
      } else {
        otherDeviceNote
      }
    #else
      otherDeviceNote
    #endif
  }

  private var otherDeviceNote: some View {
    Text(
      s.t(
        "This account signs in with Yandex ID or VK ID, which this app cannot confirm yet. Delete it from the Android app, or add an email sign-in there first.",
        "Этот аккаунт входит через Яндекс ID или VK ID, а приложение пока не может их подтвердить. Удалите аккаунт в приложении для Android или сначала добавьте там вход по почте."
      ))
  }

  private var deleteButton: some View {
    Button(role: .destructive) {
      if providers.contains("email"), password.isEmpty {
        problem = AccountProblem(field: .password, text: AccountMessage.reauthPassword.text(ru: s.russian))
      } else {
        confirm = true
      }
    } label: {
      ZStack {
        Text(s.t("Reauthenticate and delete", "Войти снова и удалить")).opacity(busy ? 0 : 1)
        if busy { ProgressView() }
      }
      .frame(maxWidth: .infinity)
    }
    .glassButton(prominent: true)
    .tint(danger)
    .controlSize(.large)
    .disabled(busy)
  }

  private func delete() {
    busy = true
    problem = nil
    Task {
      do {
        let proof: String
        if providers.contains("email") {
          proof = try await session.reauthenticate(password: password)
        } else {
          #if YANDEX_SIGN_IN
            proof = try await session.reauthenticateWithYandex()
          #else
            throw AccountError.signedOut
          #endif
        }
        password = ""
        try await session.deleteAccount(reauth: proof)
      } catch {
        let message = AccountMessage.of(AccountError.from(error), action: .reauth)
        problem = AccountProblem(field: AccountProblem.field(for: message), text: message.text(ru: s.russian))
      }
      busy = false
    }
  }
}
