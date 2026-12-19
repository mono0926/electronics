import AVFoundation
import Flutter
import UIKit

private final class TapAudioConverter {
  let outputFormat: AVAudioFormat
  private var converter: AVAudioConverter?
  private var converterInputFormat: AVAudioFormat?
  private var monoFormat: AVAudioFormat?
  private let activeLock = NSLock()
  private var _isActive = true

  init(outputFormat: AVAudioFormat) {
    self.outputFormat = outputFormat
  }

  var isActive: Bool {
    activeLock.lock()
    defer { activeLock.unlock() }
    return _isActive
  }

  func invalidate() {
    activeLock.lock()
    _isActive = false
    activeLock.unlock()
  }

  func convertToPcm16k(_ buffer: AVAudioPCMBuffer) -> Data? {
    return autoreleasepool {
      guard isActive, buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return nil }

      let sourceBuffer: AVAudioPCMBuffer
      if buffer.format.channelCount > 1,
        let srcFloat = buffer.floatChannelData?[0]
      {
        if monoFormat == nil || monoFormat?.sampleRate != buffer.format.sampleRate {
          monoFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: buffer.format.sampleRate,
            channels: 1,
            interleaved: false
          )
        }
        if let monoFmt = monoFormat,
          let monoBuf = AVAudioPCMBuffer(pcmFormat: monoFmt, frameCapacity: buffer.frameLength),
          let dstFloat = monoBuf.floatChannelData?[0]
        {
          let frames = Int(buffer.frameLength)
          monoBuf.frameLength = buffer.frameLength
          if buffer.format.isInterleaved {
            let stride = Int(buffer.format.channelCount)
            for i in 0..<frames {
              dstFloat[i] = srcFloat[i * stride]
            }
          } else {
            memcpy(dstFloat, srcFloat, frames * MemoryLayout<Float>.size)
          }
          sourceBuffer = monoBuf
        } else {
          sourceBuffer = buffer
        }
      } else {
        sourceBuffer = buffer
      }

      if converter == nil || converterInputFormat != sourceBuffer.format {
        converter = AVAudioConverter(from: sourceBuffer.format, to: outputFormat)
        converterInputFormat = sourceBuffer.format
      }
      guard let conv = converter else { return nil }

      let ratio = outputFormat.sampleRate / sourceBuffer.format.sampleRate
      let outFrameCapacity = AVAudioFrameCount(ceil(Double(sourceBuffer.frameLength) * ratio)) + 64
      guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outFrameCapacity)
      else { return nil }

      var inputProvided = false
      var convError: NSError?
      conv.convert(to: outBuffer, error: &convError) { _, outStatus in
        if inputProvided {
          outStatus.pointee = .noDataNow
          return nil
        }
        inputProvided = true
        outStatus.pointee = .haveData
        return sourceBuffer
      }

      guard isActive, convError == nil, outBuffer.frameLength > 0,
        let channelData = outBuffer.int16ChannelData
      else { return nil }

      let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
      return Data(bytes: channelData[0], count: byteCount)
    }
  }
}

private final class TapLevelMonitor {
  private let lock = NSLock()
  private var _isActive = true
  private var epoch: UInt64
  private var lastSentTime: CFAbsoluteTime = 0
  private var lastSentLevel: Double = 0

  init(epoch: UInt64) {
    self.epoch = epoch
  }

  func invalidate() {
    lock.lock()
    _isActive = false
    lastSentLevel = 0
    lock.unlock()
  }

  func reset(epoch nextEpoch: UInt64) {
    lock.lock()
    epoch = nextEpoch
    lastSentLevel = 0
    lastSentTime = 0
    lock.unlock()
  }

  func computeLevelIfDue(_ buffer: AVAudioPCMBuffer) -> (Double, UInt64)? {
    lock.lock()
    let active = _isActive
    lock.unlock()
    guard active, buffer.frameLength > 0, let ptr = buffer.floatChannelData?[0] else {
      return nil
    }

    let frames = Int(buffer.frameLength)
    var sumSq: Float = 0
    for i in 0..<frames {
      let sample = ptr[i]
      sumSq += sample * sample
    }
    let rms = sqrt(sumSq / Float(frames))
    let normalized = rms < 0.012 ? 0.0 : min(1.0, Double(rms) * 5.0)

    let now = CFAbsoluteTimeGetCurrent()
    lock.lock()
    defer { lock.unlock() }
    guard _isActive else { return nil }
    let becameSilent = normalized == 0.0 && lastSentLevel > 0.0
    if becameSilent || (now - lastSentTime >= 0.033 && abs(normalized - lastSentLevel) >= 0.02) {
      lastSentTime = now
      lastSentLevel = normalized
      return (normalized, epoch)
    }
    return nil
  }
}

