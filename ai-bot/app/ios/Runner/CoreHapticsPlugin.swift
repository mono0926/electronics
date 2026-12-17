import CoreHaptics
import Flutter
import UIKit

final class CoreHapticsPlugin: NSObject, FlutterPlugin {
  private let hapticQueue = DispatchQueue(label: "ai_bot.haptics.queue")
  private var engine: CHHapticEngine?
  private var activePlayer: CHHapticPatternPlayer?
  private var foregroundObserver: NSObjectProtocol?

  override init() {
    super.init()
    foregroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.willEnterForegroundNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      self?.hapticQueue.async {
        guard let self = self else { return }
        self.activePlayer = nil
        self.engine?.stop(completionHandler: nil)
        self.engine = nil
      }
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = CoreHapticsPlugin()
    let channel = FlutterMethodChannel(
      name: "ai_bot/haptics",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  deinit {
    if let obs = foregroundObserver {
      NotificationCenter.default.removeObserver(obs)
    }
    engine?.stop(completionHandler: nil)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    switch call.method {
    case "isSupported":
      result(supported)
    case "playPattern":
      guard supported else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any]
      let name = args?["pattern"] as? String ?? "gentle_pulse"
      play(patternName: name, result: result)
    case "stop":
      stop(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func ensureEngineLocked() -> CHHapticEngine? {
    if let existing = engine {
      do {
        try existing.start()
        return existing
      } catch {
        activePlayer = nil
        existing.stop(completionHandler: nil)
        engine = nil
      }
    }
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      return nil
    }
    return createAndStartEngineLocked()
  }

  private func createAndStartEngineLocked() -> CHHapticEngine? {
    do {
      let newEngine = try CHHapticEngine()
      newEngine.playsHapticsOnly = true
      newEngine.isAutoShutdownEnabled = true
      newEngine.stoppedHandler = { [weak self] _ in
        self?.hapticQueue.async {
          self?.activePlayer = nil
          self?.engine = nil
        }
      }
      newEngine.resetHandler = { [weak self] in
        self?.hapticQueue.async {
          guard let self = self else { return }
          self.activePlayer = nil
          do {
            try self.engine?.start()
          } catch {
            self.engine = nil
          }
        }
      }
      try newEngine.start()
      engine = newEngine
      return newEngine
    } catch {
      return nil
    }
  }

  private func play(patternName: String, result: @escaping FlutterResult) {
    hapticQueue.async { [weak self] in
      guard let self = self,
        let eng = self.ensureEngineLocked(),
        let pattern = self.buildPattern(named: patternName)
      else {
        DispatchQueue.main.async { result(false) }
        return
      }
      do {
        try? self.activePlayer?.stop(atTime: CHHapticTimeImmediate)
        let player = try eng.makePlayer(with: pattern)
        self.activePlayer = player
        try player.start(atTime: CHHapticTimeImmediate)
        DispatchQueue.main.async { result(true) }
      } catch {
        self.engine = nil
        DispatchQueue.main.async { result(false) }
      }
    }
  }

  private func stop(result: @escaping FlutterResult) {
    hapticQueue.async { [weak self] in
      try? self?.activePlayer?.stop(atTime: CHHapticTimeImmediate)
      self?.activePlayer = nil
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func buildPattern(named name: String) -> CHHapticPattern? {
    var events: [CHHapticEvent] = []
    var curves: [CHHapticParameterCurve] = []

    switch name {
    case "purr":
      events.append(
        CHHapticEvent(
          eventType: .hapticContinuous,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.48),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.14),
          ],
          relativeTime: 0.0,
          duration: 0.72
        )
      )
      curves.append(
        CHHapticParameterCurve(
          parameterID: .hapticIntensityControl,
          controlPoints: [
            .init(relativeTime: 0.0, value: 0.25),
            .init(relativeTime: 0.12, value: 0.95),
            .init(relativeTime: 0.24, value: 0.30),
            .init(relativeTime: 0.36, value: 1.0),
            .init(relativeTime: 0.48, value: 0.30),
            .init(relativeTime: 0.60, value: 0.90),
            .init(relativeTime: 0.72, value: 0.0),
          ],
          relativeTime: 0.0
        )
      )
    case "happy_wag":
      for i in 0..<4 {
        events.append(
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
              CHHapticEventParameter(parameterID: .hapticIntensity, value: i.isMultiple(of: 2) ? 0.78 : 0.60),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.45),
            ],
            relativeTime: Double(i) * 0.145
          )
        )
      }
    case "gentle_pulse":
      events.append(
        CHHapticEvent(
          eventType: .hapticContinuous,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.42),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22),
          ],
          relativeTime: 0.0,
          duration: 0.55
        )
      )
      curves.append(
        CHHapticParameterCurve(
          parameterID: .hapticIntensityControl,
          controlPoints: [
            .init(relativeTime: 0.0, value: 0.15),
            .init(relativeTime: 0.16, value: 0.85),
            .init(relativeTime: 0.28, value: 0.20),
            .init(relativeTime: 0.42, value: 0.80),
            .init(relativeTime: 0.55, value: 0.0),
          ],
          relativeTime: 0.0
        )
      )
    case "synth_chirp":
      for i in 0..<3 {
        events.append(
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
              CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.65),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.85),
            ],
            relativeTime: Double(i) * 0.09
          )
        )
      }
    case "shiver":
      events.append(
        CHHapticEvent(
          eventType: .hapticContinuous,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.85),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.75),
          ],
          relativeTime: 0.0,
          duration: 0.34
        )
      )
      for i in 0..<4 {
        events.append(
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
              CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.95),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.80),
            ],
            relativeTime: Double(i) * 0.075
          )
        )
      }
    case "heartbeat":
      events.append(
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.36),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.18),
          ],
          relativeTime: 0.0
        )
      )
      events.append(
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.26),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.14),
          ],
          relativeTime: 0.14
        )
      )
    case "dance":
      let times = [0.0, 0.15, 0.30, 0.45, 0.60, 0.75]
      for (idx, t) in times.enumerated() {
        events.append(
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
              CHHapticEventParameter(parameterID: .hapticIntensity, value: idx.isMultiple(of: 2) ? 0.82 : 0.58),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.55),
            ],
            relativeTime: t
          )
        )
      }
    case "smile_chime":
      events.append(
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.52),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.68),
          ],
          relativeTime: 0.0
        )
      )
      events.append(
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.68),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.82),
          ],
          relativeTime: 0.11
        )
      )
    default:
      events.append(
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.5),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4),
          ],
          relativeTime: 0.0
        )
      )
    }

    return try? CHHapticPattern(events: events, parameterCurves: curves)
  }
}
