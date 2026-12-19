import AVFoundation
import Flutter
import Speech
import UIKit

@objc final class WakeWordPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let eventSink = LockedEventSink()
  private let queue = DispatchQueue(label: "ai_bot.wake_word")
  private let queueKey = DispatchSpecificKey<UInt8>()

  private var audioEngine: AVAudioEngine?
  private var speechRecognizer: SFSpeechRecognizer?
  private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
  private var recognitionTask: SFSpeechRecognitionTask?
  private var rotationTimer: DispatchSourceTimer?
  private var restartWorkItem: DispatchWorkItem?

  private var isListening = false
  private var sessionActive = false
  private var listeningEpoch: UInt64 = 0
  private let generationLock = NSLock()
  private var startGeneration: UInt64 = 0
  private var currentKeywords: [String] = []
  private var currentLocaleId = "ja-JP"
  private var consecutiveRestartFailures = 0
  private let maxRestartFailures = 5
  private var observers: [NSObjectProtocol] = []

  override init() {
    super.init()
    queue.setSpecific(key: queueKey, value: 1)
    let nc = NotificationCenter.default
    observers.append(
      nc.addObserver(
        forName: AVAudioSession.interruptionNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] note in
        self?.handleAudioInterruption(note)
      }
    )
    observers.append(
      nc.addObserver(
        forName: AVAudioSession.routeChangeNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] note in
        self?.handleRouteChange(note)
      }
    )
    observers.append(
      nc.addObserver(
        forName: AVAudioSession.mediaServicesWereResetNotification,
        object: AVAudioSession.sharedInstance(),
        queue: nil
      ) { [weak self] _ in
        self?.queue.async { [weak self] in
          guard let self else { return }
          self.cancelRecognitionTaskOnly()
          guard self.isListening, AudioSessionCoordinator.shared.currentOwner != .liveAudio else {
            return
          }
          self.consecutiveRestartFailures = 0
          self.scheduleRestart(epoch: self.listeningEpoch, delaySec: 0.35)
        }
      }
    )
    observers.append(
      nc.addObserver(
        forName: UIApplication.didBecomeActiveNotification,
        object: nil,
        queue: nil
      ) { [weak self] _ in
        self?.handleDidBecomeActive()
      }
    )
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = WakeWordPlugin()
    let methodChannel = FlutterMethodChannel(
      name: "ai_bot/wake_word",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)

    let eventChannel = FlutterEventChannel(
      name: "ai_bot/wake_word_events",
      binaryMessenger: registrar.messenger()
    )
    eventChannel.setStreamHandler(instance)

    let ambientSoundChannel = FlutterEventChannel(
      name: "ai_bot/ambient_sound_events",
      binaryMessenger: registrar.messenger()
    )
    ambientSoundChannel.setStreamHandler(AmbientSoundClassifier.shared)
  }

  deinit {
    let nc = NotificationCenter.default
    for obs in observers {
      nc.removeObserver(obs)
    }
    if DispatchQueue.getSpecific(key: queueKey) != nil {
      stopInternal(deactivateSession: false)
    } else {
      queue.sync {
        stopInternal(deactivateSession: false)
      }
    }
  }

  private func handleAudioInterruption(_ note: Notification) {
    guard let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: typeValue)
    else { return }
    queue.async { [weak self] in
      guard let self, self.isListening else { return }
      switch type {
      case .began:
        self.cancelRecognitionTaskOnly()
      case .ended:
        guard AudioSessionCoordinator.shared.currentOwner != .liveAudio else { return }
        self.consecutiveRestartFailures = 0
        self.scheduleRestart(epoch: self.listeningEpoch, delaySec: 0.4)
      @unknown default:
        break
      }
    }
  }

  private func handleRouteChange(_ note: Notification) {
    guard let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
    else { return }
    guard reason == .newDeviceAvailable
      || reason == .oldDeviceUnavailable
      || reason == .wakeFromSleep
    else { return }
    queue.async { [weak self] in
      guard let self,
        self.isListening,
        AudioSessionCoordinator.shared.currentOwner != .liveAudio
      else { return }
      self.consecutiveRestartFailures = 0
      self.scheduleRestart(epoch: self.listeningEpoch, delaySec: 0.35)
    }
  }

  private func handleDidBecomeActive() {
    queue.async { [weak self] in
      guard let self,
        self.isListening,
        AudioSessionCoordinator.shared.currentOwner != .liveAudio
      else { return }
      if self.audioEngine?.isRunning != true {
        self.consecutiveRestartFailures = 0
        self.scheduleRestart(epoch: self.listeningEpoch, delaySec: 0.3)
      }
    }
  }

  private func emitStoppedEvent(reason: String) {
    let payload: [String: String] = [
      "type": "stopped",
      "reason": reason,
    ]
    eventSink.sendOnMain(payload)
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

  private func bumpStartGeneration() -> UInt64 {
    generationLock.lock()
    defer { generationLock.unlock() }
    startGeneration &+= 1
    return startGeneration
  }

  private func currentStartGeneration() -> UInt64 {
    generationLock.lock()
    defer { generationLock.unlock() }
    return startGeneration
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP"))
      result(recognizer?.supportsOnDeviceRecognition ?? false)

    case "startListening":
      let args = call.arguments as? [String: Any]
      let keywords = (args?["keywords"] as? [String] ?? [])
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      let localeId = (args?["locale"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      let resolvedLocale = (localeId?.isEmpty == false) ? localeId! : "ja-JP"

      guard !keywords.isEmpty else {
        result(false)
        return
      }

      let gen = bumpStartGeneration()
      requestPermissionsAndStart(
        keywords: keywords,
        localeId: resolvedLocale,
        generation: gen,
        result: result
      )

    case "stopListening":
      // 権限確認・起動途中の startListening を即座に無効化し、遅れて AVAudioSession を上書きするのを防ぐ
      _ = bumpStartGeneration()
      let args = call.arguments as? [String: Any]
      let deactivateSession = args?["deactivateSession"] as? Bool ?? true
      queue.async { [weak self] in
        self?.stopInternal(deactivateSession: deactivateSession)
        DispatchQueue.main.async {
          result(nil)
        }
      }

    case "setAmbientSoundEnabled":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? true
      AmbientSoundClassifier.shared.setEnabled(enabled)
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func requestPermissionsAndStart(
    keywords: [String],
    localeId: String,
    generation: UInt64,
    result: @escaping FlutterResult
  ) {
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId))
    guard let recognizer, recognizer.supportsOnDeviceRecognition else {
      result(false)
      return
    }

    SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
      guard let self, authStatus == .authorized, generation == self.currentStartGeneration() else {
        DispatchQueue.main.async { result(false) }
        return
      }

      AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
        guard let self, granted, generation == self.currentStartGeneration() else {
          DispatchQueue.main.async { result(false) }
          return
        }

        self.queue.async {
          guard generation == self.currentStartGeneration() else {
            DispatchQueue.main.async { result(false) }
            return
          }
          let started = self.startInternal(keywords: keywords, localeId: localeId)
          DispatchQueue.main.async {
            result(started)
          }
        }
      }
    }
  }

  private func startInternal(keywords: [String], localeId: String) -> Bool {
    stopInternal(deactivateSession: false)

    guard AudioSessionCoordinator.shared.currentOwner != .liveAudio else {
      return false
    }

    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId)),
      recognizer.isAvailable,
      recognizer.supportsOnDeviceRecognition
    else {
      return false
    }

    currentKeywords = keywords
    currentLocaleId = localeId
    speechRecognizer = recognizer
    isListening = true
    consecutiveRestartFailures = 0

    if !beginRecognitionSession() {
      stopInternal(deactivateSession: true)
      return false
    }
    return true
  }

  private func beginRecognitionSession() -> Bool {
    guard isListening,
      let recognizer = speechRecognizer,
      recognizer.isAvailable
    else {
      return false
    }

    cancelRecognitionTaskOnly()
    AmbientSoundClassifier.shared.reset()
    listeningEpoch &+= 1
    let epoch = listeningEpoch

    do {
      let acquired = try AudioSessionCoordinator.shared.acquireAndConfigure(.wakeWord) {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
          .playAndRecord,
          mode: .measurement,
          options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
        )
        try session.setActive(true, options: [])
      }
      guard acquired else {
        return false
      }
      sessionActive = true

      let request = SFSpeechAudioBufferRecognitionRequest()
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = true
      request.contextualStrings = currentKeywords
      if #available(iOS 16.0, *) {
        request.addsPunctuation = false
      }

      let engine = AVAudioEngine()
      var recordingFormat: AVAudioFormat!
      let inputNode = engine.inputNode
      try ObjCGuard.run("wakeWordInputFormat") {
        recordingFormat = inputNode.outputFormat(forBus: 0)
      }
      guard let validFormat = recordingFormat, validFormat.sampleRate > 0, validFormat.channelCount > 0 else {
        return false
      }

      try ObjCGuard.run("wakeWordInstallTap") { [weak request] in
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: validFormat) {
          buffer, _ in
          request?.append(buffer)
          AmbientSoundClassifier.shared.analyze(buffer: buffer)
        }
      }

      try ObjCGuard.run("wakeWordPrepare") {
        engine.prepare()
      }
      try engine.start()

      audioEngine = engine
      recognitionRequest = request

      recognitionTask = recognizer.recognitionTask(with: request) { [weak self] res, error in
        guard let self else { return }
        self.queue.async {
          guard epoch == self.listeningEpoch, self.isListening else { return }

          if let res {
            let rawText = res.bestTranscription.formattedString
            if let hit = Self.matchKeyword(transcript: rawText, keywords: self.currentKeywords) {
              // 直後に LiveAudioPlugin が AVAudioSession を引き継ぐため、不要な setActive(false) 往復を省く
              self.stopInternal(deactivateSession: false)
              self.sessionActive = false
              let payload: [String: String] = [
                "keyword": hit.keyword,
                "transcript": rawText,
                "trailingText": hit.trailingText,
              ]
              self.eventSink.sendOnMain(payload)
              return
            }

            if res.isFinal {
              self.scheduleRestart(epoch: epoch)
              return
            }
          }

          if error != nil {
            self.scheduleRestart(epoch: epoch)
          }
        }
      }

      scheduleRotationTimer(epoch: epoch)
      consecutiveRestartFailures = 0
      return true
    } catch {
      cancelRecognitionTaskOnly()
      return false
    }
  }

  private func attemptRecoveryOrStop(epoch: UInt64, reason: String) {
    guard epoch == listeningEpoch,
      isListening,
      AudioSessionCoordinator.shared.currentOwner != .liveAudio
    else { return }
    if beginRecognitionSession() {
      return
    }
    consecutiveRestartFailures += 1
    if consecutiveRestartFailures <= maxRestartFailures {
      let backoff = min(8.0, 0.5 * pow(2.0, Double(consecutiveRestartFailures - 1)))
      scheduleRestart(epoch: listeningEpoch, delaySec: backoff)
    } else {
      stopInternal(deactivateSession: true)
      emitStoppedEvent(reason: reason)
    }
  }

  private func scheduleRotationTimer(epoch: UInt64) {
    rotationTimer?.cancel()
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + 50.0)
    timer.setEventHandler { [weak self] in
      guard let self, epoch == self.listeningEpoch, self.isListening else { return }
      self.attemptRecoveryOrStop(epoch: epoch, reason: "rotation_failed")
    }
    timer.resume()
    rotationTimer = timer
  }

  private func scheduleRestart(epoch: UInt64, delaySec: Double = 0.4) {
    restartWorkItem?.cancel()
    cancelRecognitionTaskOnly()
    let item = DispatchWorkItem { [weak self] in
      guard let self, epoch == self.listeningEpoch, self.isListening else { return }
      self.attemptRecoveryOrStop(epoch: epoch, reason: "restart_failed")
    }
    restartWorkItem = item
    queue.asyncAfter(deadline: .now() + delaySec, execute: item)
  }

  private func cancelRecognitionTaskOnly() {
    rotationTimer?.cancel()
    rotationTimer = nil
    restartWorkItem?.cancel()
    restartWorkItem = nil

    recognitionRequest?.endAudio()
    recognitionTask?.cancel()
    recognitionTask = nil
    recognitionRequest = nil

    if let engine = audioEngine {
      try? ObjCGuard.run("wakeWordStopEngine") {
        if engine.isRunning {
          engine.stop()
        }
        engine.inputNode.removeTap(onBus: 0)
        engine.reset()
      }
      audioEngine = nil
    }
  }

  private func stopInternal(deactivateSession: Bool) {
    listeningEpoch &+= 1
    isListening = false
    cancelRecognitionTaskOnly()
    AmbientSoundClassifier.shared.reset()
    let shouldDeactivate = deactivateSession && sessionActive
    if shouldDeactivate {
      sessionActive = false
      _ = AudioSessionCoordinator.shared.releaseAndDeactivate(.wakeWord) {
        try? AVAudioSession.sharedInstance().setActive(
          false,
          options: [.notifyOthersOnDeactivation]
        )
      }
    } else {
      _ = AudioSessionCoordinator.shared.release(.wakeWord)
    }
  }

  private static func normalizePair(_ raw: String) -> (normalized: String, endIndices: [String.Index]) {
    var normalized = ""
    var endIndices: [String.Index] = []
    var idx = raw.startIndex
    while idx < raw.endIndex {
      let nextIdx = raw.index(after: idx)
      let ch = raw[idx]
      if let mapped = normalizeChar(ch) {
        normalized.append(mapped)
        endIndices.append(nextIdx)
      }
      idx = nextIdx
    }
    return (normalized, endIndices)
  }

  private static func normalizeChar(_ ch: Character) -> Character? {
    for scalar in ch.unicodeScalars {
      if CharacterSet.whitespacesAndNewlines.contains(scalar)
        || CharacterSet.punctuationCharacters.contains(scalar)
        || CharacterSet.symbols.contains(scalar)
      {
        return nil
      }
    }
    var value = ch.unicodeScalars.first?.value ?? 0
    if ch.unicodeScalars.count == 1 {
      // 全角カタカナ (ァ..ヶ) -> ひらがな (ぁ..ゖ)
      if value >= 0x30A1 && value <= 0x30F6 {
        value -= 0x60
      }
      switch value {
      case 0x3041: return "あ"
      case 0x3043: return "い"
      case 0x3045: return "う"
      case 0x3047: return "え"
      case 0x3049: return "お"
      default:
        if let uni = UnicodeScalar(value) {
          return Character(uni)
        }
      }
    }
    return Character(String(ch).lowercased())
  }

  private static func matchKeyword(
    transcript: String,
    keywords: [String]
  ) -> (keyword: String, trailingText: String)? {
    let pair = normalizePair(transcript)
    guard !pair.normalized.isEmpty else { return nil }

    var best: (keyword: String, upperOffset: Int)?
    for kw in keywords {
      let normKw = normalizePair(kw).normalized
      guard !normKw.isEmpty, let range = pair.normalized.range(of: normKw) else { continue }
      let upperOffset = pair.normalized.distance(from: pair.normalized.startIndex, to: range.upperBound)
      if best == nil || upperOffset < best!.upperOffset {
        best = (kw, upperOffset)
      }
    }

    guard let matched = best, matched.upperOffset > 0, matched.upperOffset <= pair.endIndices.count else {
      return nil
    }
    let rawCutIndex = pair.endIndices[matched.upperOffset - 1]
    let rawTail = String(transcript[rawCutIndex...])
    let trimSet = CharacterSet.whitespacesAndNewlines
      .union(CharacterSet.punctuationCharacters)
      .union(CharacterSet.symbols)
    let trailing = rawTail.trimmingCharacters(in: trimSet)
    return (matched.keyword, trailing)
  }
}
