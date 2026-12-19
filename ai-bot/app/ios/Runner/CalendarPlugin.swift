import EventKit
import Flutter
import Foundation

/// iPhone のカレンダー予定（読み取り専用）とリマインダー（読み書き）を扱う EventKit プラグイン。
///
/// Pigeon (`CalendarHostApi`) で Dart/Swift 間の型安全契約を保証する。
final class CalendarPlugin: NSObject, FlutterPlugin, CalendarHostApi {
  private let eventStore = EKEventStore()
  private let queryQueue = DispatchQueue(label: "ai_bot.calendar.queue")

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = CalendarPlugin()
    CalendarHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  func isEventsAuthorized() async throws -> Bool {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(iOS 17.0, *) {
      return status == .fullAccess
    } else {
      return status == .authorized
    }
  }

  func getEvents(startMs: Int64, endMs: Int64, maxEvents: Int64) async throws -> CalendarEventsResponseDto {
    let clampedMax = max(1, min(Int(maxEvents), 30))
    let startDate = Date(timeIntervalSince1970: Double(startMs) / 1000.0)
    let rawEndDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
    guard rawEndDate > startDate else {
      return CalendarEventsResponseDto(authorized: true, status: "invalid_range", events: [])
    }
    let maxSpan: TimeInterval = 31 * 24 * 3600
    let endDate =
      rawEndDate.timeIntervalSince(startDate) > maxSpan
      ? startDate.addingTimeInterval(maxSpan)
      : rawEndDate

    let granted = await ensureAccess(for: .event)
    guard granted else {
      return CalendarEventsResponseDto(authorized: false, status: "denied", events: [])
    }

    return await withCheckedContinuation { continuation in
      queryQueue.async { [weak self] in
        guard let self = self else {
          continuation.resume(
            returning: CalendarEventsResponseDto(authorized: false, status: "unavailable", events: [])
          )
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
          .prefix(clampedMax)

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let dtos = events.map { event in
          let loc = (event.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
          return CalendarEventDto(
            id: event.eventIdentifier ?? "",
            title: String((event.title ?? "無題の予定").prefix(80)),
            startIso: iso.string(from: event.startDate),
            endIso: iso.string(from: event.endDate),
            isAllDay: event.isAllDay,
            calendarTitle: String((event.calendar?.title ?? "").prefix(40)),
            location: loc.isEmpty ? nil : String(loc.prefix(80))
          )
        }
        continuation.resume(
          returning: CalendarEventsResponseDto(authorized: true, status: nil, events: dtos)
        )
      }
    }
  }

  func getReminders(includeCompleted: Bool, maxItems: Int64) async throws -> RemindersResponseDto {
    let clampedMax = max(1, min(Int(maxItems), 30))
    let granted = await ensureAccess(for: .reminder)
    guard granted else {
      return RemindersResponseDto(authorized: false, status: "denied", reminders: [])
    }

    return await withCheckedContinuation { continuation in
      let predicate =
        includeCompleted
        ? eventStore.predicateForReminders(in: nil)
        : eventStore.predicateForIncompleteReminders(
          withDueDateStarting: nil,
          ending: nil,
          calendars: nil
        )
      eventStore.fetchReminders(matching: predicate) { fetched in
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
          .prefix(clampedMax)
        let dtos = items.map { r in
          ReminderDto(
            id: r.calendarItemIdentifier,
            title: String((r.title ?? "無題のリマインダー").prefix(80)),
            completed: r.isCompleted,
            listTitle: String((r.calendar?.title ?? "").prefix(40)),
            dueIso: r.dueDateComponents?.date.map { iso.string(from: $0) }
          )
        }
        continuation.resume(
          returning: RemindersResponseDto(authorized: true, status: nil, reminders: dtos)
        )
      }
    }
  }

  func addReminder(
    title: String,
    dueMs: Int64?,
    listTitle: String?
  ) async throws -> ReminderMutationResponseDto {
    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedTitle.isEmpty else {
      return ReminderMutationResponseDto(
        authorized: true,
        succeeded: false,
        id: nil,
        title: nil,
        listTitle: nil,
        error: "empty_title"
      )
    }
    let granted = await ensureAccess(for: .reminder)
    guard granted else {
      return ReminderMutationResponseDto(
        authorized: false,
        succeeded: false,
        id: nil,
        title: nil,
        listTitle: nil,
        error: "denied"
      )
    }

    let trimmedList = (listTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return await withCheckedContinuation { continuation in
      queryQueue.async { [weak self] in
        guard let self = self else {
          continuation.resume(
            returning: ReminderMutationResponseDto(
              authorized: false,
              succeeded: false,
              id: nil,
              title: nil,
              listTitle: nil,
              error: "unavailable"
            )
          )
          return
        }
        let reminder = EKReminder(eventStore: self.eventStore)
        reminder.title = String(trimmedTitle.prefix(80))
        if !trimmedList.isEmpty,
          let matched = self.eventStore.calendars(for: .reminder).first(where: {
            $0.title == trimmedList
          })
        {
          reminder.calendar = matched
        } else {
          reminder.calendar = self.eventStore.defaultCalendarForNewReminders()
        }
        if let dueMs {
          let dueDate = Date(timeIntervalSince1970: Double(dueMs) / 1000.0)
          reminder.dueDateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: dueDate
          )
        }
        do {
          try self.eventStore.save(reminder, commit: true)
          continuation.resume(
            returning: ReminderMutationResponseDto(
              authorized: true,
              succeeded: true,
              id: reminder.calendarItemIdentifier,
              title: reminder.title ?? trimmedTitle,
              listTitle: reminder.calendar?.title ?? "",
              error: nil
            )
          )
        } catch {
          continuation.resume(
            returning: ReminderMutationResponseDto(
              authorized: true,
              succeeded: false,
              id: nil,
              title: nil,
              listTitle: nil,
              error: "save_failed"
            )
          )
        }
      }
    }
  }

  func completeReminder(id: String?, title: String?) async throws -> ReminderMutationResponseDto {
    let trimmedId = (id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedId.isEmpty || !trimmedTitle.isEmpty else {
      return ReminderMutationResponseDto(
        authorized: true,
        succeeded: false,
        id: nil,
        title: nil,
        listTitle: nil,
        error: "missing_target"
      )
    }
    let granted = await ensureAccess(for: .reminder)
    guard granted else {
      return ReminderMutationResponseDto(
        authorized: false,
        succeeded: false,
        id: nil,
        title: nil,
        listTitle: nil,
        error: "denied"
      )
    }

    if !trimmedId.isEmpty,
      let item = eventStore.calendarItem(withIdentifier: trimmedId) as? EKReminder
    {
      return await markReminderComplete(item)
    }

    let matched: EKReminder? = await withCheckedContinuation { continuation in
      let predicate = eventStore.predicateForIncompleteReminders(
        withDueDateStarting: nil,
        ending: nil,
        calendars: nil
      )
      eventStore.fetchReminders(matching: predicate) { fetched in
        let target = (fetched ?? []).first(where: {
          let t = $0.title ?? ""
          return !trimmedTitle.isEmpty
            && (t == trimmedTitle || t.localizedCaseInsensitiveContains(trimmedTitle))
        })
        continuation.resume(returning: target)
      }
    }
    guard let target = matched else {
      return ReminderMutationResponseDto(
        authorized: true,
        succeeded: false,
        id: nil,
        title: nil,
        listTitle: nil,
        error: "not_found"
      )
    }
    return await markReminderComplete(target)
  }

  private func markReminderComplete(_ reminder: EKReminder) async -> ReminderMutationResponseDto {
    await withCheckedContinuation { continuation in
      queryQueue.async { [weak self] in
        guard let self = self else {
          continuation.resume(
            returning: ReminderMutationResponseDto(
              authorized: false,
              succeeded: false,
              id: nil,
              title: nil,
              listTitle: nil,
              error: "unavailable"
            )
          )
          return
        }
        reminder.isCompleted = true
        do {
          try self.eventStore.save(reminder, commit: true)
          continuation.resume(
            returning: ReminderMutationResponseDto(
              authorized: true,
              succeeded: true,
              id: reminder.calendarItemIdentifier,
              title: reminder.title ?? "",
              listTitle: reminder.calendar?.title,
              error: nil
            )
          )
        } catch {
          continuation.resume(
            returning: ReminderMutationResponseDto(
              authorized: true,
              succeeded: false,
              id: nil,
              title: nil,
              listTitle: nil,
              error: "save_failed"
            )
          )
        }
      }
    }
  }

  private func ensureAccess(for entityType: EKEntityType) async -> Bool {
    let status = EKEventStore.authorizationStatus(for: entityType)
    if #available(iOS 17.0, *) {
      if status == .fullAccess {
        return true
      }
    } else if status == .authorized {
      return true
    }
    if status == .denied || status == .restricted {
      return false
    }
    return await withCheckedContinuation { continuation in
      let completion: (Bool, Error?) -> Void = { granted, error in
        continuation.resume(returning: granted && error == nil)
      }
      if #available(iOS 17.0, *) {
        if entityType == .event {
          eventStore.requestFullAccessToEvents(completion: completion)
        } else {
          eventStore.requestFullAccessToReminders(completion: completion)
        }
      } else {
        eventStore.requestAccess(to: entityType, completion: completion)
      }
    }
  }
}
