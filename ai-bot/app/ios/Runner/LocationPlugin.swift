import CoreLocation
import Flutter
import Foundation

/// iPhone の現在地をオンデマンド単発で取得し、市区町村名へ逆ジオコーディングするプラグイン。
///
/// Pigeon (`LocationHostApi`) で型安全契約を保証する。
final class LocationPlugin: NSObject, FlutterPlugin, CLLocationManagerDelegate, LocationHostApi {
  private let manager = CLLocationManager()
  private let geocoder = CLGeocoder()
  private var pendingContinuations: [CheckedContinuation<LocationResponseDto, Never>] = []
  private var waitingForAuth = false
  private var timeoutWorkItem: DispatchWorkItem?
  private var cachedResponse: LocationResponseDto?
  private var cachedAt: Date?
  private let cacheLifetimeSec: TimeInterval = 300

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = LocationPlugin()
    LocationHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  func getCurrentLocation(forceRefresh: Bool) async throws -> LocationResponseDto {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { [weak self] in
        guard let self = self else {
          continuation.resume(returning: LocationResponseDto(authorized: false, status: "unavailable"))
          return
        }
        self.handleGetLocation(forceRefresh: forceRefresh, continuation: continuation)
      }
    }
  }

  private func handleGetLocation(
    forceRefresh: Bool,
    continuation: CheckedContinuation<LocationResponseDto, Never>
  ) {
    if !forceRefresh,
      let cached = cachedResponse,
      let cachedAt = cachedAt,
      Date().timeIntervalSince(cachedAt) < cacheLifetimeSec
    {
      continuation.resume(returning: cached)
      return
    }

    switch manager.authorizationStatus {
    case .denied, .restricted:
      continuation.resume(returning: LocationResponseDto(authorized: false, status: "denied"))
    case .notDetermined:
      pendingContinuations.append(continuation)
      if !waitingForAuth {
        waitingForAuth = true
        scheduleTimeout()
        manager.requestWhenInUseAuthorization()
      }
    case .authorizedWhenInUse, .authorizedAlways:
      pendingContinuations.append(continuation)
      if pendingContinuations.count == 1 {
        scheduleTimeout()
        manager.requestLocation()
      }
    @unknown default:
      continuation.resume(returning: LocationResponseDto(authorized: false, status: "unavailable"))
    }
  }

  private func scheduleTimeout() {
    timeoutWorkItem?.cancel()
    let item = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.waitingForAuth = false
      self.finishPending(with: LocationResponseDto(authorized: true, status: "timeout"))
    }
    timeoutWorkItem = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: item)
  }

  private func finishPending(with response: LocationResponseDto) {
    timeoutWorkItem?.cancel()
    timeoutWorkItem = nil
    waitingForAuth = false
    let callbacks = pendingContinuations
    pendingContinuations.removeAll()
    for cb in callbacks {
      cb.resume(returning: response)
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard waitingForAuth else { return }
    switch manager.authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways:
      waitingForAuth = false
      scheduleTimeout()
      manager.requestLocation()
    case .denied, .restricted:
      finishPending(with: LocationResponseDto(authorized: false, status: "denied"))
    case .notDetermined:
      break
    @unknown default:
      finishPending(with: LocationResponseDto(authorized: false, status: "unavailable"))
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let loc = locations.last else {
      finishPending(with: LocationResponseDto(authorized: true, status: "unavailable"))
      return
    }
    let lat = (loc.coordinate.latitude * 10000).rounded() / 10000
    let lon = (loc.coordinate.longitude * 10000).rounded() / 10000
    let accuracyM = max(0, loc.horizontalAccuracy).rounded()

    geocoder.cancelGeocode()
    geocoder.reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
      guard let self = self else { return }
      let p = placemarks?.first
      let areaParts = [p?.administrativeArea, p?.locality, p?.subLocality]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      let areaName = areaParts.joined()
      let country = (p?.country ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let response = LocationResponseDto(
        authorized: true,
        status: nil,
        latitude: lat,
        longitude: lon,
        accuracyM: accuracyM,
        areaName: areaName.isEmpty ? nil : areaName,
        country: country.isEmpty ? nil : country
      )
      DispatchQueue.main.async {
        self.cachedResponse = response
        self.cachedAt = Date()
        self.finishPending(with: response)
      }
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    finishPending(with: LocationResponseDto(authorized: true, status: "error"))
  }
}
