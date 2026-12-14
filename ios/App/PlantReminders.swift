import SwiftUI
import UserNotifications

// Notifications beyond the watering one that `PlantApp.swift` schedules: feeding at 9:00 and
// the plant's own reminders. Nothing is scheduled in demo mode, and a plant that is gone
// leaves no request behind.

extension Store {
  /// Reschedules every notification of a plant: watering, feeding and custom reminders.
  /// Call it after anything that changes a plant's care, and after deleting it.
  func scheduleCare(_ id: UUID) {
    scheduleWatering(id)
    scheduleExtras(id)
  }

  private func scheduleExtras(_ id: UUID) {
    guard !demo else { return }
    let center = UNUserNotificationCenter.current()
    let prefix = Plant.noticePrefix(id)
    let notices = garden.plant(id)?.careNotices(russian: russian) ?? []
    Task {
      let pending = await center.pendingNotificationRequests()
      center.removePendingNotificationRequests(
        withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
      guard !notices.isEmpty else { return }
      do {
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
          throw APIError.unavailable
        }
        for notice in notices {
          let content = UNMutableNotificationContent()
          content.title = notice.title
          content.body = notice.body
          content.sound = .default
          let parts = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: notice.date)
          let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
          try await center.add(
            UNNotificationRequest(identifier: notice.id, content: content, trigger: trigger))
        }
      } catch {
        update { g in
          guard let i = g.plants.firstIndex(where: { $0.id == id }) else { return }
          g.plants[i].feedingReminder = false
          for j in (g.plants[i].reminders ?? []).indices { g.plants[i].reminders?[j].notify = false }
        }
        message = t(
          "Reminders unavailable. Check notification permissions in Settings.",
          "Напоминания не созданы. Проверьте разрешение на уведомления в настройках.")
      }
    }
  }
}

/// The plant's own reminders inside the editor form: a list, swipe to delete, a sheet to edit.
struct PlantRemindersSection: View {
  @EnvironmentObject var s: Store
  @Binding var plant: Plant
  @State private var editing: CareReminder?

  var body: some View {
    Section(s.t("Other care", "Другой уход")) {
      ForEach(plant.reminders ?? []) { item in
        Button {
          editing = item
        } label: {
          Label {
            VStack(alignment: .leading, spacing: 2) {
              Text(item.title(russian: s.russian)).foregroundStyle(.primary)
              Text(summary(item)).font(.caption.bold()).foregroundStyle(.primary)
            }
          } icon: {
            Image(systemName: item.symbol).foregroundStyle(leaf)
          }
        }
      }.onDelete { plant.reminders?.remove(atOffsets: $0) }
      Button {
        editing = CareReminder(type: ReminderPresets.check, interval: 7, anchor: Date())
      } label: {
        Label(s.t("Add reminder", "Добавить напоминание"), systemImage: "plus")
      }
    }
    .sheet(item: $editing) { item in
      NavigationStack {
        ReminderEditor(reminder: item) { saved in
          var list = plant.reminders ?? []
          if let i = list.firstIndex(where: { $0.id == saved.id }) {
            list[i] = saved
          } else {
            list.append(saved)
          }
          plant.reminders = list
        }
      }
    }
  }

  func summary(_ item: CareReminder) -> String {
    let time = String(format: "%d:%02d", item.hour, item.minute)
    let off = item.enabled ? "" : ", " + s.t("off", "выключено")
    return CareText.every(item.interval, russian: s.russian) + ", " + time + off
  }
}

struct ReminderEditor: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var reminder: CareReminder
  let save: (CareReminder) -> Void

  init(reminder: CareReminder, save: @escaping (CareReminder) -> Void) {
    _reminder = State(initialValue: reminder)
    self.save = save
  }

  var time: Binding<Date> {
    Binding(
      get: {
        Calendar.current.date(
          bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: Date()) ?? Date()
      },
      set: {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
        reminder.hour = parts.hour ?? 9
        reminder.minute = parts.minute ?? 0
      })
  }

  var body: some View {
    Form {
      Section {
        Picker(s.t("Type", "Тип"), selection: $reminder.type) {
          ForEach(ReminderPresets.addable, id: \.key) { preset in
            Label(preset.label(ru: s.russian), systemImage: preset.symbol).tag(preset.key)
          }
        }
        TextField(
          s.t("Name (optional)", "Название (необязательно)"),
          text: Binding(get: { reminder.label ?? "" }, set: { reminder.label = $0 }))
        TextField(
          s.t("Note", "Заметка"),
          text: Binding(get: { reminder.note ?? "" }, set: { reminder.note = $0 }), axis: .vertical)
      }
      Section {
        Stepper(
          CareText.every(reminder.interval, russian: s.russian), value: $reminder.interval,
          in: 1...90)
        DatePicker(s.t("Time", "Время"), selection: time, displayedComponents: .hourAndMinute)
        Toggle(s.t("Active", "Включено"), isOn: $reminder.enabled)
        Toggle(s.t("Notify me", "Присылать уведомление"), isOn: $reminder.notify)
      }
    }
    .navigationTitle(s.t("Reminder", "Напоминание")).navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button(s.t("Cancel", "Отмена")) { dismiss() }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button(s.t("Done", "Готово")) {
          save(reminder)
          dismiss()
        }
      }
    }
  }
}