private final class OutputLevelStreamHandler: NSObject, FlutterStreamHandler {
  private let lock = NSLock()
  private var sink: FlutterEventSink?
  private var epoch: UInt64 = 0

  func currentEpoch() -> UInt64 {
    lock.lock()
    defer { lock.unlock() }
    return epoch
  }

  @discardableResult
  func advanceEpochAndReset() -> UInt64 {
    let nextEpoch: UInt64
    lock.lock()
    epoch &+= 1
    nextEpoch = epoch
    lock.unlock()
    send(0.0, epoch: nextEpoch)
    return nextEpoch
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    lock.lock()
    sink = events
    lock.unlock()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    lock.lock()
    sink = nil
    lock.unlock()
    return nil
  }

  func send(_ level: Double, epoch expectedEpoch: UInt64) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.lock.lock()
      let matches = self.epoch == expectedEpoch
      let currentSink = self.sink
      self.lock.unlock()
      if matches {
        currentSink?(level)
      }
    }
  }
}

private enum RobotSoundSynthesizer {
  struct ToneNote {
    let startHz: Double
    let endHz: Double
    let durationSec: Double
    let gain: Double
  }

  static func renderBuffer(
    effect: String,
    persona: String,
    format: AVAudioFormat
  ) -> (buffer: AVAudioPCMBuffer, totalDurationSec: Double)? {
    return renderNotes(notesForEffect(effect), persona: persona, format: format)
  }

  static func renderCustomBuffer(
    rawNotes: [[String: Any]],
    persona: String,
    format: AVAudioFormat
  ) -> (buffer: AVAudioPCMBuffer, totalDurationSec: Double)? {
    var notes: [ToneNote] = []
    for item in rawNotes.prefix(12) {
      let rawStart = (item["startHz"] as? NSNumber)?.doubleValue ?? 523.25
      let rawEnd = (item["endHz"] as? NSNumber)?.doubleValue ?? rawStart
      let rawDur = (item["durationSec"] as? NSNumber)?.doubleValue ?? 0.12
      let rawGain = (item["gain"] as? NSNumber)?.doubleValue ?? 0.85
      let startHz = rawStart <= 1.0 ? 0.0 : max(120.0, min(2400.0, rawStart))
      let endHz = startHz <= 1.0 ? 0.0 : max(120.0, min(2400.0, rawEnd))
      let durSec = max(0.025, min(1.0, rawDur))
      let gain = max(0.0, min(1.0, rawGain))
      notes.append(
        ToneNote(startHz: startHz, endHz: endHz, durationSec: durSec, gain: gain)
      )
    }
    guard !notes.isEmpty else { return nil }
    return renderNotes(notes, persona: persona, format: format)
  }

  private static func renderNotes(
    _ notes: [ToneNote],
    persona: String,
    format: AVAudioFormat
  ) -> (buffer: AVAudioPCMBuffer, totalDurationSec: Double)? {
    let sampleRate = format.sampleRate
    guard sampleRate > 0 else { return nil }

    let (pitchScale, harmonic2, harmonic3) = personaVoiceColor(persona)
    let totalDuration = notes.reduce(0.0) { $0 + $1.durationSec }
    let frameCount = Int((totalDuration * sampleRate).rounded())
    guard frameCount > 0,
      let buffer = AVAudioPCMBuffer(
        pcmFormat: format,
        frameCapacity: AVAudioFrameCount(frameCount)
      ),
      let ch = buffer.floatChannelData?[0]
    else {
      return nil
    }
    buffer.frameLength = AVAudioFrameCount(frameCount)

    var cursor = 0
    for note in notes {
      let nFrames = max(1, Int((note.durationSec * sampleRate).rounded()))
      let attackFrames = max(1, Int(0.012 * sampleRate))
      let releaseFrames = max(1, Int(0.035 * sampleRate))
      var phase = 0.0
      for i in 0..<nFrames {
        guard cursor < frameCount else { break }
        let tNorm = Double(i) / Double(max(1, nFrames - 1))
        let freq = (note.startHz + (note.endHz - note.startHz) * tNorm) * pitchScale
        if freq <= 1.0 {
          ch[cursor] = 0.0
          cursor += 1
          continue
        }
        phase += 2.0 * Double.pi * freq / sampleRate

        var env = 1.0
        if i < attackFrames {
          env = 0.5 * (1.0 - cos(Double.pi * Double(i) / Double(attackFrames)))
        } else if i > nFrames - releaseFrames {
          let rem = max(0, nFrames - i)
          env = 0.5 * (1.0 - cos(Double.pi * Double(rem) / Double(releaseFrames)))
        }

        let wave =
          sin(phase)
          + harmonic2 * sin(phase * 2.0)
          + harmonic3 * sin(phase * 3.0)
        ch[cursor] = Float(wave * env * note.gain * 0.26)
        cursor += 1
      }
    }
    while cursor < frameCount {
      ch[cursor] = 0.0
      cursor += 1
    }
    return (buffer, totalDuration)
  }

