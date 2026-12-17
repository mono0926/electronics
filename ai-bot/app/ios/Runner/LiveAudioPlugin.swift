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

final class LiveAudioPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let audioQueue = DispatchQueue(label: "ai_bot.audio.engine")
  private let audioQueueKey = DispatchSpecificKey<UInt8>()
  private var audioEngine: AVAudioEngine?
  private var playerNode: AVAudioPlayerNode?
  private var playFormat: AVAudioFormat?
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
      teardownEngineLocked()
    } else {
      audioQueue.sync {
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

  private func teardownEngineLocked() {
    restartWorkItem?.cancel()
    restartWorkItem = nil
    playbackScheduleEpoch &+= 1
    pendingScheduledBuffers = 0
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
        if engine.isRunning {
          engine.stop()
        }
        self.playerNode?.removeTap(onBus: 0)
        engine.inputNode.removeTap(onBus: 0)
        engine.reset()
      } else {
        self.playerNode?.stop()
        self.playerNode?.removeTap(onBus: 0)
      }
    }
    audioEngine = nil
    playerNode = nil
    playFormat = nil
    outputLevelHandler.advanceEpochAndReset()
  }

  private func ensureEngineStarted() throws {
    if let engine = audioEngine, engine.isRunning {
      return
    }
    teardownEngineLocked()
    isConfiguringSession = true
    defer { isConfiguringSession = false }

    AudioSessionCoordinator.shared.forceAcquireLiveAudio()
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(
      .playAndRecord,
      mode: .videoChat,
      options: [.defaultToSpeaker, .allowBluetoothHFP]
    )
    try session.setPreferredSampleRate(48000)
    try session.setPreferredIOBufferDuration(0.02)
    try session.setActive(true)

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

    do {
      let inputNode = engine.inputNode
      try inputNode.setVoiceProcessingEnabled(true)
      inputNode.isVoiceProcessingBypassed = false
      inputNode.isVoiceProcessingAGCEnabled = true

      let player = AVAudioPlayerNode()
      createdPlayer = player
      let playbackFmt = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 24000,
        channels: 1,
        interleaved: false
      )!

      var hwFormat: AVAudioFormat!
      try ObjCGuard.run("setupAudioGraph") {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playbackFmt)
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
          guard let self = self, self.isCapturing,
            let pcmData = tapConverter.convertToPcm16k(buffer)
          else { return }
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
      }

      audioEngine = engine
      playerNode = player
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
        if !self.isCapturing, AudioSessionCoordinator.shared.release(.liveAudio) {
          try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
          )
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
      self.teardownEngineLocked()
      if AudioSessionCoordinator.shared.release(.liveAudio) {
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
        do {
          try ObjCGuard.run("schedulePcmBuffer") {
            if !player.isPlaying {
              player.play()
            }
            player.scheduleBuffer(pcmBuffer) { [weak self] in
              self?.audioQueue.async {
                guard let self = self, self.playbackScheduleEpoch == expectedEpoch else { return }
                self.pendingScheduledBuffers = max(0, self.pendingScheduledBuffers - 1)
              }
            }
          }
        } catch {
          if self.playbackScheduleEpoch == expectedEpoch {
            self.pendingScheduledBuffers = max(0, self.pendingScheduledBuffers - 1)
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
}
