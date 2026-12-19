import Flutter
import Foundation
import UIKit

private final class DeviceEnvStreamHandler: NSObject, FlutterStreamHandler {
  private let sink = LockedEventSink()
  private let snapshotProvider: () -> [String: Any]

  init(snapshotProvider: @escaping () -> [String: Any]) {
    self.snapshotProvider = snapshotProvider
    super.init()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink.set(events)
    sink.sendOnMain(snapshotProvider())
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink.clear()
    return nil
  }

  func emit() {
    sink.sendOnMain(snapshotProvider())
  }
}

final class ThermalMonitorPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let eventSink = LockedEventSink()
  private var observers: [NSObjectProtocol] = []
  private lazy var deviceEnvHandler = DeviceEnvStreamHandler { [weak self] in
    self?.currentDeviceEnvSnapshot() ?? [:]
  }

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

    let envChannel = FlutterEventChannel(
      name: "ai_bot/device_env_events",
      binaryMessenger: registrar.messenger()
    )
    envChannel.setStreamHandler(instance.deviceEnvHandler)
  }

  override init() {
    super.init()
    UIDevice.current.isBatteryMonitoringEnabled = true
    let initialThermal = ProcessInfo.processInfo.thermalState
    AmbientSoundClassifier.shared.setThermalPaused(
      initialThermal == .serious || initialThermal == .critical
    )
    let nc = NotificationCenter.default
    observers.append(
      nc.addObserver(
        forName: ProcessInfo.thermalStateDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.emitCurrentState()
      }
    )
    observers.append(
      nc.addObserver(
        forName: UIDevice.batteryStateDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.deviceEnvHandler.emit()
      }
    )
    observers.append(
      nc.addObserver(
        forName: UIDevice.batteryLevelDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.deviceEnvHandler.emit()
      }
    )
  }

  deinit {
    let nc = NotificationCenter.default
    for obs in observers {
      nc.removeObserver(obs)
    }
    observers.removeAll()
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
    case "getDeviceEnvironment":
      result(currentDeviceEnvSnapshot())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func emitCurrentState() {
    let state = ProcessInfo.processInfo.thermalState
    AmbientSoundClassifier.shared.setThermalPaused(state == .serious || state == .critical)
    eventSink.sendOnMain(Self.stateString(for: state))
  }

  private func currentDeviceEnvSnapshot() -> [String: Any] {
    let dev = UIDevice.current
    let level = Double(dev.batteryLevel)
    let stateStr: String
    switch dev.batteryState {
    case .unplugged:
      stateStr = "unplugged"
    case .charging:
      stateStr = "charging"
    case .full:
      stateStr = "full"
    case .unknown:
      stateStr = "unknown"
    @unknown default:
      stateStr = "unknown"
    }
    let brightness = Double(UIScreen.main.brightness)
    return [
      "batteryLevel": level,
      "batteryState": stateStr,
      "screenBrightness": brightness,
    ]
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
