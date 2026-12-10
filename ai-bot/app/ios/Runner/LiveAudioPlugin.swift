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

final class LiveAudioPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let audioQueue = DispatchQueue(label: "ai_bot.audio.engine")
  private var audioEngine: AVAudioEngine?
  private var playerNode: AVAudioPlayerNode?
  private var playFormat: AVAudioFormat?
  private var activeTapConverter: TapAudioConverter?
  private var configChangeObserver: NSObjectProtocol?
  private var sessionObservers: [NSObjectProtocol] = []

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

  private var eventSink: FlutterEventSink?

  override init() {
    super.init()
    let nc = NotificationCenter.default
    sessionObservers.append(
      nc.addObserver(
        forName: AVAudioSession.interruptionNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] note in
        guard let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: typeValue),
          type == .ended
        else { return }
        self?.audioQueue.async {
          guard let self = self, self.isCapturing, self.audioEngine?.isRunning != true else {
            return
          }
          self.teardownEngineLocked()
          do {
            try self.ensureEngineStarted()
          } catch {
            NSLog(
              "[LiveAudioPlugin] Failed to restart after interruption: %@",
              error.localizedDescription
            )
          }
        }
      }
    )
    sessionObservers.append(
      nc.addObserver(
        forName: AVAudioSession.routeChangeNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] _ in
        self?.audioQueue.async {
          guard let self = self, self.isCapturing, self.audioEngine?.isRunning != true else {
            return
          }
          self.teardownEngineLocked()
          do {
            try self.ensureEngineStarted()
          } catch {
            NSLog(
              "[LiveAudioPlugin] Failed to restart after route change: %@",
              error.localizedDescription
            )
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
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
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

  private func teardownEngineLocked() {
    if let obs = configChangeObserver {
      NotificationCenter.default.removeObserver(obs)
      configChangeObserver = nil
    }
    activeTapConverter?.invalidate()
    activeTapConverter = nil
    playerNode?.stop()
    if let engine = audioEngine {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
    }
    audioEngine = nil
    playerNode = nil
    playFormat = nil
  }

  private func ensureEngineStarted() throws {
    if let engine = audioEngine, engine.isRunning {
      return
    }
    teardownEngineLocked()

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
    var tapInstalled = false

    do {
      let inputNode = engine.inputNode
      try inputNode.setVoiceProcessingEnabled(true)
      inputNode.isVoiceProcessingBypassed = false
      inputNode.isVoiceProcessingAGCEnabled = true

      let player = AVAudioPlayerNode()
      let playbackFmt = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 24000,
        channels: 1,
        interleaved: false
      )!

      engine.attach(player)
      engine.connect(player, to: engine.mainMixerNode, format: playbackFmt)
      _ = engine.outputNode

      let hwFormat = inputNode.outputFormat(forBus: 0)
      guard hwFormat.sampleRate > 0 && hwFormat.channelCount > 0 else {
        throw NSError(
          domain: "LiveAudioPlugin",
          code: -1,
          userInfo: [
            NSLocalizedDescriptionKey:
              "マイク入力フォーマットが無効です（マイク権限を確認してください）",
          ]
        )
      }

      inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) {
        [weak self, tapConverter] buffer, _ in
        guard let self = self, self.isCapturing,
          let pcmData = tapConverter.convertToPcm16k(buffer)
        else { return }
        DispatchQueue.main.async { [weak self] in
          self?.eventSink?(FlutterStandardTypedData(bytes: pcmData))
        }
      }
      tapInstalled = true

      engine.prepare()
      try engine.start()
      player.play()

      audioEngine = engine
      playerNode = player
      playFormat = playbackFmt
      activeTapConverter = tapConverter

      configChangeObserver = NotificationCenter.default.addObserver(
        forName: .AVAudioEngineConfigurationChange,
        object: engine,
        queue: nil
      ) { [weak self, weak engine] _ in
        self?.audioQueue.async {
          guard let self = self,
            let observedEngine = engine,
            self.audioEngine === observedEngine,
            self.isCapturing
          else { return }
          if !observedEngine.isRunning {
            self.teardownEngineLocked()
            do {
              try self.ensureEngineStarted()
            } catch {
              NSLog(
                "[LiveAudioPlugin] Failed to restart after config change: %@",
                error.localizedDescription
              )
            }
          }
        }
      }
    } catch {
      tapConverter.invalidate()
      if tapInstalled {
        engine.inputNode.removeTap(onBus: 0)
      }
      engine.stop()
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
      try? AVAudioSession.sharedInstance().setActive(
        false,
        options: .notifyOthersOnDeactivation
      )
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func playPcm24k(data: Data, result: @escaping FlutterResult) {
    audioQueue.async { [weak self] in
      guard let self = self else { return }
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
      let sampleCount = data.count / MemoryLayout<Int16>.size
      guard sampleCount > 0,
        let pcmBuffer = AVAudioPCMBuffer(
          pcmFormat: fmt,
          frameCapacity: AVAudioFrameCount(sampleCount)
        ),
        let floatData = pcmBuffer.floatChannelData?[0]
      else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      pcmBuffer.frameLength = AVAudioFrameCount(sampleCount)
      data.withUnsafeBytes { rawPtr in
        guard let int16Ptr = rawPtr.bindMemory(to: Int16.self).baseAddress else { return }
        for i in 0..<sampleCount {
          floatData[i] = Float(int16Ptr[i]) / 32768.0
        }
      }
      if !player.isPlaying {
        player.play()
      }
      player.scheduleBuffer(pcmBuffer)
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func clearPlayback(result: @escaping FlutterResult) {
    audioQueue.async { [weak self] in
      guard let engine = self?.audioEngine, let player = self?.playerNode else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      player.stop()
      if engine.isRunning {
        player.play()
      }
      DispatchQueue.main.async { result(nil) }
    }
  }
}