  private static func personaVoiceColor(_ persona: String) -> (Double, Double, Double) {
    switch persona {
    case "cat":
      return (1.28, 0.22, 0.08)
    case "oneesan":
      return (0.98, 0.14, 0.03)
    case "dog":
      return (1.12, 0.28, 0.10)
    default: // kaomoji
      return (1.18, 0.32, 0.18)
    }
  }

  private static func notesForEffect(_ effect: String) -> [ToneNote] {
    switch effect {
    case "greet":
      return [
        ToneNote(startHz: 523.25, endHz: 560.0, durationSec: 0.09, gain: 0.9),
        ToneNote(startHz: 659.25, endHz: 783.99, durationSec: 0.13, gain: 1.0),
      ]
    case "happy":
      return [
        ToneNote(startHz: 587.33, endHz: 587.33, durationSec: 0.08, gain: 0.9),
        ToneNote(startHz: 739.99, endHz: 739.99, durationSec: 0.08, gain: 0.95),
        ToneNote(startHz: 880.00, endHz: 987.77, durationSec: 0.14, gain: 1.0),
      ]
    case "curious":
      return [
        ToneNote(startHz: 460.0, endHz: 680.0, durationSec: 0.16, gain: 0.9),
        ToneNote(startHz: 0.0, endHz: 0.0, durationSec: 0.04, gain: 0.0),
        ToneNote(startHz: 560.0, endHz: 790.0, durationSec: 0.14, gain: 0.85),
      ]
    case "purr_chime":
      return [
        ToneNote(startHz: 440.0, endHz: 493.88, durationSec: 0.12, gain: 0.8),
        ToneNote(startHz: 659.25, endHz: 659.25, durationSec: 0.16, gain: 0.85),
      ]
    case "surprised":
      return [
        ToneNote(startHz: 420.0, endHz: 980.0, durationSec: 0.14, gain: 1.0),
        ToneNote(startHz: 980.0, endHz: 1120.0, durationSec: 0.08, gain: 0.9),
      ]
    case "shy":
      return [
        ToneNote(startHz: 659.25, endHz: 620.0, durationSec: 0.10, gain: 0.8),
        ToneNote(startHz: 587.33, endHz: 698.46, durationSec: 0.14, gain: 0.85),
      ]
    case "sleepy":
      return [
        ToneNote(startHz: 523.25, endHz: 415.0, durationSec: 0.22, gain: 0.65),
        ToneNote(startHz: 392.00, endHz: 310.0, durationSec: 0.26, gain: 0.55),
      ]
    case "gesture_ack":
      return [
        ToneNote(startHz: 698.46, endHz: 880.0, durationSec: 0.10, gain: 0.9),
      ]
    case "victory":
      return [
        ToneNote(startHz: 523.25, endHz: 523.25, durationSec: 0.08, gain: 0.9),
        ToneNote(startHz: 659.25, endHz: 659.25, durationSec: 0.08, gain: 0.95),
        ToneNote(startHz: 783.99, endHz: 783.99, durationSec: 0.09, gain: 1.0),
        ToneNote(startHz: 1046.5, endHz: 1046.5, durationSec: 0.22, gain: 1.0),
      ]
    case "tickle":
      return [
        ToneNote(startHz: 640.0, endHz: 780.0, durationSec: 0.07, gain: 0.9),
        ToneNote(startHz: 740.0, endHz: 920.0, durationSec: 0.07, gain: 0.95),
        ToneNote(startHz: 840.0, endHz: 1040.0, durationSec: 0.09, gain: 1.0),
      ]
    default:
      return [
        ToneNote(startHz: 587.33, endHz: 783.99, durationSec: 0.12, gain: 0.85),
      ]
    }
  }
}

