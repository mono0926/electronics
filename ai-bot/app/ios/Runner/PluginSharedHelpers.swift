import AVFoundation
import Flutter
import Foundation
import SoundAnalysis
import UIKit
import Vision

/// Pigeon 31 `AsyncThrowingStream` 用のスレッドセーフな単一購読ブロードキャスター。
final class LockedStreamBroadcaster<Element>: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: AsyncThrowingStream<Element, Error>.Continuation?
  private var streamId: UInt64 = 0

  func makeStream(onSubscribe: (() -> Void)? = nil) -> AsyncThrowingStream<Element, Error> {
    let id: UInt64
    let old: AsyncThrowingStream<Element, Error>.Continuation?
    var createdContinuation: AsyncThrowingStream<Element, Error>.Continuation?
    let stream = AsyncThrowingStream<Element, Error> { cont in
      createdContinuation = cont
    }
    lock.lock()
    old = continuation
    streamId &+= 1
    id = streamId
    continuation = createdContinuation
    lock.unlock()
    old?.finish()

    createdContinuation?.onTermination = { [weak self] _ in
      guard let self = self else { return }
      self.lock.lock()
      if self.streamId == id {
        self.continuation = nil
      }
      self.lock.unlock()
    }
    onSubscribe?()
    return stream
  }

  func send(_ value: Element) {
    lock.lock()
    let current = continuation
    lock.unlock()
    current?.yield(value)
  }

  func clear() {
    lock.lock()
    let current = continuation
    continuation = nil
    streamId &+= 1
    lock.unlock()
    current?.finish()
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

  private func canAcquireLocked(_ requested: Owner) -> Bool {
    switch requested {
    case .none:
      return false
    case .previewSfx:
      return owner == .none
    case .wakeWord:
      return owner != .liveAudio
    case .liveAudio:
      return true
    }
  }

  func acquire(_ requested: Owner) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard canAcquireLocked(requested) else { return false }
    owner = requested
    return true
  }

  /// 所有権遷移と AVAudioSession 設定を同一ロック下で不可分に実行し、
  /// WakeWordPlugin と LiveAudioPlugin 間の TOCTOU 競合（setCategory/setActive 割り込み）を防ぐ。
  func acquireAndConfigure(_ requester: Owner, configure: () throws -> Void) rethrows -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard canAcquireLocked(requester) else { return false }
    try configure()
    owner = requester
    return true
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

  /// 所有者一致時の解放と AVAudioSession 非アクティブ化を同一ロック下で不可分に実行する。
  func releaseAndDeactivate(_ current: Owner, deactivate: () throws -> Void) rethrows -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard owner == current else { return false }
    owner = .none
    try deactivate()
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
final class AmbientSoundClassifier: NSObject {
  static let shared = AmbientSoundClassifier()

  private struct PingPongSlot {
    var buffer: AVAudioPCMBuffer?
    var formatKey: String = ""
    var inUse: Bool = false
  }

  private let broadcaster = LockedStreamBroadcaster<AmbientSoundEventDto>()
  private let analysisQueue = DispatchQueue(label: "ai_bot.sound_analysis", qos: .utility)
  private let stateLock = NSLock()
  private var enabled = true
  private var liveSpeechSuppressed = false
  private var sfxSuppressed = false
  private var thermalPaused = false
  private var poolSlots: [PingPongSlot] = [PingPongSlot(), PingPongSlot()]
  private var lastEmitByCategory: [String: CFAbsoluteTime] = [:]
  private var lastAnyEmit: CFAbsoluteTime = 0

  private var isEffectivelySuppressedLocked: Bool {
    liveSpeechSuppressed || sfxSuppressed || thermalPaused
  }

  private var streamAnalyzer: AnyObject?
  private var activeFormatKey: String = ""
  private var currentSampleTime: AVAudioFramePosition = 0
  private var resultObserver: AnyObject?

