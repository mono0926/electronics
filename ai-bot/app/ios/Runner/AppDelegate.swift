import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let cameraRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "DualCameraVisionPlugin"
    ) {
      DualCameraVisionPlugin.register(with: cameraRegistrar)
    }
    if let audioRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "LiveAudioPlugin"
    ) {
      LiveAudioPlugin.register(with: audioRegistrar)
    }
    if let spatialRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "ArkitSpatialPlugin"
    ) {
      ArkitSpatialPlugin.register(with: spatialRegistrar)
    }
    if let hapticsRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "CoreHapticsPlugin"
    ) {
      CoreHapticsPlugin.register(with: hapticsRegistrar)
    }
    if let thermalRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "ThermalMonitorPlugin"
    ) {
      ThermalMonitorPlugin.register(with: thermalRegistrar)
    }
    if let wakeRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "WakeWordPlugin"
    ) {
      WakeWordPlugin.register(with: wakeRegistrar)
    }
    if let calendarRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "CalendarPlugin"
    ) {
      CalendarPlugin.register(with: calendarRegistrar)
    }
    if let locationRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "LocationPlugin"
    ) {
      LocationPlugin.register(with: locationRegistrar)
    }
    if let notificationRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "NotificationPlugin"
    ) {
      NotificationPlugin.register(with: notificationRegistrar)
    }
    if let musicRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "MusicPlugin"
    ) {
      MusicPlugin.register(with: musicRegistrar)
    }
  }
}
