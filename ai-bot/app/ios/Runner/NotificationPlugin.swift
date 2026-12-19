import Flutter
import Foundation
import UserNotifications

/// タイマー・アラーム用のローカル通知を OS に予約・一覧・キャンセルするプラグイン。
///
/// バックグラウンドでも OS 任せで動作し、アプリ側の常時負荷はゼロ。
final class NotificationPlugin: NSObject, FlutterPlugin {
  private let center = UNUserNotificationCenter.current()
  private let idPrefix = "ai_bot_timer_"

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = NotificationPlugin()
    let channel = FlutterMethodChannel(
      name: "ai_bot/notifications",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "scheduleTimer":
      handleSchedule(call, result: result)
    case "cancelTimer":
      handleCancel(call, result: result)
    case "listTimers":
      handleList(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleSchedule(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let id = (args?["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let label = (args?["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "タイマー"
    let seconds = (args?["seconds"] as? NSNumber)?.doubleValue ?? 0
    guard !id.isEmpty, seconds >= 1 else {
      result(["scheduled": false, "error": "invalid_args"])
      return
    }
    let clampedSeconds = min(seconds, 7 * 24 * 3600)

    center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
      guard let self = self else { return }
      guard granted, error == nil else {
        DispatchQueue.main.async {
          result(["scheduled": false, "authorized": false, "status": "denied"])
        }
        return
      }
      let content = UNMutableNotificationContent()
      content.title = "AI Bot タイマー"
      content.body = "\(String(label.prefix(60))) の時間になったよ！"
      content.sound = .default

      let trigger = UNTimeIntervalNotificationTrigger(
        timeInterval: clampedSeconds,
        repeats: false
      )
      let reqId = "\(self.idPrefix)\(id)"
      let request = UNNotificationRequest(identifier: reqId, content: content, trigger: trigger)
      self.center.add(request) { addError in
        DispatchQueue.main.async {
          if addError != nil {
            result(["scheduled": false, "authorized": true, "error": "schedule_failed"])
          } else {
            result([
              "scheduled": true,
              "authorized": true,
              "id": id,
              "label": String(label.prefix(60)),
              "seconds": clampedSeconds,
            ])
          }
        }
      }
    }
  }

  private func handleCancel(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let id = (args?["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let cancelAll = args?["all"] as? Bool ?? false
    if cancelAll {
      center.getPendingNotificationRequests { [weak self] requests in
        guard let self = self else { return }
        let ids = requests.map(\.identifier).filter { $0.hasPrefix(self.idPrefix) }
        self.center.removePendingNotificationRequests(withIdentifiers: ids)
        DispatchQueue.main.async {
          result(["cancelled": true, "count": ids.count])
        }
      }
      return
    }
    guard !id.isEmpty else {
      result(["cancelled": false, "error": "missing_id"])
      return
    }
    center.removePendingNotificationRequests(withIdentifiers: ["\(idPrefix)\(id)"])
    result(["cancelled": true, "count": 1])
  }

  private func handleList(result: @escaping FlutterResult) {
    center.getPendingNotificationRequests { [weak self] requests in
      guard let self = self else { return }
      let iso = ISO8601DateFormatter()
      iso.formatOptions = [.withInternetDateTime]
      let items: [[String: Any]] = requests
        .filter { $0.identifier.hasPrefix(self.idPrefix) }
        .compactMap { req in
          let rawId = String(req.identifier.dropFirst(self.idPrefix.count))
          var dict: [String: Any] = [
            "id": rawId,
            "label": req.content.body,
          ]
          if let trigger = req.trigger as? UNTimeIntervalNotificationTrigger,
            let nextDate = trigger.nextTriggerDate()
          {
            dict["fireAtIso"] = iso.string(from: nextDate)
          }
          return dict
        }
      DispatchQueue.main.async {
        result(["timers": items])
      }
    }
  }
}
