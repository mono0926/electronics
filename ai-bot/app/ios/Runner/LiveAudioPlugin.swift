import AVFoundation
import Flutter
import UIKit

final class LiveAudioPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let audioQueue = DispatchQueue(label: "ai_bot.audio.engine")
  private var audioEngine: AVAudioEngine?
  private var playerNode: AVAudioPlayerNode?
  private var playFormat: AVAudioFormat?
  private var converter: AVAudioConverter?
  private var targetInputFormat: AVAudioFormat?

  private var isCapturing = false
  private var eventSink: FlutterEventSink?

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

  private func ensureEngineStarted() throws {
    if let engine = audioEngine, engine.isRunning {
      return
    }

    let session = AVAudioSession.sharedInstance()
    try session.setCategory(
      .playAndRecord,
      mode: .voiceChat,
      options: [.defaultToSpeaker, .allowBluetoothA2DP, .allowBluetooth]
    )
    try session.setPreferredSampleRate(16000)
    try session.setActive(true)
    try? session.overrideOutputAudioPort(.speaker)

    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    let playbackFmt = AVAudioFormat(
      commonFormat: .pcmFormatFloat32,
      sampleRate: 24000,
      channels: 1,
      interleaved: false
    )!

    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: playbackFmt)

    let inputNode = engine.inputNode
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
    let outFmt = AVAudioFormat(
      commonFormat: .pcmFormatInt16,
      sampleRate: 16000,
      channels: 1,
      interleaved: true
    )!

    converter = AVAudioConverter(from: hwFormat, to: outFmt)
    targetInputFormat = outFmt

    inputNode.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) {
      [weak self] buffer, _ in
      self?.processMicBuffer(buffer)
    }

    try engine.start()
    player.play()

    audioEngine = engine
    playerNode = player
    playFormat = playbackFmt
  }

  private func processMicBuffer(_ buffer: AVAudioPCMBuffer) {
    guard isCapturing, let conv = converter, let outFmt = targetInputFormat else { return }
    let ratio = outFmt.sampleRate / max(buffer.format.sampleRate, 1.0)
    let outFrameCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
    guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: outFrameCapacity)
    else { return }

    var inputProvided = false
    var convError: NSError?
    conv.convert(to: outBuffer, error: &convError) { _, outStatus in
      if inputProvided {
        outStatus.pointee = .noDataNow
        return nil
      }
      inputProvided = true
      outStatus.pointee = .haveData
      return buffer
    }

    guard convError == nil, outBuffer.frameLength > 0,
      let channelData = outBuffer.int16ChannelData
    else { return }

    let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
    let pcmData = Data(bytes: channelData[0], count: byteCount)
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(FlutterStandardTypedData(bytes: pcmData))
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
      self.playerNode?.stop()
      if let engine = self.audioEngine {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
      }
      self.audioEngine = nil
      self.playerNode = nil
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
      guard let player = self.playerNode, let fmt = self.playFormat else {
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
      guard let player = self?.playerNode else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      player.stop()
      player.play()
      DispatchQueue.main.async { result(nil) }
    }
  }
}
