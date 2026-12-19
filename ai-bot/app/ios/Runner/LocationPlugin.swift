import CoreLocation
import Flutter
import Foundation

/// iPhone の現在地をオンデマンド単発で取得し、市区町村名へ逆ジオコーディングするプラグイン。
///
/// 発熱・電池消費を抑えるため常時 GPS 更新は行わず、`kCLLocationAccuracyHundredMeters` と
/// `requestLocation()` ＋ 5 分間キャッシュを使用する。
final class LocationPlugin: NSObject, FlutterPlugin, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private let geocoder = CLGeocoder()
  private var pendingResults: [FlutterResult] = []
  private var waitingForAuth = false
  private var timeoutWorkItem: DispatchWorkItem?
  private var cachedPayload: [String: Any]?
  private var cachedAt: Date?
  private let cacheLifetimeSec: TimeInterval = 300

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = LocationPlugin()
    let channel = FlutterMethodChannel(
      name: "ai_bot/location",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getCurrentLocation":
      let args = call.arguments as? [String: Any]
      let forceRefresh = args?["forceRefresh"] as? Bool ?? false
      DispatchQueue.main.async { [weak self] in
        self?.handleGetLocation(forceRefresh: forceRefresh, result: result)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleGetLocation(forceRefresh: Bool, result: @escaping FlutterResult) {
    if !forceRefresh,
      let cached = cachedPayload,
      let cachedAt = cachedAt,
      Date().timeIntervalSince(cachedAt) < cacheLifetimeSec
    {
      result(cached)
      return
    }

    let status = manager.authorizationStatus
    switch status {
    case .denied, .restricted:
      result([
        "authorized": false,
        "status": "denied",
      ])
    case .notDetermined:
      pendingResults.append(result)
      if !waitingForAuth {
        waitingForAuth = true
        scheduleTimeout()
        manager.requestWhenInUseAuthorization()
      }
    case .authorizedWhenInUse, .authorizedAlways:
      pendingResults.append(result)
      if pendingResults.count == 1 {
        scheduleTimeout()
        manager.requestLocation()
      }
    @unknown default:
      result([
        "authorized": false,
        "status": "unavailable",
      ])
    }
  }

  private func scheduleTimeout() {
    timeoutWorkItem?.cancel()
    let item = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.waitingForAuth = false
      self.finishPending(with: [
        "authorized": true,
        "status": "timeout",
      ])
    }
    timeoutWorkItem = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: item)
  }

  private func finishPending(with payload: [String: Any]) {
    timeoutWorkItem?.cancel()
    timeoutWorkItem = nil
    waitingForAuth = false
    let callbacks = pendingResults
    pendingResults.removeAll()
    for cb in callbacks {
      cb(payload)
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard waitingForAuth else { return }
    let status = manager.authorizationStatus
    switch status {
    case .authorizedWhenInUse, .authorizedAlways:
      waitingForAuth = false
      scheduleTimeout()
      manager.requestLocation()
    case .denied, .restricted:
      finishPending(with: [
        "authorized": false,
        "status": "denied",
      ])
    case .notDetermined:
      break
    @unknown default:
      finishPending(with: [
        "authorized": false,
        "status": "unavailable",
      ])
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let loc = locations.last else {
      finishPending(with: [
        "authorized": true,
        "status": "unavailable",
      ])
      return
    }
    let lat = loc.coordinate.latitude
    let lon = loc.coordinate.longitude
    let accuracyM = max(0, loc.horizontalAccuracy)

    geocoder.cancelGeocode()
    geocoder.reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
      guard let self = self else { return }
      let p = placemarks?.first
      let parts = [
        p?.administrativeArea,
        p?.locality,
        p?.subLocality,
      ]
      .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      let areaName = parts.joined()
      var payload: [String: Any] = [
        "authorized": true,
        "latitude": (lat * 10000).rounded() / 10000,
        "longitude": (lon * 10000).rounded() / 10000,
        "accuracyM": accuracyM.rounded(),
      ]
      if !areaName.isEmpty {
        payload["areaName"] = areaName
      }
      if let country = p?.country, !country.isEmpty {
        payload["country"] = country
      }
      self.cachedPayload = payload
      self.cachedAt = Date()
      DispatchQueue.main.async {
        self.finishPending(with: payload)
      }
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    finishPending(with: [
      "authorized": true,
      "status": "error",
    ])
  }
}
