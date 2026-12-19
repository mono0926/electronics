import AVFoundation
import Flutter
import Foundation
import SoundAnalysis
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

/// WakeWordPlugin / LiveAudioPlugin の既存マイクタップへ相乗りして、
/// AVAudioSession を一切競合させずに環境音（拍手・笑い声・泣き声・くしゃみ・音楽・チャイム等）を
/// 完全オンデバイス（Apple SoundAnalysis / Neural Engine・API コスト ¥0）で検出する分類器。
final class AmbientSoundClassifier: NSObject, FlutterStreamHandler {
  static let shared = AmbientSoundClassifier()

  private let eventSink = LockedEventSink()
  private let analysisQueue = DispatchQueue(label: "ai_bot.sound_analysis", qos: .utility)
  private let stateLock = NSLock()
  private var enabled = true
  private var suppressed = false
  private var inFlightCount = 0
  private var lastEmitByCategory: [String: CFAbsoluteTime] = [:]
  private var lastAnyEmit: CFAbsoluteTime = 0

  private var streamAnalyzer: AnyObject?
  private var activeFormatKey: String = ""
  private var currentSampleTime: AVAudioFramePosition = 0
  private var resultObserver: AnyObject?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    eventSink.set(events)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink.clear()
    return nil
  }

  func setEnabled(_ isEnabled: Bool) {
    stateLock.lock()
    enabled = isEnabled
    stateLock.unlock()
    if !isEnabled {
      analysisQueue.async { [weak self] in
        self?.resetAnalyzerLocked()
      }
    }
  }

  func setSuppressed(_ isSuppressed: Bool) {
    stateLock.lock()
    suppressed = isSuppressed
    stateLock.unlock()
  }

  func reset() {
    analysisQueue.async { [weak self] in
      self?.resetAnalyzerLocked()
    }
  }

  func analyze(buffer: AVAudioPCMBuffer) {
    guard #available(iOS 15.0, *) else { return }
    guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return }

    stateLock.lock()
    let canRun = enabled && !suppressed && inFlightCount < 2
    if canRun {
      inFlightCount += 1
    }
    stateLock.unlock()
    guard canRun else { return }

    guard let copied = Self.copyBuffer(buffer) else {
      stateLock.lock()
      inFlightCount = max(0, inFlightCount - 1)
      stateLock.unlock()
      return
    }

    analysisQueue.async { [weak self] in
      guard let self else { return }
      defer {
        self.stateLock.lock()
        self.inFlightCount = max(0, self.inFlightCount - 1)
        self.stateLock.unlock()
      }
      if #available(iOS 15.0, *) {
        self.analyzeCopiedBufferLocked(copied)
      }
    }
  }

  private func resetAnalyzerLocked() {
    if #available(iOS 15.0, *), let analyzer = streamAnalyzer as? SNAudioStreamAnalyzer {
      analyzer.completeAnalysis()
    }
    streamAnalyzer = nil
    activeFormatKey = ""
    currentSampleTime = 0
  }

  @available(iOS 15.0, *)
  private func analyzeCopiedBufferLocked(_ buffer: AVAudioPCMBuffer) {
    let fmt = buffer.format
    let fmtKey =
      "\(fmt.sampleRate)_\(fmt.channelCount)_\(fmt.commonFormat.rawValue)_\(fmt.isInterleaved)"
    if streamAnalyzer == nil || activeFormatKey != fmtKey {
      resetAnalyzerLocked()
      let analyzer = SNAudioStreamAnalyzer(format: fmt)
      do {
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        request.windowDuration = CMTimeMakeWithSeconds(1.2, preferredTimescale: 48000)
        request.overlapFactor = 0.5
        let observer = _SoundResultsObserver { [weak self] identifier, confidence in
          self?.handleClassification(identifier: identifier, confidence: confidence)
        }
        try analyzer.add(request, withObserver: observer)
        streamAnalyzer = analyzer
        resultObserver = observer
        activeFormatKey = fmtKey
        currentSampleTime = 0
      } catch {
        return
      }
    }
    guard let analyzer = streamAnalyzer as? SNAudioStreamAnalyzer else { return }
    let framePos = currentSampleTime
    currentSampleTime += AVAudioFramePosition(buffer.frameLength)
    analyzer.analyze(buffer, atAudioFramePosition: framePos)
  }

  private func handleClassification(identifier: String, confidence: Double) {
    stateLock.lock()
    let active = enabled && !suppressed
    stateLock.unlock()
    guard active else { return }

    guard let mapped = Self.mapSoundCategory(identifier: identifier, confidence: confidence) else {
      return
    }

    let now = CFAbsoluteTimeGetCurrent()
    stateLock.lock()
    let lastCat = lastEmitByCategory[mapped] ?? 0
    let globalGap = now - lastAnyEmit
    let catGap = now - lastCat
    let minCatGap = (mapped == "music") ? 6.0 : 2.6
    guard globalGap >= 1.2 && catGap >= minCatGap else {
      stateLock.unlock()
      return
    }
    lastAnyEmit = now
    lastEmitByCategory[mapped] = now
    stateLock.unlock()

    eventSink.sendOnMain([
      "identifier": identifier,
      "category": mapped,
      "confidence": confidence,
    ])
  }

  private static func mapSoundCategory(identifier: String, confidence: Double) -> String? {
    let id = identifier.lowercased()
    if (id == "applause" || id == "clapping") && confidence >= 0.62 {
      return "applause"
    }
    if (id == "laughter" || id == "giggle" || id == "chuckle_chortle" || id == "baby_laughter")
      && confidence >= 0.64
    {
      return "laughter"
    }
    if (id == "crying_sobbing" || id == "baby_crying") && confidence >= 0.65 {
      return "crying"
    }
    if id == "sneeze" && confidence >= 0.55 {
      return "sneeze"
    }
    if (id == "doorbell" || id == "ding_dong") && confidence >= 0.58 {
      return "doorbell"
    }
    if (id == "whistling" || id == "whistle") && confidence >= 0.65 {
      return "whistle"
    }
    if id == "finger_snapping" && confidence >= 0.58 {
      return "snap"
    }
    if (id == "music" || id == "singing" || id == "piano" || id == "acoustic_guitar")
      && confidence >= 0.72
    {
      return "music"
    }
    return nil
  }

  private static func copyBuffer(_ src: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard let dst = AVAudioPCMBuffer(pcmFormat: src.format, frameCapacity: src.frameLength) else {
      return nil
    }
    dst.frameLength = src.frameLength
    let frames = Int(src.frameLength)
    let channels = Int(src.format.channelCount)
    if let srcFloat = src.floatChannelData, let dstFloat = dst.floatChannelData {
      if src.format.isInterleaved {
        memcpy(dstFloat[0], srcFloat[0], frames * channels * MemoryLayout<Float>.size)
      } else {
        for c in 0..<channels {
          memcpy(dstFloat[c], srcFloat[c], frames * MemoryLayout<Float>.size)
        }
      }
      return dst
    }
    if let srcInt16 = src.int16ChannelData, let dstInt16 = dst.int16ChannelData {
      if src.format.isInterleaved {
        memcpy(dstInt16[0], srcInt16[0], frames * channels * MemoryLayout<Int16>.size)
      } else {
        for c in 0..<channels {
          memcpy(dstInt16[c], srcInt16[c], frames * MemoryLayout<Int16>.size)
        }
      }
      return dst
    }
    return nil
  }
}

@available(iOS 15.0, *)
private final class _SoundResultsObserver: NSObject, SNResultsObserving {
  private let onDetect: (String, Double) -> Void

  init(onDetect: @escaping (String, Double) -> Void) {
    self.onDetect = onDetect
    super.init()
  }

  func request(_ request: SNRequest, didProduce result: SNResult) {
    guard let classificationResult = result as? SNClassificationResult else { return }
    for item in classificationResult.classifications.prefix(3) {
      if item.confidence >= 0.55 {
        onDetect(item.identifier, item.confidence)
      }
    }
  }
}
