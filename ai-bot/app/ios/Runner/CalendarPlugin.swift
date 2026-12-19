import EventKit
import Flutter
import Foundation

/// iPhone のカレンダー予定（読み取り専用）とリマインダー（読み書き）を扱う EventKit プラグイン。
///
/// プライバシー保護のため、参加者のメールアドレスや長文メモは返さず、
/// 必要最小限のフィールドのみ返す。
final class CalendarPlugin: NSObject, FlutterPlugin {
  private let eventStore = EKEventStore()
  private let queryQueue = DispatchQueue(label: "ai_bot.calendar.queue")

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = CalendarPlugin()
    let channel = FlutterMethodChannel(
      name: "ai_bot/calendar",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getEvents":
      handleGetEvents(call, result: result)
    case "getReminders":
      handleGetReminders(call, result: result)
    case "addReminder":
      handleAddReminder(call, result: result)
    case "completeReminder":
      handleCompleteReminder(call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleGetEvents(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let startMs = (args?["startMs"] as? NSNumber)?.doubleValue
    let endMs = (args?["endMs"] as? NSNumber)?.doubleValue
    let rawMax = (args?["maxEvents"] as? NSNumber)?.intValue ?? 20
    let maxEvents = max(1, min(rawMax, 30))

    let calendar = Calendar.current
    let now = Date()
    let defaultStart = calendar.startOfDay(for: now)
    let defaultEnd =
      calendar.date(byAdding: .day, value: 2, to: defaultStart)
      ?? now.addingTimeInterval(48 * 3600)
    let startDate = startMs.map { Date(timeIntervalSince1970: $0 / 1000.0) } ?? defaultStart
    let endDate = endMs.map { Date(timeIntervalSince1970: $0 / 1000.0) } ?? defaultEnd
    guard endDate > startDate else {
      result(["authorized": true, "events": [[String: Any]](), "error": "invalid_range"])
      return
    }
    let maxSpan: TimeInterval = 31 * 24 * 3600
    let clampedEnd =
      endDate.timeIntervalSince(startDate) > maxSpan
      ? startDate.addingTimeInterval(maxSpan)
      : endDate

    ensureEventAccess(result: result) { [weak self] in
      self?.fetchEvents(
        startDate: startDate,
        endDate: clampedEnd,
        maxEvents: maxEvents,
        result: result
      )
    }
  }

  private func handleGetReminders(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let includeCompleted = args?["includeCompleted"] as? Bool ?? false
    let rawMax = (args?["maxItems"] as? NSNumber)?.intValue ?? 20
    let maxItems = max(1, min(rawMax, 30))

    ensureReminderAccess(result: result) { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async {
          result(["authorized": false, "status": "unavailable", "reminders": [[String: Any]]()])
        }
        return
      }
      let predicate =
        includeCompleted
        ? self.eventStore.predicateForReminders(in: nil)
        : self.eventStore.predicateForIncompleteReminders(
          withDueDateStarting: nil,
          ending: nil,
          calendars: nil
        )
      self.eventStore.fetchReminders(matching: predicate) { fetched in
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let items = (fetched ?? [])
          .sorted { lhs, rhs in
            let lDue = lhs.dueDateComponents?.date ?? .distantFuture
            let rDue = rhs.dueDateComponents?.date ?? .distantFuture
            if lDue != rDue {
              return lDue < rDue
            }
            return (lhs.title ?? "") < (rhs.title ?? "")
          }
          .prefix(maxItems)
        let payload: [[String: Any]] = items.map { r in
          var dict: [String: Any] = [
            "id": r.calendarItemIdentifier,
            "title": String((r.title ?? "無題のリマインダー").prefix(80)),
            "completed": r.isCompleted,
            "listTitle": String((r.calendar?.title ?? "").prefix(40)),
          ]
          if let dueDate = r.dueDateComponents?.date {
            dict["dueIso"] = iso.string(from: dueDate)
          }
          return dict
        }
        DispatchQueue.main.async {
          result([
            "authorized": true,
            "reminders": payload,
          ])
        }
      }
    }
  }

  private func handleAddReminder(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let title = (args?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !title.isEmpty else {
      result(["authorized": true, "added": false, "error": "empty_title"])
      return
    }
    let dueMs = (args?["dueMs"] as? NSNumber)?.doubleValue
    let listTitle = (args?["listTitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    ensureReminderAccess(result: result) { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async {
          result(["authorized": false, "added": false, "status": "unavailable"])
        }
        return
      }
      self.queryQueue.async {
        let reminder = EKReminder(eventStore: self.eventStore)
        reminder.title = String(title.prefix(80))
        if !listTitle.isEmpty,
          let matched = self.eventStore.calendars(for: .reminder).first(where: {
            $0.title == listTitle
          })
        {
          reminder.calendar = matched
        } else {
          reminder.calendar = self.eventStore.defaultCalendarForNewReminders()
        }
        if let dueMs {
          let dueDate = Date(timeIntervalSince1970: dueMs / 1000.0)
          reminder.dueDateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: dueDate
          )
        }
        do {
          try self.eventStore.save(reminder, commit: true)
          let id = reminder.calendarItemIdentifier
          let savedList = reminder.calendar?.title ?? ""
          DispatchQueue.main.async {
            result([
              "authorized": true,
              "added": true,
              "id": id,
              "title": reminder.title ?? title,
              "listTitle": savedList,
            ])
          }
        } catch {
          DispatchQueue.main.async {
            result([
              "authorized": true,
              "added": false,
              "error": "save_failed",
            ])
          }
        }
      }
    }
  }

