import Flutter
import Foundation
import MediaPlayer

/// Apple Music / 端末ミュージックライブラリの再生制御プラグイン（最小・低負荷）。
final class MusicPlugin: NSObject, FlutterPlugin {
  private let player = MPMusicPlayerController.systemMusicPlayer

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = MusicPlugin()
    let channel = FlutterMethodChannel(
      name: "ai_bot/music",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "control":
      let args = call.arguments as? [String: Any]
      let action = (args?["action"] as? String)?.lowercased() ?? "status"
      DispatchQueue.main.async { [weak self] in
        self?.handleControl(action: action, result: result)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleControl(action: String, result: @escaping FlutterResult) {
    let authStatus = MPMediaLibrary.authorizationStatus()
    if action == "status" {
      result(buildStatusPayload(authorized: authStatus == .authorized))
      return
    }
    if authStatus == .denied || authStatus == .restricted {
      result([
        "ok": false,
        "authorized": false,
        "status": "denied",
      ])
      return
    }
    if authStatus == .notDetermined {
      MPMediaLibrary.requestAuthorization { [weak self] newStatus in
        DispatchQueue.main.async {
          guard let self = self else { return }
          guard newStatus == .authorized else {
            result([
              "ok": false,
              "authorized": false,
              "status": "denied",
            ])
            return
          }
          self.executePlaybackAction(action, result: result)
        }
      }
      return
    }
    executePlaybackAction(action, result: result)
  }

  private func executePlaybackAction(_ action: String, result: @escaping FlutterResult) {
    switch action {
    case "play":
      player.play()
    case "pause", "stop":
      player.pause()
    case "next":
      player.skipToNextItem()
    case "previous":
      player.skipToPreviousItem()
    default:
      result(["ok": false, "authorized": true, "error": "unsupported_action"])
      return
    }
    var payload = buildStatusPayload(authorized: true)
    payload["ok"] = true
    result(payload)
  }

  private func buildStatusPayload(authorized: Bool) -> [String: Any] {
    let isPlaying = player.playbackState == .playing
    var payload: [String: Any] = [
      "authorized": authorized,
      "isPlaying": isPlaying,
      "playbackState": switch player.playbackState {
      case .playing: "playing"
      case .paused: "paused"
      case .stopped: "stopped"
      case .interrupted: "interrupted"
      case .seekingForward: "seeking_forward"
      case .seekingBackward: "seeking_backward"
      @unknown default: "unknown"
      },
    ]
    if let item = player.nowPlayingItem {
      if let title = item.title, !title.isEmpty {
        payload["title"] = String(title.prefix(80))
      }
      if let artist = item.artist, !artist.isEmpty {
        payload["artist"] = String(artist.prefix(60))
      }
    }
    return payload
  }
}
