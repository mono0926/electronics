import Flutter
import Foundation
import UserNotifications

/// タイマー・アラーム用のローカル通知を OS に予約・一覧・キャンセルするプラグイン。
///
/// Pigeon (`NotificationHostApi`) で型安全契約を保証する。
final class NotificationPlugin: NSObject, FlutterPlugin, UNUserNotificationCenterDelegate, NotificationHostApi {
  private let center = UNUserNotificationCenter.current()
  private let idPrefix = "ai_bot_timer_"

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = NotificationPlugin()
    instance.center.delegate = instance
    NotificationHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound, .list])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  func scheduleTimer(
    id: String,
    label: String,
    seconds: Int64
  ) async throws -> TimerScheduleResponseDto {
    let trimmedId = id.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
    let effectiveLabel = String((trimmedLabel.isEmpty ? "タイマー" : trimmedLabel).prefix(60))
    guard !trimmedId.isEmpty, seconds >= 1 else {
      return TimerScheduleResponseDto(
        scheduled: false,
        authorized: nil,
        id: nil,
        label: nil,
        seconds: nil,
        status: nil,
        error: "invalid_args"
      )
    }
    let clampedSeconds = min(seconds, 7 * 24 * 3600)

    let granted: Bool = await withCheckedContinuation { continuation in
      center.requestAuthorization(options: [.alert, .sound]) { ok, error in
        continuation.resume(returning: ok && error == nil)
      }
    }
    guard granted else {
      return TimerScheduleResponseDto(
        scheduled: false,
        authorized: false,
        id: nil,
        label: nil,
        seconds: nil,
        status: "denied",
        error: nil
      )
    }

    let content = UNMutableNotificationContent()
    content.title = "AI Bot タイマー"
    content.body = "\(effectiveLabel) の時間になったよ！"
    content.sound = .default
    content.userInfo = ["label": effectiveLabel]
    let trigger = UNTimeIntervalNotificationTrigger(
      timeInterval: TimeInterval(clampedSeconds),
      repeats: false
    )
    let request = UNNotificationRequest(
      identifier: "\(idPrefix)\(trimmedId)",
      content: content,
      trigger: trigger
    )

    let addError: Error? = await withCheckedContinuation { continuation in
      center.add(request) { error in
        continuation.resume(returning: error)
      }
    }
    if addError != nil {
      return TimerScheduleResponseDto(
        scheduled: false,
        authorized: true,
        id: nil,
        label: nil,
        seconds: nil,
        status: nil,
        error: "schedule_failed"
      )
    }
    return TimerScheduleResponseDto(
      scheduled: true,
      authorized: true,
      id: trimmedId,
      label: effectiveLabel,
      seconds: clampedSeconds,
      status: nil,
      error: nil
    )
  }

  func cancelTimer(id: String?, cancelAll: Bool) async throws -> TimerCancelResponseDto {
    if cancelAll {
      let count: Int64 = await withCheckedContinuation { continuation in
        center.getPendingNotificationRequests { [weak self] requests in
          guard let self = self else {
            continuation.resume(returning: 0)
            return
          }
          let ids = requests.map(\.identifier).filter { $0.hasPrefix(self.idPrefix) }
          self.center.removePendingNotificationRequests(withIdentifiers: ids)
          continuation.resume(returning: Int64(ids.count))
        }
      }
      return TimerCancelResponseDto(cancelled: true, count: count, error: nil)
    }

    let trimmedId = (id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedId.isEmpty else {
      return TimerCancelResponseDto(cancelled: false, count: 0, error: "missing_id")
    }
    center.removePendingNotificationRequests(withIdentifiers: ["\(idPrefix)\(trimmedId)"])
    return TimerCancelResponseDto(cancelled: true, count: 1, error: nil)
  }

  func listTimers() async throws -> [ScheduledTimerDto] {
    await withCheckedContinuation { continuation in
      center.getPendingNotificationRequests { [weak self] requests in
        guard let self = self else {
          continuation.resume(returning: [])
          return
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let items = requests
          .filter { $0.identifier.hasPrefix(self.idPrefix) }
          .map { req in
            let rawId = String(req.identifier.dropFirst(self.idPrefix.count))
            let fireAt = (req.trigger as? UNTimeIntervalNotificationTrigger)?
              .nextTriggerDate()
              .map { iso.string(from: $0) }
            let label = (req.content.userInfo["label"] as? String) ?? req.content.body
            return ScheduledTimerDto(id: rawId, label: label, fireAtIso: fireAt)
          }
        continuation.resume(returning: items)
      }
    }
  }
}