  private func handleCompleteReminder(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let id = (args?["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let titleMatch = (args?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !id.isEmpty || !titleMatch.isEmpty else {
      result(["authorized": true, "completed": false, "error": "missing_target"])
      return
    }

    ensureReminderAccess(result: result) { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async {
          result(["authorized": false, "completed": false, "status": "unavailable"])
        }
        return
      }
      if !id.isEmpty,
        let item = self.eventStore.calendarItem(withIdentifier: id) as? EKReminder
      {
        self.markReminderComplete(item, result: result)
        return
      }
      let predicate = self.eventStore.predicateForIncompleteReminders(
        withDueDateStarting: nil,
        ending: nil,
        calendars: nil
      )
      self.eventStore.fetchReminders(matching: predicate) { fetched in
        guard let target = (fetched ?? []).first(where: {
          let t = $0.title ?? ""
          return !titleMatch.isEmpty && (t == titleMatch || t.localizedCaseInsensitiveContains(titleMatch))
        }) else {
          DispatchQueue.main.async {
            result(["authorized": true, "completed": false, "error": "not_found"])
          }
          return
        }
        self.markReminderComplete(target, result: result)
      }
    }
  }

  private func markReminderComplete(_ reminder: EKReminder, result: @escaping FlutterResult) {
    queryQueue.async { [weak self] in
      guard let self = self else { return }
      reminder.isCompleted = true
      do {
        try self.eventStore.save(reminder, commit: true)
        DispatchQueue.main.async {
          result([
            "authorized": true,
            "completed": true,
            "id": reminder.calendarItemIdentifier,
            "title": reminder.title ?? "",
          ])
        }
      } catch {
        DispatchQueue.main.async {
          result(["authorized": true, "completed": false, "error": "save_failed"])
        }
      }
    }
  }

  private func ensureEventAccess(
    result: @escaping FlutterResult,
    onGranted: @escaping () -> Void
  ) {
    let status = EKEventStore.authorizationStatus(for: .event)
    let isAuthorized: Bool
    if #available(iOS 17.0, *) {
      isAuthorized = status == .fullAccess
    } else {
      isAuthorized = status == .authorized
    }
    if isAuthorized {
      onGranted()
      return
    }
    if status == .denied || status == .restricted {
      result([
        "authorized": false,
        "status": "denied",
        "events": [[String: Any]](),
      ])
      return
    }
    let completion: (Bool, Error?) -> Void = { granted, error in
      if !granted || error != nil {
        DispatchQueue.main.async {
          result([
            "authorized": false,
            "status": "denied",
            "events": [[String: Any]](),
          ])
        }
        return
      }
      onGranted()
    }
    if #available(iOS 17.0, *) {
      eventStore.requestFullAccessToEvents(completion: completion)
    } else {
      eventStore.requestAccess(to: .event, completion: completion)
    }
  }

  private func ensureReminderAccess(
    result: @escaping FlutterResult,
    onGranted: @escaping () -> Void
  ) {
    let status = EKEventStore.authorizationStatus(for: .reminder)
    let isAuthorized: Bool
    if #available(iOS 17.0, *) {
      isAuthorized = status == .fullAccess
    } else {
      isAuthorized = status == .authorized
    }
    if isAuthorized {
      onGranted()
      return
    }
    if status == .denied || status == .restricted {
      result([
        "authorized": false,
        "status": "denied",
        "reminders": [[String: Any]](),
      ])
      return
    }
    let completion: (Bool, Error?) -> Void = { granted, error in
      if !granted || error != nil {
        DispatchQueue.main.async {
          result([
            "authorized": false,
            "status": "denied",
            "reminders": [[String: Any]](),
          ])
        }
        return
      }
      onGranted()
    }
    if #available(iOS 17.0, *) {
      eventStore.requestFullAccessToReminders(completion: completion)
    } else {
      eventStore.requestAccess(to: .reminder, completion: completion)
    }
  }

  private func fetchEvents(
    startDate: Date,
    endDate: Date,
    maxEvents: Int,
    result: @escaping FlutterResult
  ) {
    queryQueue.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async {
          result(["authorized": false, "status": "unavailable", "events": [[String: Any]]()])
        }
        return
      }
      let predicate = self.eventStore.predicateForEvents(
        withStart: startDate,
        end: endDate,
        calendars: nil
      )
      let events = self.eventStore.events(matching: predicate)
        .sorted { lhs, rhs in
          if lhs.isAllDay != rhs.isAllDay {
            return lhs.isAllDay && !rhs.isAllDay
          }
          return lhs.startDate < rhs.startDate
        }
        .prefix(maxEvents)

      let iso = ISO8601DateFormatter()
      iso.formatOptions = [.withInternetDateTime]

      let payload: [[String: Any]] = events.map { event in
        let title = String((event.title ?? "無題の予定").prefix(80))
        let calendarName = String((event.calendar?.title ?? "").prefix(40))
        let location = String((event.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        var item: [String: Any] = [
          "id": event.eventIdentifier ?? "",
          "title": title,
          "startIso": iso.string(from: event.startDate),
          "endIso": iso.string(from: event.endDate),
          "isAllDay": event.isAllDay,
          "calendarTitle": calendarName,
        ]
        if !location.isEmpty {
          item["location"] = location
        }
        return item
      }

      DispatchQueue.main.async {
        result([
          "authorized": true,
          "events": payload,
        ])
      }
    }
  }
}
