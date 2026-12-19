import AVFoundation
import Flutter
import Foundation
import SoundAnalysis
import UIKit
import Vision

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
    case previewSfx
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
    case .previewSfx:
      guard owner == .none else { return false }
      owner = .previewSfx
      return true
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
  private var liveSpeechSuppressed = false
  private var sfxSuppressed = false
  private var thermalPaused = false
  private var inFlightCount = 0
  private var lastEmitByCategory: [String: CFAbsoluteTime] = [:]
  private var lastAnyEmit: CFAbsoluteTime = 0

  private var isEffectivelySuppressedLocked: Bool {
    liveSpeechSuppressed || sfxSuppressed || thermalPaused
  }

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
    setLiveSpeechSuppressed(isSuppressed)
  }

  func setLiveSpeechSuppressed(_ isSuppressed: Bool) {
    stateLock.lock()
    liveSpeechSuppressed = isSuppressed
    stateLock.unlock()
  }

  func setSfxSuppressed(_ isSuppressed: Bool) {
    stateLock.lock()
    sfxSuppressed = isSuppressed
    stateLock.unlock()
  }

  func setThermalPaused(_ isPaused: Bool) {
    stateLock.lock()
    let changed = (thermalPaused != isPaused)
    thermalPaused = isPaused
    stateLock.unlock()
    if changed && isPaused {
      analysisQueue.async { [weak self] in
        self?.resetAnalyzerLocked()
      }
    }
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
    let canRun = enabled && !isEffectivelySuppressedLocked && inFlightCount < 2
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
    autoreleasepool {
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
  }

  private func handleClassification(identifier: String, confidence: Double) {
    stateLock.lock()
    let active = enabled && !isEffectivelySuppressedLocked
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

/// Apple Vision `VNGenerateImageFeaturePrintRequest`（Neural Engine・外部モデル不要）を用いた
/// 完全オンデバイスの家族顔登録・識別ストア。
final class FaceIdentityStore {
  static let shared = FaceIdentityStore()

  private struct PersistedStore: Codable {
    var revision: Int
    var entries: [String: [Data]]
  }

  private let lock = NSLock()
  private let fileLock = NSLock()
  private let ioQueue = DispatchQueue(label: "ai_bot.face_id.io", qos: .utility)
  private let maxPeople = 12
  private let maxSamplesPerPerson = 5
  private var samplesByName: [String: [VNFeaturePrintObservation]] = [:]
  private var activeRevision: Int = 0
  private var mutationEpoch: UInt64 = 0

  private static var currentOSRevision: Int {
    if #available(iOS 17.0, *) {
      return VNGenerateImageFeaturePrintRequestRevision2
    } else {
      return VNGenerateImageFeaturePrintRequestRevision1
    }
  }

  private init() {
    ioQueue.async { [weak self] in
      self?.loadFromDiskOnIoQueue()
    }
  }

  var hasEnrolledPeople: Bool {
    lock.lock()
    defer { lock.unlock() }
    return !samplesByName.isEmpty
  }

  func enrolledNames() -> [String] {
    lock.lock()
    defer { lock.unlock() }
    return samplesByName.keys.sorted()
  }

  func deletePerson(name: String, completion: (([String]) -> Void)? = nil) {
    lock.lock()
    samplesByName.removeValue(forKey: name)
    let remaining = samplesByName.keys.sorted()
    let snapshot = samplesByName
    let revSnapshot = activeRevision
    mutationEpoch &+= 1
    let expectedEpoch = mutationEpoch
    lock.unlock()

    ioQueue.async { [weak self] in
      guard let self else {
        completion?(remaining)
        return
      }
      self.lock.lock()
      let isLatest = (self.mutationEpoch == expectedEpoch)
      self.lock.unlock()
      if isLatest {
        if snapshot.isEmpty {
          self.removeStoreFile()
        } else {
          _ = self.writeStoreToDisk(revision: revSnapshot, snapshot: snapshot)
        }
      }
      completion?(remaining)
    }
  }

  func clearAll(completion: (() -> Void)? = nil) {
    lock.lock()
    samplesByName.removeAll()
    activeRevision = 0
    mutationEpoch &+= 1
    let expectedEpoch = mutationEpoch
    lock.unlock()

    ioQueue.async { [weak self] in
      guard let self else {
        completion?()
        return
      }
      self.lock.lock()
      let isLatest = (self.mutationEpoch == expectedEpoch)
      self.lock.unlock()
      if isLatest {
        self.removeStoreFile()
      }
      completion?()
    }
  }

  /// 呼び出し元バックグラウンドキュー（encodeQueue 等）で同期的にディスク保存し、
  /// 書き込み失敗時はメモリをロールバックして nil を返す。
  func enroll(name: String, in cgImage: CGImage, faceBox: CGRect) -> Int? {
    guard let obs = computeFeaturePrint(in: cgImage, faceBox: faceBox) else {
      return nil
    }
    lock.lock()
    let prevSamples = samplesByName
    let prevRevision = activeRevision
    if activeRevision != 0 && activeRevision != obs.requestRevision {
      samplesByName.removeAll()
    }
    activeRevision = obs.requestRevision
    var list = samplesByName[name] ?? []
    if samplesByName[name] == nil && samplesByName.count >= maxPeople {
      samplesByName = prevSamples
      activeRevision = prevRevision
      lock.unlock()
      return nil
    }
    list.append(obs)
    if list.count > maxSamplesPerPerson {
      list.removeFirst(list.count - maxSamplesPerPerson)
    }
    samplesByName[name] = list
    let newCount = list.count
    let snapshot = samplesByName
    let revSnapshot = activeRevision
    mutationEpoch &+= 1
    let expectedEpoch = mutationEpoch
    lock.unlock()

    let saved = writeStoreToDisk(revision: revSnapshot, snapshot: snapshot)
    if !saved {
      lock.lock()
      if mutationEpoch == expectedEpoch {
        samplesByName = prevSamples
        activeRevision = prevRevision
      }
      lock.unlock()
      return nil
    }
    return newCount
  }

  func identifyFace(
    in cgImage: CGImage,
    faceBox: CGRect
  ) -> (name: String, confidence: Double)? {
    guard let query = computeFeaturePrint(in: cgImage, faceBox: faceBox) else {
      return nil
    }
    lock.lock()
    let snapshot = samplesByName
    lock.unlock()
    guard !snapshot.isEmpty else { return nil }

    var bestName: String?
    var bestDist: Float = .greatestFiniteMagnitude
    var secondBestDist: Float = .greatestFiniteMagnitude

    for (name, samples) in snapshot {
      var personBest: Float = .greatestFiniteMagnitude
      for sample in samples {
        guard sample.requestRevision == query.requestRevision else { continue }
        var dist: Float = .greatestFiniteMagnitude
        do {
          try query.computeDistance(&dist, to: sample)
          if dist < personBest {
            personBest = dist
          }
        } catch {
          continue
        }
      }
      if personBest < bestDist {
        secondBestDist = bestDist
        bestDist = personBest
        bestName = name
      } else if personBest < secondBestDist {
        secondBestDist = personBest
      }
    }

    guard let matched = bestName else { return nil }

    // Vision FeaturePrint Revision 2 (iOS 17+) は単位ベクトル距離 [0..2], Revision 1 は [0..30+]
    let isRev2: Bool
    if #available(iOS 17.0, *) {
      isRev2 = (query.requestRevision == VNGenerateImageFeaturePrintRequestRevision2)
    } else {
      isRev2 = false
    }
    let threshold: Float = isRev2 ? 0.92 : 16.5
    let normScale: Float = isRev2 ? 1.25 : 22.0
    guard bestDist <= threshold else { return nil }

    // 複数人登録時に 1 位と 2 位の距離差がほぼない曖昧ケースは誤識別を避ける
    if snapshot.count >= 2 && secondBestDist < .greatestFiniteMagnitude {
      let minMargin: Float = isRev2 ? 0.04 : 0.8
      if (secondBestDist - bestDist) < minMargin {
        return nil
      }
    }

    let conf = max(0.0, min(1.0, Double(1.0 - (bestDist / normScale))))
    return (matched, conf)
  }

  private func computeFeaturePrint(
    in cgImage: CGImage,
    faceBox: CGRect
  ) -> VNFeaturePrintObservation? {
    let imgW = CGFloat(cgImage.width)
    let imgH = CGFloat(cgImage.height)
    guard imgW > 16, imgH > 16 else { return nil }

    // Vision 正規化座標（左下原点）-> CGImage ピクセル座標（左上原点）へ変換し周囲 12% マージンを付加
    let padX = faceBox.width * 0.12
    let padY = faceBox.height * 0.12
    let nx = max(0.0, faceBox.minX - padX)
    let nyTop = max(0.0, 1.0 - (faceBox.maxY + padY))
    let nw = min(1.0 - nx, faceBox.width + padX * 2)
    let nh = min(1.0 - nyTop, faceBox.height + padY * 2)

    let cropRect = CGRect(
      x: floor(nx * imgW),
      y: floor(nyTop * imgH),
      width: max(16.0, floor(nw * imgW)),
      height: max(16.0, floor(nh * imgH))
    ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

    guard cropRect.width >= 16, cropRect.height >= 16,
      let cropped = cgImage.cropping(to: cropRect)
    else {
      return nil
    }

    let req = VNGenerateImageFeaturePrintRequest()
    req.revision = Self.currentOSRevision
    let handler = VNImageRequestHandler(cgImage: cropped, orientation: .up, options: [:])
    do {
      try handler.perform([req])
      return req.results?.first as? VNFeaturePrintObservation
    } catch {
      return nil
    }
  }

  private static func storeFileURL() -> URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    return base.appendingPathComponent("ai_bot_faces_v1.json")
  }

  private func removeStoreFile() {
    fileLock.lock()
    defer { fileLock.unlock() }
    try? FileManager.default.removeItem(at: Self.storeFileURL())
  }

  private func writeStoreToDisk(
    revision: Int,
    snapshot: [String: [VNFeaturePrintObservation]]
  ) -> Bool {
    var encodedEntries: [String: [Data]] = [:]
    for (name, list) in snapshot {
      let blobs = list.compactMap {
        try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
      }
      if !blobs.isEmpty {
        encodedEntries[name] = blobs
      }
    }
    let payload = PersistedStore(revision: revision, entries: encodedEntries)
    do {
      let data = try JSONEncoder().encode(payload)
      fileLock.lock()
      defer { fileLock.unlock() }
      var url = Self.storeFileURL()
      try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? url.setResourceValues(values)
      return true
    } catch {
      NSLog("[FaceIdentityStore] Failed to save store: %@", error.localizedDescription)
      return false
    }
  }

  private func loadFromDiskOnIoQueue() {
    lock.lock()
    let expectedEpoch = mutationEpoch
    lock.unlock()

    fileLock.lock()
    let data = try? Data(contentsOf: Self.storeFileURL())
    fileLock.unlock()

    guard let data,
      let payload = try? JSONDecoder().decode(PersistedStore.self, from: data)
    else {
      return
    }

    let osRev = Self.currentOSRevision
    var restored: [String: [VNFeaturePrintObservation]] = [:]
    var needsPrunePersist = false

    if payload.revision != osRev {
      needsPrunePersist = true
    } else {
      for (name, blobs) in payload.entries {
        let obsList = blobs.compactMap {
          try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: $0)
        }.filter { $0.requestRevision == osRev }
        if obsList.count != blobs.count {
          needsPrunePersist = true
        }
        if !obsList.isEmpty {
          restored[name] = obsList
        }
      }
    }

    lock.lock()
    guard mutationEpoch == expectedEpoch else {
      lock.unlock()
      return
    }
    activeRevision = restored.isEmpty ? 0 : osRev
    samplesByName = restored
    lock.unlock()

    if needsPrunePersist {
      if restored.isEmpty {
        removeStoreFile()
      } else {
        _ = writeStoreToDisk(revision: osRev, snapshot: restored)
      }
    }
  }
}