  func makeStream() -> AsyncThrowingStream<AmbientSoundEventDto, Error> {
    broadcaster.makeStream()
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
    let shouldReset: Bool
    stateLock.lock()
    let wasSuppressed = isEffectivelySuppressedLocked
    liveSpeechSuppressed = isSuppressed
    let nowSuppressed = isEffectivelySuppressedLocked
    shouldReset = wasSuppressed && !nowSuppressed
    stateLock.unlock()
    if shouldReset {
      analysisQueue.async { [weak self] in
        self?.resetAnalyzerLocked()
      }
    }
  }

  func setSfxSuppressed(_ isSuppressed: Bool) {
    let shouldReset: Bool
    stateLock.lock()
    let wasSuppressed = isEffectivelySuppressedLocked
    sfxSuppressed = isSuppressed
    let nowSuppressed = isEffectivelySuppressedLocked
    shouldReset = wasSuppressed && !nowSuppressed
    stateLock.unlock()
    if shouldReset {
      analysisQueue.async { [weak self] in
        self?.resetAnalyzerLocked()
      }
    }
  }

  func setThermalPaused(_ isPaused: Bool) {
    let shouldReset: Bool
    stateLock.lock()
    let wasSuppressed = isEffectivelySuppressedLocked
    let changed = (thermalPaused != isPaused)
    thermalPaused = isPaused
    let nowSuppressed = isEffectivelySuppressedLocked
    shouldReset = (changed && isPaused) || (wasSuppressed && !nowSuppressed)
    stateLock.unlock()
    if shouldReset {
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

    var acquiredSlotIdx: Int?
    var slotBuffer: AVAudioPCMBuffer?
    var slotFmtKey = ""
    stateLock.lock()
    if enabled && !isEffectivelySuppressedLocked,
      let idx = poolSlots.firstIndex(where: { !$0.inUse })
    {
      poolSlots[idx].inUse = true
      acquiredSlotIdx = idx
      slotBuffer = poolSlots[idx].buffer
      slotFmtKey = poolSlots[idx].formatKey
    }
    stateLock.unlock()
    guard let slotIdx = acquiredSlotIdx else { return }

    let fmtKey = Self.formatKey(for: buffer.format)
    let targetBuffer: AVAudioPCMBuffer
    var reallocated = false
    if let existing = slotBuffer,
      slotFmtKey == fmtKey,
      existing.frameCapacity >= buffer.frameLength
    {
      targetBuffer = existing
    } else {
      let capacity = max(buffer.frameLength, 4096)
      guard let created = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: capacity) else {
        stateLock.lock()
        poolSlots[slotIdx].inUse = false
        stateLock.unlock()
        return
      }
      targetBuffer = created
      reallocated = true
    }

    guard Self.copyBufferContents(from: buffer, to: targetBuffer) else {
      stateLock.lock()
      if reallocated {
        poolSlots[slotIdx].buffer = targetBuffer
        poolSlots[slotIdx].formatKey = fmtKey
      }
      poolSlots[slotIdx].inUse = false
      stateLock.unlock()
      return
    }

    if reallocated {
      stateLock.lock()
      poolSlots[slotIdx].buffer = targetBuffer
      poolSlots[slotIdx].formatKey = fmtKey
      stateLock.unlock()
    }

    analysisQueue.async { [weak self] in
      guard let self else { return }
      defer {
        self.stateLock.lock()
        self.poolSlots[slotIdx].inUse = false
        self.stateLock.unlock()
      }
      if #available(iOS 15.0, *) {
        self.analyzeCopiedBufferLocked(targetBuffer)
      }
    }
  }

  private func resetAnalyzerLocked() {
    if #available(iOS 15.0, *), let analyzer = streamAnalyzer as? SNAudioStreamAnalyzer {
      analyzer.removeAllRequests()
    }
    resultObserver = nil
    streamAnalyzer = nil
    activeFormatKey = ""
    currentSampleTime = 0
  }

  @available(iOS 15.0, *)
  private func analyzeCopiedBufferLocked(_ buffer: AVAudioPCMBuffer) {
    stateLock.lock()
    let active = enabled && !isEffectivelySuppressedLocked
    stateLock.unlock()
    guard active else { return }

    autoreleasepool {
      let fmt = buffer.format
      let fmtKey = Self.formatKey(for: fmt)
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

    broadcaster.send(
      AmbientSoundEventDto(
        identifier: identifier,
        category: mapped,
        confidence: confidence
      )
    )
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

  private static func formatKey(for fmt: AVAudioFormat) -> String {
    "\(fmt.sampleRate)_\(fmt.channelCount)_\(fmt.commonFormat.rawValue)_\(fmt.isInterleaved)"
  }

  private static func copyBufferContents(from src: AVAudioPCMBuffer, to dst: AVAudioPCMBuffer) -> Bool {
    guard dst.frameCapacity >= src.frameLength else { return false }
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
      return true
    }
    if let srcInt16 = src.int16ChannelData, let dstInt16 = dst.int16ChannelData {
      if src.format.isInterleaved {
        memcpy(dstInt16[0], srcInt16[0], frames * channels * MemoryLayout<Int16>.size)
      } else {
        for c in 0..<channels {
          memcpy(dstInt16[c], srcInt16[c], frames * MemoryLayout<Int16>.size)
        }
      }
      return true
    }
    return false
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

  private struct FaceSample {
    let observation: VNFeaturePrintObservation
    let archivedData: Data
  }

  private let lock = NSLock()
  private let ioQueue = DispatchQueue(label: "ai_bot.face_id.io", qos: .utility)
  private let maxPeople = 12
  private let maxSamplesPerPerson = 5
  private var samplesByName: [String: [FaceSample]] = [:]
  private var activeRevision: Int = 0
  // ioQueue 専用
  private var loadedFromDisk = false

  private static var currentOSRevision: Int {
    if #available(iOS 17.0, *) {
      return VNGenerateImageFeaturePrintRequestRevision2
    } else {
      return VNGenerateImageFeaturePrintRequestRevision1
    }
  }

  static func sanitizePersonName(_ raw: String) -> String {
    let replaced = raw.replacingOccurrences(
      of: "[\\r\\n\\t]+",
      with: " ",
      options: .regularExpression
    )
    let control = CharacterSet.controlCharacters
    let scalars = replaced.unicodeScalars.filter { !control.contains($0) }
    let cleaned = String(String.UnicodeScalarView(scalars))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { return "" }
    return String(cleaned.unicodeScalars.prefix(24))
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private init() {
    ioQueue.async { [weak self] in
      self?.ensureLoadedOnIoQueue()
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

  func enrolledNames(completion: @escaping ([String]) -> Void) {
    ioQueue.async { [weak self] in
      guard let self else {
        completion([])
        return
      }
      self.ensureLoadedOnIoQueue()
      completion(self.enrolledNames())
    }
  }

  func deletePerson(name: String, completion: (([String]) -> Void)? = nil) {
    ioQueue.async { [weak self] in
      guard let self else {
        completion?([])
        return
      }
      self.ensureLoadedOnIoQueue()
      self.lock.lock()
      self.samplesByName.removeValue(forKey: name)
      if self.samplesByName.isEmpty {
        self.activeRevision = 0
      }
      let remaining = self.samplesByName.keys.sorted()
      let snapshot = self.samplesByName
      let revSnapshot = self.activeRevision
      self.lock.unlock()

      if snapshot.isEmpty {
        self.removeStoreFileOnIoQueue()
      } else {
        _ = self.writeStoreToDiskOnIoQueue(revision: revSnapshot, snapshot: snapshot)
      }
      completion?(remaining)
    }
  }

  func clearAll(completion: (() -> Void)? = nil) {
    ioQueue.async { [weak self] in
      guard let self else {
        completion?()
        return
      }
      self.ensureLoadedOnIoQueue()
      self.lock.lock()
      self.samplesByName.removeAll()
      self.activeRevision = 0
      self.lock.unlock()

      self.removeStoreFileOnIoQueue()
      completion?()
    }
  }

  /// 特徴量抽出・アーカイブは呼び出し元バックグラウンドキュー（encodeQueue 等）で実施し、
  /// 状態更新とディスク永続化は ioQueue 上で直列実行する。失敗時はメモリをロールバックして nil を返す。
  func enroll(name rawName: String, in cgImage: CGImage, faceBox: CGRect) -> (sampleCount: Int, names: [String])? {
    let name = Self.sanitizePersonName(rawName)
    guard !name.isEmpty else { return nil }
    guard let obs = computeFeaturePrint(in: cgImage, faceBox: faceBox),
      let archivedBlob = try? NSKeyedArchiver.archivedData(
        withRootObject: obs,
        requiringSecureCoding: true
      )
    else {
      return nil
    }
    let sample = FaceSample(observation: obs, archivedData: archivedBlob)

    return ioQueue.sync {
      ensureLoadedOnIoQueue()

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
      list.append(sample)
      if list.count > maxSamplesPerPerson {
        list.removeFirst(list.count - maxSamplesPerPerson)
      }
      samplesByName[name] = list
      let newCount = list.count
      let names = samplesByName.keys.sorted()
      let snapshot = samplesByName
      let revSnapshot = activeRevision
      lock.unlock()

      let saved = writeStoreToDiskOnIoQueue(revision: revSnapshot, snapshot: snapshot)
      if !saved {
        lock.lock()
        samplesByName = prevSamples
        activeRevision = prevRevision
        lock.unlock()
        return nil
      }
      return (sampleCount: newCount, names: names)
    }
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
        guard sample.observation.requestRevision == query.requestRevision else { continue }
        var dist: Float = .greatestFiniteMagnitude
        do {
          try query.computeDistance(&dist, to: sample.observation)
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

  private func removeStoreFileOnIoQueue() {
    try? FileManager.default.removeItem(at: Self.storeFileURL())
  }

  private func writeStoreToDiskOnIoQueue(
    revision: Int,
    snapshot: [String: [FaceSample]]
  ) -> Bool {
    var encodedEntries: [String: [Data]] = [:]
    for (name, list) in snapshot {
      let blobs = list.map(\.archivedData)
      if !blobs.isEmpty {
        encodedEntries[name] = blobs
      }
    }
    let payload = PersistedStore(revision: revision, entries: encodedEntries)
    do {
      let data = try JSONEncoder().encode(payload)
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

  private func ensureLoadedOnIoQueue() {
    guard !loadedFromDisk else { return }
    loadedFromDisk = true

    guard let data = try? Data(contentsOf: Self.storeFileURL()),
      let payload = try? JSONDecoder().decode(PersistedStore.self, from: data)
    else {
      return
    }

    let osRev = Self.currentOSRevision
    var restored: [String: [FaceSample]] = [:]
    var needsPrunePersist = false

    if payload.revision != osRev {
      needsPrunePersist = true
    } else {
      for (name, blobs) in payload.entries {
        let sampleList = blobs.compactMap { blob -> FaceSample? in
          guard let obs = try? NSKeyedUnarchiver.unarchivedObject(
            ofClass: VNFeaturePrintObservation.self,
            from: blob
          ),
            obs.requestRevision == osRev
          else {
            return nil
          }
          return FaceSample(observation: obs, archivedData: blob)
        }
        if sampleList.count != blobs.count {
          needsPrunePersist = true
        }
        if !sampleList.isEmpty {
          restored[name] = sampleList
        }
      }
    }

    lock.lock()
    activeRevision = restored.isEmpty ? 0 : osRev
    samplesByName = restored
    lock.unlock()

    if needsPrunePersist {
      if restored.isEmpty {
        removeStoreFileOnIoQueue()
      } else {
        _ = writeStoreToDiskOnIoQueue(revision: osRev, snapshot: restored)
      }
    }
  }
}
