import Flutter
import Foundation
import UIKit

final class ThermalMonitorPlugin: NSObject, FlutterPlugin, ThermalHostApi {
  private let thermalBroadcaster = LockedStreamBroadcaster<String>()
  private let envBroadcaster = LockedStreamBroadcaster<DeviceEnvironmentDto>()
  private var observers: [NSObjectProtocol] = []

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ThermalMonitorPlugin()
    ThermalHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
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
        self?.emitCurrentEnv()
      }
    )
    observers.append(
      nc.addObserver(
        forName: UIDevice.batteryLevelDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.emitCurrentEnv()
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

  func getThermalState() async throws -> String {
    Self.stateString(for: ProcessInfo.processInfo.thermalState)
  }

  func getDeviceEnvironment() async throws -> DeviceEnvironmentDto {
    await MainActor.run {
      self.currentDeviceEnvSnapshot()
    }
  }

  func thermalEvents() -> AsyncThrowingStream<String, Error> {
    thermalBroadcaster.makeStream { [weak self] in
      self?.emitCurrentState()
    }
  }

  func deviceEnvEvents() -> AsyncThrowingStream<DeviceEnvironmentDto, Error> {
    envBroadcaster.makeStream { [weak self] in
      DispatchQueue.main.async {
        self?.emitCurrentEnv()
      }
    }
  }

  private func emitCurrentState() {
    let state = ProcessInfo.processInfo.thermalState
    AmbientSoundClassifier.shared.setThermalPaused(state == .serious || state == .critical)
    thermalBroadcaster.send(Self.stateString(for: state))
  }

  private func emitCurrentEnv() {
    envBroadcaster.send(currentDeviceEnvSnapshot())
  }

  private func currentDeviceEnvSnapshot() -> DeviceEnvironmentDto {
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
    return DeviceEnvironmentDto(
      batteryLevel: level,
      batteryState: stateStr,
      screenBrightness: brightness
    )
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