final class LiveAudioPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let audioQueue = DispatchQueue(label: "ai_bot.audio.engine")
  private let audioQueueKey = DispatchSpecificKey<UInt8>()
  private var audioEngine: AVAudioEngine?
  private var playerNode: AVAudioPlayerNode?
  private var sfxPlayerNode: AVAudioPlayerNode?
  private var playFormat: AVAudioFormat?
  private var previewSfxEngine: AVAudioEngine?
  private var previewSfxPlayer: AVAudioPlayerNode?
  private var previewSfxStopItem: DispatchWorkItem?
  private var previewSfxOwnsSession = false
  private var sfxSuppressEpoch: UInt64 = 0
  private var pendingSfxBuffers = 0
  private var sfxScheduleEpoch: UInt64 = 0
  private var activeTapConverter: TapAudioConverter?
  private var activeLevelMonitor: TapLevelMonitor?
  private let outputLevelHandler = OutputLevelStreamHandler()
  private var configChangeObserver: NSObjectProtocol?
  private var sessionObservers: [NSObjectProtocol] = []
  private var restartWorkItem: DispatchWorkItem?
  private var isConfiguringSession = false
  private var consecutiveRestartFailures = 0
  private let maxConsecutiveRestartFailures = 4
  private var pendingScheduledBuffers = 0
  private let maxPendingScheduledBuffers = 120
  private var playbackScheduleEpoch: UInt64 = 0

  private let captureStateLock = NSLock()
  private var _isCapturing = false
  private var isCapturing: Bool {
    get {
      captureStateLock.lock()
      defer { captureStateLock.unlock() }
      return _isCapturing
    }
    set {
      captureStateLock.lock()
      _isCapturing = newValue
      captureStateLock.unlock()
    }
  }

  private let eventSink = LockedEventSink()

  override init() {
    super.init()
    audioQueue.setSpecific(key: audioQueueKey, value: 1)
    let nc = NotificationCenter.default
    sessionObservers.append(
      nc.addObserver(
        forName: AVAudioSession.interruptionNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] note in
        guard let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: typeValue)
        else { return }
        self?.audioQueue.async {
          guard let self = self, self.isCapturing else { return }
          switch type {
          case .began:
            self.restartWorkItem?.cancel()
            self.restartWorkItem = nil
            self.teardownEngineLocked()
          case .ended:
            guard !self.isConfiguringSession else { return }
            self.consecutiveRestartFailures = 0
            self.scheduleEngineRestartLocked(delaySec: 0.35, reason: "interruption_ended")
          @unknown default:
            break
          }
        }
      }
    )
    sessionObservers.append(
      nc.addObserver(
        forName: AVAudioSession.routeChangeNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] note in
        guard let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
        else { return }
        // 自前の setCategory / VoiceProcessing 有効化で発火する .categoryChange / .override 等は無視し、
        // 無限再構築ストームを防ぐ（物理デバイス着脱・スリープ復帰のみ再起動対象にする）
        guard reason == .newDeviceAvailable
          || reason == .oldDeviceUnavailable
          || reason == .wakeFromSleep
        else { return }
        self?.audioQueue.async {
          guard let self = self,
            self.isCapturing,
            !self.isConfiguringSession
          else { return }
          self.scheduleEngineRestartLocked(delaySec: 0.30, reason: "route_change(\(reason.rawValue))")
        }
      }
    )
    sessionObservers.append(
      nc.addObserver(
        forName: AVAudioSession.mediaServicesWereResetNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] _ in
        self?.audioQueue.async {
          guard let self = self else { return }
          self.teardownEngineLocked()
          if self.isCapturing {
            self.consecutiveRestartFailures = 0
            self.scheduleEngineRestartLocked(delaySec: 0.30, reason: "media_services_reset")
          }
        }
      }
    )
  }

  deinit {
    let nc = NotificationCenter.default
    if let obs = configChangeObserver {
      nc.removeObserver(obs)
      configChangeObserver = nil
    }
    for obs in sessionObservers {
      nc.removeObserver(obs)
    }
    sessionObservers.removeAll()
    if DispatchQueue.getSpecific(key: audioQueueKey) != nil {
      teardownPreviewSfxLocked()
      teardownEngineLocked()
    } else {
      audioQueue.sync {
        teardownPreviewSfxLocked()
        teardownEngineLocked()
      }
    }
    _ = AudioSessionCoordinator.shared.release(.liveAudio)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = LiveAudioPlugin()
    let methodChannel = FlutterMethodChannel(
      name: "ai_bot/audio",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)

    let eventChannel = FlutterEventChannel(
      name: "ai_bot/audio_input",
      binaryMessenger: registrar.messenger()
    )
    eventChannel.setStreamHandler(instance)

    let outputLevelChannel = FlutterEventChannel(
      name: "ai_bot/audio_output_level",
      binaryMessenger: registrar.messenger()
    )
    outputLevelChannel.setStreamHandler(instance.outputLevelHandler)
  }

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

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startCapture":
      startCapture(result: result)
    case "stopCapture":
      stopCapture(result: result)
    case "playPcm24k":
      guard let typed = call.arguments as? FlutterStandardTypedData else {
        result(nil)
        return
      }
      playPcm24k(data: typed.data, result: result)
    case "clearPlayback":
      clearPlayback(result: result)
    case "playSoundEffect":
      let args = call.arguments as? [String: Any]
      let effect = args?["effect"] as? String ?? "happy"
      let persona = args?["persona"] as? String ?? "cat"
      playSoundEffect(effect: effect, persona: persona, result: result)
    case "playCustomMelody":
      let args = call.arguments as? [String: Any]
      let rawNotes = args?["notes"] as? [[String: Any]] ?? []
      let persona = args?["persona"] as? String ?? "cat"
      playCustomMelody(rawNotes: rawNotes, persona: persona, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func scheduleEngineRestartLocked(delaySec: Double, reason: String) {
    restartWorkItem?.cancel()
    guard isCapturing, !isConfiguringSession else { return }
    guard consecutiveRestartFailures < maxConsecutiveRestartFailures else {
      NSLog("[LiveAudioPlugin] Restart limit reached (%@); waiting for explicit startCapture", reason)
      return
    }
    let item = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.restartWorkItem = nil
      guard self.isCapturing, !self.isConfiguringSession else { return }
      self.teardownEngineLocked()
      do {
        try self.ensureEngineStarted()
        self.consecutiveRestartFailures = 0
      } catch {
        self.consecutiveRestartFailures += 1
        NSLog(
          "[LiveAudioPlugin] Failed to restart (%@ #%d): %@",
          reason,
          self.consecutiveRestartFailures,
          error.localizedDescription
        )
      }
    }
    restartWorkItem = item
    audioQueue.asyncAfter(deadline: .now() + delaySec, execute: item)
  }

  private func teardownPreviewSfxLocked(
    expectedSuppressEpoch: UInt64? = nil,
    clearSuppression: Bool = true
  ) {
    previewSfxStopItem?.cancel()
    previewSfxStopItem = nil
    try? ObjCGuard.run("teardownPreviewSfx") { [weak self] in
      guard let self = self else { return }
      self.previewSfxPlayer?.stop()
      if let eng = self.previewSfxEngine {
        if eng.isRunning {
          eng.stop()
        }
        eng.reset()
      }
    }
    previewSfxPlayer = nil
    previewSfxEngine = nil
    if previewSfxOwnsSession {
      previewSfxOwnsSession = false
      _ = AudioSessionCoordinator.shared.releaseAndDeactivate(.previewSfx) {
        try? AVAudioSession.sharedInstance().setActive(
          false,
          options: [.notifyOthersOnDeactivation]
        )
      }
    }
    if clearSuppression,
      expectedSuppressEpoch == nil || sfxSuppressEpoch == expectedSuppressEpoch
    {
      AmbientSoundClassifier.shared.setSfxSuppressed(false)
    }
  }

  private func teardownEngineLocked() {
    restartWorkItem?.cancel()
    restartWorkItem = nil
    playbackScheduleEpoch &+= 1
    pendingScheduledBuffers = 0
    pendingSfxBuffers = 0
    sfxScheduleEpoch &+= 1
    if previewSfxEngine == nil {
      sfxSuppressEpoch &+= 1
      AmbientSoundClassifier.shared.setSfxSuppressed(false)
    }
    AmbientSoundClassifier.shared.setLiveSpeechSuppressed(false)
    AmbientSoundClassifier.shared.reset()
    if let obs = configChangeObserver {
      NotificationCenter.default.removeObserver(obs)
      configChangeObserver = nil
    }
    activeTapConverter?.invalidate()
    activeTapConverter = nil
    activeLevelMonitor?.invalidate()
    activeLevelMonitor = nil
    // 先にエンジンとプレイヤーを完全停止してから removeTap することで、
    // リアルタイム音声スレッドとの破棄競合（メモリ破壊・NSException）を防止する
    try? ObjCGuard.run("teardownEngine") { [weak self] in
      guard let self = self else { return }
      if let engine = self.audioEngine {
        self.playerNode?.stop()
        self.sfxPlayerNode?.stop()
        if engine.isRunning {
          engine.stop()
        }
        self.playerNode?.removeTap(onBus: 0)
        engine.inputNode.removeTap(onBus: 0)
        engine.reset()
      } else {
        self.playerNode?.stop()
        self.sfxPlayerNode?.stop()
        self.playerNode?.removeTap(onBus: 0)
      }
    }
    audioEngine = nil
    playerNode = nil
    sfxPlayerNode = nil
    playFormat = nil
    outputLevelHandler.advanceEpochAndReset()
  }

  private func ensureEngineStarted() throws {
    if let engine = audioEngine, engine.isRunning {
      return
    }
    teardownPreviewSfxLocked()
    teardownEngineLocked()
    isConfiguringSession = true
    defer { isConfiguringSession = false }

    _ = try AudioSessionCoordinator.shared.acquireAndConfigure(.liveAudio) {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(
        .playAndRecord,
        mode: .videoChat,
        options: [.defaultToSpeaker, .allowBluetoothHFP]
      )
      try session.setPreferredSampleRate(48000)
      try session.setPreferredIOBufferDuration(0.02)
      try session.setActive(true)
    }

    let engine = AVAudioEngine()
    let outFmt = AVAudioFormat(
      commonFormat: .pcmFormatInt16,
      sampleRate: 16000,
      channels: 1,
      interleaved: true
    )!
    let tapConverter = TapAudioConverter(outputFormat: outFmt)
    let levelMonitor = TapLevelMonitor(epoch: outputLevelHandler.currentEpoch())
    var tapInstalled = false
    var playerTapInstalled = false
    var createdPlayer: AVAudioPlayerNode?
    var createdSfxPlayer: AVAudioPlayerNode?

    do {
      let inputNode = engine.inputNode
      try inputNode.setVoiceProcessingEnabled(true)
      inputNode.isVoiceProcessingBypassed = false
      inputNode.isVoiceProcessingAGCEnabled = true

      let player = AVAudioPlayerNode()
      let sfxPlayer = AVAudioPlayerNode()
      sfxPlayer.volume = 0.55
      createdPlayer = player
      createdSfxPlayer = sfxPlayer
      let playbackFmt = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 24000,
        channels: 1,
        interleaved: false
      )!

      var hwFormat: AVAudioFormat!
      try ObjCGuard.run("setupAudioGraph") {
        engine.attach(player)
        engine.attach(sfxPlayer)
        engine.connect(player, to: engine.mainMixerNode, format: playbackFmt)
        engine.connect(sfxPlayer, to: engine.mainMixerNode, format: playbackFmt)
        _ = engine.outputNode
        hwFormat = inputNode.outputFormat(forBus: 0)
      }

      guard let validHwFormat = hwFormat, validHwFormat.sampleRate > 0 && validHwFormat.channelCount > 0 else {
        throw NSError(
          domain: "LiveAudioPlugin",
          code: -1,
          userInfo: [
            NSLocalizedDescriptionKey:
              "マイク入力フォーマットが無効です（マイク権限を確認してください）",
          ]
        )
      }

      try ObjCGuard.run("installInputTap") { [weak self, tapConverter] in
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) {
          buffer, _ in
          guard let self = self, self.isCapturing else { return }
          AmbientSoundClassifier.shared.analyze(buffer: buffer)
          guard let pcmData = tapConverter.convertToPcm16k(buffer) else { return }
          self.eventSink.sendOnMain(FlutterStandardTypedData(bytes: pcmData))
        }
      }
      tapInstalled = true

      try ObjCGuard.run("installPlayerTap") { [weak self, levelMonitor] in
        player.installTap(onBus: 0, bufferSize: 1024, format: nil) {
          buffer, _ in
          guard let self = self,
            let (level, epoch) = levelMonitor.computeLevelIfDue(buffer)
          else { return }
          self.outputLevelHandler.send(level, epoch: epoch)
        }
      }
      playerTapInstalled = true

      try ObjCGuard.run("prepareAudioEngine") {
        engine.prepare()
      }
      try engine.start()
      try ObjCGuard.run("startPlayerNode") {
        player.play()
        sfxPlayer.play()
      }

      audioEngine = engine
      playerNode = player
      sfxPlayerNode = sfxPlayer
      playFormat = playbackFmt
      activeTapConverter = tapConverter
      activeLevelMonitor = levelMonitor
      consecutiveRestartFailures = 0

      configChangeObserver = NotificationCenter.default.addObserver(
        forName: .AVAudioEngineConfigurationChange,
        object: engine,
        queue: nil
      ) { [weak self, weak engine] _ in
        self?.audioQueue.async {
          guard let self = self,
            let observedEngine = engine,
            self.audioEngine === observedEngine,
            self.isCapturing,
            !self.isConfiguringSession
          else { return }
          if !observedEngine.isRunning {
            self.scheduleEngineRestartLocked(delaySec: 0.30, reason: "config_change")
          }
        }
      }
    } catch {
      tapConverter.invalidate()
      levelMonitor.invalidate()
      try? ObjCGuard.run("rollbackAudioGraph") {
        createdPlayer?.stop()
        createdSfxPlayer?.stop()
        if engine.isRunning {
          engine.stop()
        }
        if playerTapInstalled {
          createdPlayer?.removeTap(onBus: 0)
        }
        if tapInstalled {
          engine.inputNode.removeTap(onBus: 0)
        }
        engine.reset()
      }
      teardownEngineLocked()
      throw error
    }
  }

  private func startCapture(result: @escaping FlutterResult) {
    audioQueue.async { [weak self] in
      guard let self = self else { return }
      do {
        try self.ensureEngineStarted()
        self.isCapturing = true
        DispatchQueue.main.async { result(true) }
      } catch {
        if !self.isCapturing {
          _ = AudioSessionCoordinator.shared.releaseAndDeactivate(.liveAudio) {
            try? AVAudioSession.sharedInstance().setActive(
              false,
              options: .notifyOthersOnDeactivation
            )
          }
        }
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "AUDIO_INIT_FAILED",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }

  private func stopCapture(result: @escaping FlutterResult) {
    audioQueue.async { [weak self] in
      guard let self = self else { return }
      self.isCapturing = false
      self.pendingSfxBuffers = 0
      self.sfxScheduleEpoch &+= 1
      self.teardownEngineLocked()
      AmbientSoundClassifier.shared.setSfxSuppressed(false)
      AmbientSoundClassifier.shared.setLiveSpeechSuppressed(false)
      AmbientSoundClassifier.shared.reset()
      _ = AudioSessionCoordinator.shared.releaseAndDeactivate(.liveAudio) {
        try? AVAudioSession.sharedInstance().setActive(
          false,
          options: .notifyOthersOnDeactivation
        )
      }
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func playPcm24k(data: Data, result: @escaping FlutterResult) {
    audioQueue.async { [weak self] in
      guard let self = self, self.isCapturing else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      do {
        try self.ensureEngineStarted()
      } catch {
        DispatchQueue.main.async { result(nil) }
        return
      }
      guard let engine = self.audioEngine, engine.isRunning,
        let player = self.playerNode, let fmt = self.playFormat
      else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      autoreleasepool {
        let sampleCount = data.count / MemoryLayout<Int16>.size
        guard sampleCount > 0,
          let pcmBuffer = AVAudioPCMBuffer(
            pcmFormat: fmt,
            frameCapacity: AVAudioFrameCount(sampleCount)
          ),
          let floatData = pcmBuffer.floatChannelData?[0]
        else {
          return
        }
        pcmBuffer.frameLength = AVAudioFrameCount(sampleCount)
        data.withUnsafeBytes { rawPtr in
          for i in 0..<sampleCount {
            let sample = rawPtr.loadUnaligned(
              fromByteOffset: i * MemoryLayout<Int16>.size,
              as: Int16.self
            )
            floatData[i] = Float(sample) / 32768.0
          }
        }
        if self.pendingScheduledBuffers >= self.maxPendingScheduledBuffers {
          try? ObjCGuard.run("overflowClearPlayback") {
            player.stop()
          }
          self.playbackScheduleEpoch &+= 1
          self.pendingScheduledBuffers = 0
        }
        let expectedEpoch = self.playbackScheduleEpoch
        self.pendingScheduledBuffers += 1
        AmbientSoundClassifier.shared.setLiveSpeechSuppressed(true)
        do {
          try ObjCGuard.run("schedulePcmBuffer") { [weak self] in
            if !player.isPlaying {
              player.play()
            }
            player.scheduleBuffer(pcmBuffer) { [weak self] in
              self?.audioQueue.async {
                guard let self = self, self.playbackScheduleEpoch == expectedEpoch else { return }
                self.pendingScheduledBuffers = max(0, self.pendingScheduledBuffers - 1)
                if self.pendingScheduledBuffers == 0 {
                  AmbientSoundClassifier.shared.setLiveSpeechSuppressed(false)
                }
              }
            }
          }
        } catch {
          if self.playbackScheduleEpoch == expectedEpoch {
            self.pendingScheduledBuffers = max(0, self.pendingScheduledBuffers - 1)
            if self.pendingScheduledBuffers == 0 {
              AmbientSoundClassifier.shared.setLiveSpeechSuppressed(false)
            }
          }
        }
      }
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func clearPlayback(result: @escaping FlutterResult) {
    audioQueue.async { [weak self] in
      guard let self = self, let engine = self.audioEngine, let player = self.playerNode else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      self.playbackScheduleEpoch &+= 1
      self.pendingScheduledBuffers = 0
      AmbientSoundClassifier.shared.setLiveSpeechSuppressed(false)
      try? ObjCGuard.run("clearPlayback") {
        player.stop()
      }
      let nextEpoch = self.outputLevelHandler.advanceEpochAndReset()
      self.activeLevelMonitor?.reset(epoch: nextEpoch)
      if engine.isRunning {
        try? ObjCGuard.run("resumePlayerAfterClear") {
          player.play()
        }
      }
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func playSoundEffect(
    effect: String,
    persona: String,
    result: @escaping FlutterResult
  ) {
    audioQueue.async { [weak self] in
      guard let self = self,
        let fmt = AVAudioFormat(
          commonFormat: .pcmFormatFloat32,
          sampleRate: 24000,
          channels: 1,
          interleaved: false
        ),
        let rendered = RobotSoundSynthesizer.renderBuffer(
          effect: effect,
          persona: persona,
          format: fmt
        )
      else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      self.playRenderedSynthLocked(rendered, format: fmt, result: result)
    }
  }

  private func playCustomMelody(
    rawNotes: [[String: Any]],
    persona: String,
    result: @escaping FlutterResult
  ) {
    audioQueue.async { [weak self] in
      guard let self = self,
        !rawNotes.isEmpty,
        let fmt = AVAudioFormat(
          commonFormat: .pcmFormatFloat32,
          sampleRate: 24000,
          channels: 1,
          interleaved: false
        ),
        let rendered = RobotSoundSynthesizer.renderCustomBuffer(
          rawNotes: rawNotes,
          persona: persona,
          format: fmt
        )
      else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      self.playRenderedSynthLocked(rendered, format: fmt, result: result)
    }
  }

  private func playRenderedSynthLocked(
    _ rendered: (buffer: AVAudioPCMBuffer, totalDurationSec: Double),
    format fmt: AVAudioFormat,
    result: @escaping FlutterResult
  ) {
      // Case A: Live Audio 稼働中は既存 VoiceProcessingIO の sfxPlayerNode へ相乗り再生
      if self.isCapturing {
        guard let engine = self.audioEngine,
          engine.isRunning,
          let sfxPlayer = self.sfxPlayerNode
        else {
          // 音声割り込み等で Live エンジンが停止中の場合は Case B へフォールスルーしない
          DispatchQueue.main.async { result(nil) }
          return
        }
        let expectedEpoch = self.sfxScheduleEpoch
        self.pendingSfxBuffers += 1
        AmbientSoundClassifier.shared.setSfxSuppressed(true)
        do {
          try ObjCGuard.run("playLiveSfx") { [weak self] in
            if !sfxPlayer.isPlaying {
              sfxPlayer.play()
            }
            sfxPlayer.scheduleBuffer(rendered.buffer) { [weak self] in
              self?.audioQueue.async {
                guard let self = self, self.sfxScheduleEpoch == expectedEpoch else { return }
                self.pendingSfxBuffers = max(0, self.pendingSfxBuffers - 1)
                if self.pendingSfxBuffers == 0 {
                  AmbientSoundClassifier.shared.setSfxSuppressed(false)
                }
              }
            }
          }
        } catch {
          if self.sfxScheduleEpoch == expectedEpoch {
            self.pendingSfxBuffers = max(0, self.pendingSfxBuffers - 1)
            if self.pendingSfxBuffers == 0 {
              AmbientSoundClassifier.shared.setSfxSuppressed(false)
            }
          }
          NSLog("[LiveAudioPlugin] Live SFX failed: %@", error.localizedDescription)
        }
        DispatchQueue.main.async { result(nil) }
        return
      }

      // Case B: Live 非稼働時は軽量一時エンジンで再生（WakeWord セッションは絶対に上書きしない）
      self.teardownPreviewSfxLocked(clearSuppression: false)
      self.sfxSuppressEpoch &+= 1
      let expectedEpoch = self.sfxSuppressEpoch
      AmbientSoundClassifier.shared.setSfxSuppressed(true)
      do {
        let acquired = try AudioSessionCoordinator.shared.acquireAndConfigure(.previewSfx) {
          let session = AVAudioSession.sharedInstance()
          try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
          try session.setActive(true)
        }
        self.previewSfxOwnsSession = acquired
      } catch {
        NSLog("[LiveAudioPlugin] Preview SFX failed: %@", error.localizedDescription)
        self.previewSfxOwnsSession = false
      }

      let tempEngine = AVAudioEngine()
      let tempPlayer = AVAudioPlayerNode()
      tempPlayer.volume = 0.65
      do {
        try ObjCGuard.run("setupPreviewSfx") {
          tempEngine.attach(tempPlayer)
          tempEngine.connect(tempPlayer, to: tempEngine.mainMixerNode, format: fmt)
          tempEngine.prepare()
        }
        try tempEngine.start()
        try ObjCGuard.run("playPreviewSfx") {
          tempPlayer.play()
          tempPlayer.scheduleBuffer(rendered.buffer, completionHandler: nil)
        }
        self.previewSfxEngine = tempEngine
        self.previewSfxPlayer = tempPlayer
        let stopItem = DispatchWorkItem { [weak self] in
          self?.teardownPreviewSfxLocked(expectedSuppressEpoch: expectedEpoch)
        }
        self.previewSfxStopItem = stopItem
        self.audioQueue.asyncAfter(
          deadline: .now() + rendered.totalDurationSec + 0.35,
          execute: stopItem
        )
      } catch {
        NSLog("[LiveAudioPlugin] Preview SFX failed: %@", error.localizedDescription)
        try? ObjCGuard.run("cleanupFailedPreviewSfx") {
          tempPlayer.stop()
          if tempEngine.isRunning {
            tempEngine.stop()
          }
          tempEngine.reset()
        }
        self.teardownPreviewSfxLocked(expectedSuppressEpoch: expectedEpoch)
      }
      DispatchQueue.main.async { result(nil) }
  }
}
