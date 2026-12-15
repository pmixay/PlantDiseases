import SwiftUI

/// The notification centre's rows, kept on this phone (Android's `notifications` table).
/// The file is written with complete file protection; demo mode keeps it in memory only.
@MainActor
final class NotificationsCenter: ObservableObject {
  static let shared = NotificationsCenter()

  @Published private(set) var log = NotificationsLog()
  private let demo: Bool
  private let file = URL.applicationSupportDirectory.appendingPathComponent("notifications.json")

  init() {
    #if DEBUG
      demo = ProcessInfo.processInfo.arguments.contains("-UITest")
    #else
      demo = false
    #endif
    if !demo, let data = try? Data(contentsOf: file),
      let saved = try? JSONDecoder().decode(NotificationsLog.self, from: data)
    {
      log = saved
    }
  }

  var unread: Int { log.unreadCount }

  /// Records what is new: care reminders of the garden that came due and, for a member,
  /// Community answers and moderators' decisions the server reports.
  func sync(_ s: Store, signedIn: Bool) async {
    let now = Date()
    for event in NotificationsPlan.reminderEvents(s.garden, now: now, russian: s.russian) {
      record(event, s, read: false)
    }
    if !demo && signedIn {
      let activity: ForumActivity? = try? await API.fetch(CommunityAPI.activity(since: 0))
      let notices: ModNotices? = try? await API.fetch(CommunityAPI.notices())
      if activity != nil || notices != nil {
        let watermark = log.forumWatermark
        let events = NotificationsPlan.forumEvents(
          activity: activity?.items ?? [], decisions: notices?.items ?? [], watermark: watermark)
        let seconds = Int(now.timeIntervalSince1970)
        for event in events {
          let read = NotificationsPlan.arrivesRead(createdAt: event.createdAt, watermark: watermark, now: seconds)
          record(event, s, read: read)
        }
        if let newest = events.map(\.createdAt).max() { log.forumWatermark = max(watermark, newest) }
      }
    }
    save()
  }

  private func record(_ event: NotificationsPlan.Event, _ s: Store, read: Bool) {
    let created = Date(timeIntervalSince1970: TimeInterval(event.createdAt))
    log.insert(
      NotificationEntry(
        id: event.id, type: event.type, title: Self.text(event.title, s), body: Self.text(event.body, s),
        deeplink: event.deeplink, createdAt: created, readAt: read ? created : nil))
  }

  /// A planned text in the app's language.
  static func text(_ text: NotificationsPlan.Text, _ s: Store) -> String {
    let values: [Any] = text.arguments.map { argument -> Any in
      switch argument {
      case .text(let value): return value
      case .resource(let name): return AndroidStrings.bundled?.text(name, russian: s.russian) ?? name
      }
    }
    if text.name.isEmpty { return values.first.map { "\($0)" } ?? "" }
    return AndroidStrings.bundled?.text(text.name, russian: s.russian, values) ?? text.name
  }

  func markRead(_ id: String) { change { $0.markRead(id) } }
  func markAllRead() { change { $0.markAllRead() } }
  func delete(_ id: String) { change { $0.delete(id) } }
  func clear() { change { $0.clear() } }

  private func change(_ edit: (inout NotificationsLog) -> Void) {
    edit(&log)
    save()
  }

  private func save() {
    guard !demo, let data = try? JSONEncoder().encode(log) else { return }
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: file, options: [.atomic, .completeFileProtection])
  }
}

