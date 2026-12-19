import EventKit
import Flutter
import Foundation

/// iPhone のカレンダー予定（EventKit）を読み取り専用で取得するプラグイン。
///
/// プライバシー保護のため、参加者のメールアドレスや長文メモは返さず、
/// 予定タイトル・開始/終了日時・終日フラグ・場所（任意）・カレンダー名のみ返す。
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
      // 過度な広範囲取得を防ぐため最大 31 日分に制限
      let maxSpan: TimeInterval = 31 * 24 * 3600
      let clampedEnd =
        endDate.timeIntervalSince(startDate) > maxSpan
        ? startDate.addingTimeInterval(maxSpan)
        : endDate

      ensureAccessAndFetch(
        startDate: startDate,
        endDate: clampedEnd,
        maxEvents: maxEvents,
        result: result
      )
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func ensureAccessAndFetch(
    startDate: Date,
    endDate: Date,
    maxEvents: Int,
    result: @escaping FlutterResult
  ) {
    let status = EKEventStore.authorizationStatus(for: .event)
    let isAuthorized: Bool
    if #available(iOS 17.0, *) {
      isAuthorized = status == .fullAccess
    } else {
      isAuthorized = status == .authorized
    }

    if isAuthorized {
      fetchEvents(startDate: startDate, endDate: endDate, maxEvents: maxEvents, result: result)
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

    let completion: (Bool, Error?) -> Void = { [weak self] granted, error in
      guard let self = self else {
        DispatchQueue.main.async {
          result(["authorized": false, "status": "unavailable", "events": [[String: Any]]()])
        }
        return
      }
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
      self.fetchEvents(
        startDate: startDate,
        endDate: endDate,
        maxEvents: maxEvents,
        result: result
      )
    }

    if #available(iOS 17.0, *) {
      eventStore.requestFullAccessToEvents(completion: completion)
    } else {
      eventStore.requestAccess(to: .event, completion: completion)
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
