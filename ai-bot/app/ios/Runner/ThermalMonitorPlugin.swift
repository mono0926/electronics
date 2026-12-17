import Flutter
import Foundation

final class ThermalMonitorPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let eventSink = LockedEventSink()
  private var thermalObserver: NSObjectProtocol?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ThermalMonitorPlugin()
    let methodChannel = FlutterMethodChannel(
      name: "ai_bot/thermal",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)

    let eventChannel = FlutterEventChannel(
      name: "ai_bot/thermal_events",
      binaryMessenger: registrar.messenger()
    )
    eventChannel.setStreamHandler(instance)
  }

  override init() {
    super.init()
    thermalObserver = NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.emitCurrentState()
    }
  }

  deinit {
    if let obs = thermalObserver {
      NotificationCenter.default.removeObserver(obs)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    eventSink.set(events)
    emitCurrentState()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink.clear()
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getThermalState":
      result(Self.stateString(for: ProcessInfo.processInfo.thermalState))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func emitCurrentState() {
    eventSink.sendOnMain(Self.stateString(for: ProcessInfo.processInfo.thermalState))
  }

  private static func stateString(for state: ProcessInfo.ThermalState) -> String {
    switch state {
    case .nominal:
      return "nominal"
    case .fair:
      return "fair"
    case .serious:
      return "serious"
    case .critical:
      return "critical"
    @unknown default:
      return "fair"
    }
  }
}