/// The notification centre (`activity_notifications.xml`): unread rows under "New", the
/// rest under "Earlier", swipe to dismiss one, the menu marks all read or clears the list.
/// A tap marks a row read and opens its post, the moderators' decisions or the plant.
struct NotificationsView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var session: Session
  @Environment(\.dismiss) private var dismiss
  @ObservedObject private var center = NotificationsCenter.shared
  @State private var clearing = false
  @State private var target: NotificationsPlan.Target?

  init() {}

  var body: some View {
    let sections = center.log.sections
    Group {
      if sections.unread.isEmpty && sections.read.isEmpty {
        empty
      } else {
        List {
          section(s.r("notifications_section_new"), sections.unread)
          section(s.r("notifications_section_earlier"), sections.read)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
      }
    }
    .pageTitle(s.r("notifications_title"))
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button(s.r("notifications_mark_all_read")) { center.markAllRead() }
          Button(s.r("notifications_clear_all"), role: .destructive) { clearing = true }
        } label: {
          Image(systemName: "ellipsis").foregroundStyle(ink)
        }
        .accessibilityIdentifier("notificationsMenu")
      }
    }
    .alert(s.r("notifications_clear_confirm_title"), isPresented: $clearing) {
      Button(s.r("cancel"), role: .cancel) {}
      Button(s.r("notifications_clear_all"), role: .destructive) { center.clear() }
    } message: {
      Text(s.r("notifications_clear_confirm_body"))
    }
    .navigationDestination(
      isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } })
    ) {
      NotificationsDestination(target: target)
    }
    .forumDestinations()
    .task { await center.sync(s, signedIn: session.signedIn) }
    .refreshable { await center.sync(s, signedIn: session.signedIn) }
  }

  private var empty: some View {
    VStack(spacing: Space.lg) {
      Icon("ic_bell", size: 64).foregroundStyle(mutedInk)
      Text(s.r("notifications_empty"))
        .appFont(.body).foregroundStyle(ink).multilineTextAlignment(.center)
    }
    .padding(.horizontal, Space.xl2)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityIdentifier("notificationsEmpty")
  }

  @ViewBuilder
  private func section(_ title: String, _ rows: [NotificationEntry]) -> some View {
    if !rows.isEmpty {
      Section {
        ForEach(rows) { entry in
          NotificationsRow(entry: entry) { open(entry) }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .trailing) {
              Button(role: .destructive) {
                center.delete(entry.id)
              } label: {
                Text(s.r("delete"))
              }
            }
            .swipeActions(edge: .leading) {
              Button(role: .destructive) {
                center.delete(entry.id)
              } label: {
                Text(s.r("delete"))
              }
            }
        }
      } header: {
        Text(title.uppercased()).tracking(0.72)
          .appFont(size: TextSize.caption, weight: .medium).foregroundStyle(ink)
          .padding(.top, Space.lg).padding(.bottom, Space.xs)
          .frame(maxWidth: .infinity, alignment: .leading)
          .listRowInsets(EdgeInsets(top: 0, leading: Space.lg, bottom: 0, trailing: Space.lg))
      }
      .listSectionSeparator(.hidden)
    }
  }

  private func open(_ entry: NotificationEntry) {
    center.markRead(entry.id)
    if let found = NotificationsPlan.target(entry.deeplink) {
      if case .plant(let id) = found, s.garden.plant(id) == nil {
        s.tab = 0
        dismiss()
        return
      }
      target = found
    } else {
      s.tab = 0
      dismiss()
    }
  }
}

/// One row (`item_notification.xml`): the type icon on its tinted disc, the title and the
/// relative time, the body, and a red dot while unread.
struct NotificationsRow: View {
  @EnvironmentObject var s: Store
  let entry: NotificationEntry
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: Space.md) {
        Icon(style.icon, size: 22)
          .foregroundStyle(style.ink)
          .frame(width: 40, height: 40)
          .background(style.fill, in: Circle())
        VStack(alignment: .leading, spacing: Space.xxs) {
          HStack(spacing: Space.sm) {
            Text(entry.title).appFont(.bodyMedium).foregroundStyle(ink).lineLimit(1)
              .frame(maxWidth: .infinity, alignment: .leading)
            Text(age).appFont(.caption).foregroundStyle(ink)
          }
          if !entry.body.isEmpty {
            Text(entry.body).appFont(.bodySmall).foregroundStyle(ink).lineLimit(2)
          }
        }
        if entry.unread {
          Circle().fill(tone("disease_red")).frame(width: 8, height: 8)
            .padding(.leading, Space.xs)
            .accessibilityHidden(true)
        }
      }
      .padding(.horizontal, Space.lg).padding(.vertical, Space.md)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(entry.unread ? .isSelected : [])
  }

  /// Android's abbreviated relative time ("5 min ago").
  private var age: String {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .abbreviated
    formatter.locale = Locale(identifier: s.locale)
    return formatter.localizedString(for: entry.createdAt, relativeTo: Date())
  }

  /// `NotificationsAdapter.Style`.
  private var style: (icon: String, ink: Color, fill: Color) {
    switch entry.type {
    case NotificationsPlan.typeAnswer: return ("ic_comment", tone("warning_amber"), tone("warning_amber_bg"))
    case NotificationsPlan.typeAccepted: return ("ic_check", tone("primary"), tone("primary_light"))
    case NotificationsPlan.typeDecision: return ("ic_flag", tone("disease_red"), tone("disease_red_bg"))
    case "community": return ("ic_community", tone("primary"), tone("primary_light"))
    case NotificationsPlan.typeReminder: return ("ic_watering", tone("neutral_blue"), tone("neutral_blue_bg"))
    case "garden": return ("ic_garden", tone("primary"), tone("primary_light"))
    default: return ("ic_bell", tone("on_surface_secondary"), tone("surface_container"))
    }
  }
}

/// Where a notification leads (`NotificationRouter`).
struct NotificationsDestination: View {
  let target: NotificationsPlan.Target?

  var body: some View {
    switch target {
    case .post(let id, _):
      ForumRouteView(route: .post(id))
    case .decisions:
      ForumRouteView(route: .notices)
    case .plant(let id):
      PlantDetail(plantID: id)
    case nil:
      EmptyView()
    }
  }
}
