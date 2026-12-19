import Flutter
import Foundation
import MediaPlayer

/// Apple Music / 端末ミュージックライブラリの再生制御プラグイン。
///
/// Pigeon (`MusicHostApi`) で型安全契約を保証する。
final class MusicPlugin: NSObject, FlutterPlugin, MusicHostApi {
  private let player = MPMusicPlayerController.systemMusicPlayer

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = MusicPlugin()
    MusicHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  func control(action: String) async throws -> MusicResponseDto {
    let normalized = action.lowercased()
    let authStatus = MPMediaLibrary.authorizationStatus()
    if normalized == "status" {
      return await MainActor.run {
        self.buildStatus(ok: true, authorized: authStatus == .authorized)
      }
    }
    if authStatus == .denied || authStatus == .restricted {
      return MusicResponseDto(ok: false, authorized: false, status: "denied")
    }
    if authStatus == .notDetermined {
      let granted: Bool = await withCheckedContinuation { continuation in
        MPMediaLibrary.requestAuthorization { newStatus in
          continuation.resume(returning: newStatus == .authorized)
        }
      }
      guard granted else {
        return MusicResponseDto(ok: false, authorized: false, status: "denied")
      }
    }

    return await MainActor.run {
      switch normalized {
      case "play":
        if self.player.nowPlayingItem == nil {
          let query = MPMediaQuery.songs()
          if let items = query.items, !items.isEmpty {
            self.player.setQueue(with: query)
            self.player.play()
          } else {
            return MusicResponseDto(
              ok: false,
              authorized: true,
              isPlaying: false,
              playbackState: "stopped",
              error: "empty_library"
            )
          }
        } else {
          self.player.play()
        }
      case "pause", "stop":
        self.player.pause()
      case "next":
        self.player.skipToNextItem()
      case "previous":
        self.player.skipToPreviousItem()
      default:
        return MusicResponseDto(ok: false, authorized: true, error: "unsupported_action")
      }
      return self.buildStatus(ok: true, authorized: true)
    }
  }

  private func buildStatus(ok: Bool, authorized: Bool) -> MusicResponseDto {
    let stateLabel = switch player.playbackState {
    case .playing: "playing"
    case .paused: "paused"
    case .stopped: "stopped"
    case .interrupted: "interrupted"
    case .seekingForward: "seeking_forward"
    case .seekingBackward: "seeking_backward"
    @unknown default: "unknown"
    }
    let item = player.nowPlayingItem
    let title = item?.title.flatMap { $0.isEmpty ? nil : String($0.prefix(80)) }
    let artist = item?.artist.flatMap { $0.isEmpty ? nil : String($0.prefix(60)) }
    return MusicResponseDto(
      ok: ok,
      authorized: authorized,
      isPlaying: player.playbackState == .playing,
      playbackState: stateLabel,
      title: title,
      artist: artist
    )
  }
}
