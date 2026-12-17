import Flutter
import Foundation
import UIKit

/// FlutterEventSink へのスレッドセーフなアクセスを提供する共通ヘルパー。
final class LockedEventSink {
  private let lock = NSLock()
  private var sink: FlutterEventSink?

  func set(_ newSink: FlutterEventSink?) {
    lock.lock()
    sink = newSink
    lock.unlock()
  }

  func clear() {
    lock.lock()
    sink = nil
    lock.unlock()
  }

  func send(_ event: Any) {
    lock.lock()
    let current = sink
    lock.unlock()
    current?(event)
  }

  func sendOnMain(_ event: Any) {
    if Thread.isMainThread {
      send(event)
    } else {
      DispatchQueue.main.async { [weak self] in
        self?.send(event)
      }
    }
  }
}

/// WakeWordPlugin と LiveAudioPlugin 間の AVAudioSession 所有権を調停し、
/// 遷移中のセッション上書きや誤った setActive(false) を防ぐ。
final class AudioSessionCoordinator {
  static let shared = AudioSessionCoordinator()

  enum Owner: Equatable {
    case none
    case wakeWord
    case liveAudio
  }

  private let lock = NSLock()
  private var owner: Owner = .none

  var currentOwner: Owner {
    lock.lock()
    defer { lock.unlock() }
    return owner
  }

  func acquire(_ requested: Owner) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    switch requested {
    case .none:
      return false
    case .wakeWord:
      if owner == .liveAudio {
        return false
      }
      owner = .wakeWord
      return true
    case .liveAudio:
      owner = .liveAudio
      return true
    }
  }

  func forceAcquireLiveAudio() {
    lock.lock()
    owner = .liveAudio
    lock.unlock()
  }

  /// 所有者一致時のみ .none に戻して true を返す（true 時のみ setActive(false) を実行する）。
  func release(_ releasing: Owner) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard owner == releasing else { return false }
    owner = .none
    return true
  }
}

/// UIScreen.main.scale (3x) による 9 倍画素膨張を防ぐ 1x 固定レンダラー。
enum PixelImageRenderer {
  static func makeRenderer(size: CGSize, opaque: Bool = true) -> UIGraphicsImageRenderer {
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1.0
    format.opaque = opaque
    return UIGraphicsImageRenderer(size: size, format: format)
  }
}

/// Objective-C NSException (AVAudioEngine 等) を Swift Error へ変換するガード。
enum ObjCGuard {
  static func run(_ label: String, _ block: @escaping () -> Void) throws {
    try ObjCExceptionCatcher.execute(block)
  }
}
