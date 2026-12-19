import ARKit
import CoreImage
import Flutter
import UIKit
import Vision
import simd

final class ArkitSpatialPlugin: NSObject, FlutterPlugin, ArkitSpatialHostApi, ARSessionDelegate {
  private static let worldBundleMagic: [UInt8] = [0x41, 0x49, 0x42, 0x57] // "AIBW"
  private static let worldBundleVersion: UInt8 = 1
  private static let worldBundleHeaderSize = 13 // 4B magic + 1B version + 4B gridLen + 4B semLen
  private static let maxWorldBundleBytes = 64 * 1024 * 1024

  private let spatialQueue = DispatchQueue(label: "ai_bot.spatial.worker")
  private let worldIoQueue = DispatchQueue(label: "ai_bot.arkit.world_io", qos: .utility)
  private let encodeQueue = DispatchQueue(label: "ai_bot.spatial.encode", qos: .userInitiated)
  private let visionQueue = DispatchQueue(label: "ai_bot.spatial.vision", qos: .userInitiated)
  private let spatialQueueKey = DispatchSpecificKey<UInt8>()
  private let stateLock = NSLock()
  private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

  private var session: ARSession?
  private let spatialBroadcaster = LockedStreamBroadcaster<SpatialEventDto>()
  private var streamEpoch: UInt64 = 0

  private var isRunningSession = false
  private var lidarMeshActive = false
  private var meshClassificationActive = false
  private var loadedInitialWorldMap = false
  private var relocalizedFromSavedMap = false
  private var lastTrackingNormal = false
  private var hasSavedWorldMapCache = false
  private var mapPersistenceEpoch: UInt64 = 0
  private var latestWorldMappingStatus = "notAvailable"

  private let gridWidth = 80
  private let gridHeight = 80
  private let cellSizeM: Float = 0.10
  private let originX: Float = -4.0
  private let originZ: Float = -4.0
  private var grid: [UInt8]
  private var semanticGrid: [UInt8]
  private var gridDirty = false

  private var estimatedFloorY: Float = -0.11
  private var lastCamY: Float = 0.0
  private var hasFloorAnchor = false
  private var floorAnchorId: UUID?
  private var meshAnchorIds = Set<UUID>()
  private var meshAnchorOccupiedCells: [UUID: Set<Int>] = [:]
  private var meshAnchorFreeCells: [UUID: Set<Int>] = [:]
  private var occupiedCellRefCount: [Int: Int] = [:]
  private var freeCellRefCount: [Int: Int] = [:]
  private var meshAnchorSemanticCells: [UUID: [Int: UInt8]] = [:]
  private var semanticCellAnchors: [Int: [UUID: UInt8]] = [:]
  private var meshAnchorLastProcessedAt: [UUID: CFAbsoluteTime] = [:]
  private var lifecycleObservers: [NSObjectProtocol] = []
  private var lastEventTime: CFAbsoluteTime = 0
  private var lastGridEmitTime: CFAbsoluteTime = 0
  private var lastSnapshotTime: CFAbsoluteTime = 0
  private var eventMinIntervalSec: Double = 0.12
  private var gridMinIntervalSec: Double = 0.45

  // 最新スナップショット（AnnotatingCamera 用、ARFrame / CVPixelBuffer 自体は保持しない）
  private var latestSnapshotImage: CGImage?
  private var latestSnapshotTimestamp: CFAbsoluteTime = 0
  private var latestViewMatrix = matrix_identity_float4x4
  private var latestProjectionMatrix = matrix_identity_float4x4
  private var latestViewportSize = CGSize(width: 640, height: 480)
  private var latestFloorY: Float = -0.11
  private var latestLidarMeshActive = false

  // かくれんぼ探索中のみ有効化される ARKit 映像上での Apple Vision 人/顔検出キャッシュ
  private var personDetectionEnabled = false
  private var visionBusy = false
  private var visionEpoch: UInt64 = 0
  private var lastVisionTime: CFAbsoluteTime = 0
  private var lastSpatialFaceIdTime: CFAbsoluteTime = 0
  private var latestPersonDetected = false
  private var latestFaceDetected = false
  private var latestTargetCx = 0.5
  private var latestTargetCy = 0.5
  private var latestTargetWidth = 0.0
  private var latestTargetHeight = 0.0
  private var latestFaceWidth = 0.0
  private var latestFaceHeight = 0.0
  private var latestPersonWidth = 0.0
  private var latestPersonHeight = 0.0
  private var latestRecognizedPersonName = ""

  // visionQueue 専用（単一シリアルキュー上でのみ参照し毎フレーム再生成を抑制）
  private lazy var reusableFaceRectRequest = VNDetectFaceRectanglesRequest()
  private lazy var reusableHumanRectRequest: VNDetectHumanRectanglesRequest? = {
    if #available(iOS 13.0, *) {
      let req = VNDetectHumanRectanglesRequest()
      if #available(iOS 15.0, *) {
        req.upperBodyOnly = false
      }
      return req
    }
    return nil
  }()

  override init() {
    self.grid = [UInt8](repeating: 0, count: gridWidth * gridHeight)
    self.semanticGrid = [UInt8](repeating: 0, count: gridWidth * gridHeight)
    self.hasSavedWorldMapCache = worldIoQueue.sync {
      FileManager.default.fileExists(atPath: Self.worldBundleFileURL().path)
    }
    super.init()
    spatialQueue.setSpecific(key: spatialQueueKey, value: 1)
    let nc = NotificationCenter.default
    lifecycleObservers.append(
      nc.addObserver(
        forName: UIApplication.didBecomeActiveNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.resumeSessionIfNeeded()
      }
    )
  }

  deinit {
    let nc = NotificationCenter.default
    for obs in lifecycleObservers {
      nc.removeObserver(obs)
    }
    lifecycleObservers.removeAll()
    let cleanup = { [weak self] in
      guard let self = self else { return }
      self.isRunningSession = false
      self.session?.delegate = nil
      self.session?.pause()
      self.session = nil
    }
    if DispatchQueue.getSpecific(key: spatialQueueKey) != nil {
      cleanup()
    } else {
      spatialQueue.sync { cleanup() }
    }
  }

  private func resumeSessionIfNeeded() {
    spatialQueue.async { [weak self] in
      guard let self = self, self.isRunningSession, let arSession = self.session else { return }
      let shouldReloadInitialMap = self.loadedInitialWorldMap && !self.relocalizedFromSavedMap
      let (config, hasLiDAR, hasClassification, loadedMap, _) = self.buildConfiguration(
        loadSavedMap: shouldReloadInitialMap
      )
      self.lidarMeshActive = hasLiDAR
      self.meshClassificationActive = hasClassification
      if shouldReloadInitialMap && !loadedMap {
        self.loadedInitialWorldMap = false
        self.resetGridStateLocked(lidarActive: hasLiDAR)
        arSession.run(config, options: [.resetTracking, .removeExistingAnchors])
      } else {
        self.stateLock.lock()
        self.latestLidarMeshActive = hasLiDAR
        self.stateLock.unlock()
        arSession.run(config, options: [])
      }
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ArkitSpatialPlugin()
    ArkitSpatialHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  func spatialEvents() -> AsyncThrowingStream<SpatialEventDto, Error> {
    spatialBroadcaster.makeStream()
  }

  func isSupported() async throws -> Bool {
    ARWorldTrackingConfiguration.isSupported
  }

  func isLiDARMeshSupported() async throws -> Bool {
    ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
  }

  func start(loadSavedMap: Bool) async throws -> SpatialStartResponseDto {
    await withCheckedContinuation { continuation in
      startSession(loadSavedMap: loadSavedMap) { value in
        let dict = value as? [String: Any]
        continuation.resume(
          returning: SpatialStartResponseDto(
            started: dict?["started"] as? Bool ?? false,
            lidarMeshActive: dict?["lidarMeshActive"] as? Bool ?? false,
            meshClassificationActive: dict?["meshClassificationActive"] as? Bool ?? false,
            loadedSavedMap: dict?["loadedSavedMap"] as? Bool ?? false
          )
        )
      }
    }
  }

  func stop() async throws {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      stopSession { _ in
        continuation.resume()
      }
    }
  }

  func resetMap() async throws {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      resetMap { _ in
        continuation.resume()
      }
    }
  }

  func saveWorldMap() async throws -> SaveWorldMapResponseDto {
    await withCheckedContinuation { continuation in
      saveWorldMap { value in
        let dict = value as? [String: Any]
        continuation.resume(
          returning: SaveWorldMapResponseDto(
            saved: dict?["saved"] as? Bool ?? false,
            reason: dict?["reason"] as? String
          )
        )
      }
    }
  }

  func hasSavedWorldMap() async throws -> Bool {
    getHasSavedWorldMapCache()
  }

  func clearSavedWorldMap() async throws {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      clearSavedWorldMap { _ in
        continuation.resume()
      }
    }
  }

  func captureAnnotatedJpeg(
    waypoints: [SpatialWaypointDto],
    quality: Double
  ) async throws -> FlutterStandardTypedData? {
    let wpDicts: [[String: Any]] = waypoints.map { w in
      ["id": Int(w.id), "x": w.x, "z": w.z]
    }
    return await withCheckedContinuation { continuation in
      captureAnnotatedJpeg(waypoints: wpDicts, quality: quality) { value in
        continuation.resume(returning: value as? FlutterStandardTypedData)
      }
    }
  }

  func setThrottle(eventIntervalSec: Double, gridIntervalSec: Double) async throws {
    let eventSec = max(0.08, min(1.0, eventIntervalSec))
    let gridSec = max(0.30, min(3.0, gridIntervalSec))
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      spatialQueue.async { [weak self] in
        self?.eventMinIntervalSec = eventSec
        self?.gridMinIntervalSec = gridSec
        continuation.resume()
      }
    }
  }

  func setPersonDetectionEnabled(enabled: Bool) async throws {
    stateLock.lock()
    personDetectionEnabled = enabled
    if !enabled {
      visionEpoch &+= 1
      clearCachedVisionLocked()
    }
    stateLock.unlock()
  }

  private func getHasSavedWorldMapCache() -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return hasSavedWorldMapCache
  }

  private func setHasSavedWorldMapCache(_ value: Bool) {
    stateLock.lock()
    hasSavedWorldMapCache = value
    stateLock.unlock()
  }

  private func currentMapPersistenceEpoch() -> UInt64 {
    stateLock.lock()
    defer { stateLock.unlock() }
    return mapPersistenceEpoch
  }

  private func bumpMapPersistenceEpoch() -> UInt64 {
    stateLock.lock()
    mapPersistenceEpoch &+= 1
    let next = mapPersistenceEpoch
    stateLock.unlock()
    return next
  }

  private func currentEpoch() -> UInt64 {
    stateLock.lock()
    defer { stateLock.unlock() }
    return streamEpoch
  }

  private func emitPayload(_ payload: SpatialEventDto, epoch expectedEpoch: UInt64) {
    stateLock.lock()
    let ok = (streamEpoch == expectedEpoch)
    stateLock.unlock()
    if ok {
      spatialBroadcaster.send(payload)
    }
  }

  private static func appSupportDir() -> URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    return base
  }

  private static func worldBundleFileURL() -> URL {
    appSupportDir().appendingPathComponent("ai_bot_world_bundle_v1.dat")
  }

  private static func legacyWorldMapFileURL() -> URL {
    appSupportDir().appendingPathComponent("ai_bot_world_map.arworldmap")
  }

  private static func legacyWorldGridFileURL() -> URL {
    appSupportDir().appendingPathComponent("ai_bot_world_grid.bin")
  }

  private static func removeLegacyWorldFiles() {
    let fm = FileManager.default
    try? fm.removeItem(at: legacyWorldMapFileURL())
    try? fm.removeItem(at: legacyWorldGridFileURL())
  }

  private static func encodeWorldBundle(
    grid: Data,
    semanticGrid: Data,
    worldMapData: Data
  ) -> Data? {
    let totalSize = worldBundleHeaderSize + grid.count + semanticGrid.count + worldMapData.count
    guard totalSize <= maxWorldBundleBytes,
      grid.count <= Int(UInt32.max),
      semanticGrid.count <= Int(UInt32.max)
    else { return nil }
    var out = Data()
    out.reserveCapacity(totalSize)
    out.append(contentsOf: worldBundleMagic)
    out.append(worldBundleVersion)
    var gLen = UInt32(grid.count).littleEndian
    var sLen = UInt32(semanticGrid.count).littleEndian
    withUnsafeBytes(of: &gLen) { out.append(contentsOf: $0) }
    withUnsafeBytes(of: &sLen) { out.append(contentsOf: $0) }
    out.append(grid)
    out.append(semanticGrid)
    out.append(worldMapData)
    return out
  }

  private static func decodeWorldBundle(
    _ raw: Data
  ) -> (grid: Data, semanticGrid: Data, worldMapData: Data)? {
    guard raw.count > worldBundleHeaderSize,
      raw.count <= maxWorldBundleBytes
    else { return nil }
    let header = [UInt8](raw.prefix(worldBundleHeaderSize))
    guard header[0] == worldBundleMagic[0],
      header[1] == worldBundleMagic[1],
      header[2] == worldBundleMagic[2],
      header[3] == worldBundleMagic[3],
      header[4] == worldBundleVersion
    else { return nil }
    let gridLen = Int(
      UInt32(header[5])
        | (UInt32(header[6]) << 8)
        | (UInt32(header[7]) << 16)
        | (UInt32(header[8]) << 24)
    )
    let semLen = Int(
      UInt32(header[9])
        | (UInt32(header[10]) << 8)
        | (UInt32(header[11]) << 16)
        | (UInt32(header[12]) << 24)
    )
    let gridStart = worldBundleHeaderSize
    let semStart = gridStart + gridLen
    let mapStart = semStart + semLen
    guard gridLen >= 0, semLen >= 0, mapStart < raw.count else { return nil }
    let gRange = raw.index(raw.startIndex, offsetBy: gridStart)..<raw.index(raw.startIndex, offsetBy: semStart)
    let sRange = raw.index(raw.startIndex, offsetBy: semStart)..<raw.index(raw.startIndex, offsetBy: mapStart)
    let mRange = raw.index(raw.startIndex, offsetBy: mapStart)..<raw.endIndex
    return (Data(raw[gRange]), Data(raw[sRange]), Data(raw[mRange]))
  }

  private func buildConfiguration(
    loadSavedMap: Bool
  ) -> (ARWorldTrackingConfiguration, Bool, Bool, Bool, (grid: [UInt8], semanticGrid: [UInt8])?) {
    let config = ARWorldTrackingConfiguration()
    config.worldAlignment = .gravity
    config.planeDetection = [.horizontal]
    var hasLiDAR = false
    var hasClassification = false
    if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
      config.sceneReconstruction = .meshWithClassification
      hasLiDAR = true
      hasClassification = true
    } else if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
      config.sceneReconstruction = .mesh
      hasLiDAR = true
    }
    var loadedMap = false
    var loadedGrids: (grid: [UInt8], semanticGrid: [UInt8])?
    if loadSavedMap {
      let expected = gridWidth * gridHeight
      let loadedResult: (worldMap: ARWorldMap, grids: (grid: [UInt8], semanticGrid: [UInt8])?)? =
        worldIoQueue.sync {
          let bundleUrl = Self.worldBundleFileURL()
          let fm = FileManager.default
          guard fm.fileExists(atPath: bundleUrl.path) else {
            return nil
          }
          if let resourceValues = try? bundleUrl.resourceValues(forKeys: [.fileSizeKey]),
            let fileSize = resourceValues.fileSize,
            fileSize > Self.worldBundleHeaderSize,
            fileSize <= Self.maxWorldBundleBytes,
            let raw = try? Data(contentsOf: bundleUrl),
            let bundle = Self.decodeWorldBundle(raw),
            let worldMap = try? NSKeyedUnarchiver.unarchivedObject(
              ofClass: ARWorldMap.self,
              from: bundle.worldMapData
            )
          {
            let grids: (grid: [UInt8], semanticGrid: [UInt8])? =
              (bundle.grid.count == expected && bundle.semanticGrid.count == expected)
              ? (Array(bundle.grid), Array(bundle.semanticGrid))
              : nil
            return (worldMap, grids)
          } else {
            // 破損・旧形式バンドルを自動削除し、以後の自動保存が永久にロックされないよう自己修復する
            NSLog("[ArkitSpatialPlugin] Removing corrupt or incompatible world bundle at %@", bundleUrl.path)
            try? fm.removeItem(at: bundleUrl)
            setHasSavedWorldMapCache(false)
            return nil
          }
        }
      if let result = loadedResult {
        config.initialWorldMap = result.worldMap
        loadedMap = true
        loadedGrids = result.grids
      }
    }
    // sceneDepth は未使用のため無効化し、LiDAR 深度フレーム生成による発熱・電力を削減
    return (config, hasLiDAR, hasClassification, loadedMap, loadedGrids)
  }

  private func startSession(loadSavedMap: Bool, result: @escaping FlutterResult) {
    spatialQueue.async { [weak self] in
      guard let self = self else { return }
      guard ARWorldTrackingConfiguration.isSupported else {
        DispatchQueue.main.async {
          result([
            "started": false,
            "lidarMeshActive": false,
            "meshClassificationActive": false,
            "loadedSavedMap": false,
          ])
        }
        return
      }

      _ = self.bumpMapPersistenceEpoch()
      self.session?.delegate = nil
      self.session?.pause()
      let arSession = ARSession()
      arSession.delegate = self
      arSession.delegateQueue = self.spatialQueue

      let (config, hasLiDAR, hasClassification, loadedMap, loadedGrids) = self.buildConfiguration(
        loadSavedMap: loadSavedMap
      )
      self.resetGridStateLocked(lidarActive: hasLiDAR)
      if loadedMap, let grids = loadedGrids {
        self.grid = grids.grid
        self.semanticGrid = grids.semanticGrid
        self.gridDirty = true
      }
      self.isRunningSession = true
      self.lidarMeshActive = hasLiDAR
      self.meshClassificationActive = hasClassification
      self.loadedInitialWorldMap = loadedMap
      self.relocalizedFromSavedMap = false
      self.lastTrackingNormal = false
      self.latestWorldMappingStatus = "notAvailable"
      self.session = arSession
      arSession.run(config, options: [.resetTracking, .removeExistingAnchors])

      DispatchQueue.main.async {
        result([
          "started": true,
          "lidarMeshActive": hasLiDAR,
          "meshClassificationActive": hasClassification,
          "loadedSavedMap": loadedMap,
        ])
      }
    }
  }

  private func saveWorldMap(result: @escaping FlutterResult) {
    spatialQueue.async { [weak self] in
      guard let self = self, self.isRunningSession, let arSession = self.session else {
        DispatchQueue.main.async {
          result(["saved": false, "reason": "session_not_running"])
        }
        return
      }
      let expectedEpoch = self.currentMapPersistenceEpoch()
      let gridCopy = Data(self.grid)
      let semCopy = Data(self.semanticGrid)
      arSession.getCurrentWorldMap { [weak self] worldMap, error in
        guard let map = worldMap else {
          DispatchQueue.main.async {
            result(["saved": false, "reason": error?.localizedDescription ?? "world_map_unavailable"])
          }
          return
        }
        guard let self = self else {
          DispatchQueue.main.async {
            result(["saved": false, "reason": "disposed"])
          }
          return
        }
        self.worldIoQueue.async {
          guard self.currentMapPersistenceEpoch() == expectedEpoch else {
            DispatchQueue.main.async {
              result(["saved": false, "reason": "stale_map_epoch"])
            }
            return
          }
          do {
            let mapData = try NSKeyedArchiver.archivedData(
              withRootObject: map,
              requiringSecureCoding: true
            )
            guard let encoded = Self.encodeWorldBundle(
              grid: gridCopy,
              semanticGrid: semCopy,
              worldMapData: mapData
            ) else {
              DispatchQueue.main.async {
                result(["saved": false, "reason": "bundle_too_large"])
              }
              return
            }
            guard self.currentMapPersistenceEpoch() == expectedEpoch else {
              DispatchQueue.main.async {
                result(["saved": false, "reason": "stale_map_epoch"])
              }
              return
            }
            var bundleUrl = Self.worldBundleFileURL()
            try encoded.write(to: bundleUrl, options: [.atomic, .completeFileProtectionUnlessOpen])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? bundleUrl.setResourceValues(values)
            self.stateLock.lock()
            let epochStillValid = (self.mapPersistenceEpoch == expectedEpoch)
            if epochStillValid {
              self.hasSavedWorldMapCache = true
            }
            self.stateLock.unlock()
            guard epochStillValid else {
              try? FileManager.default.removeItem(at: bundleUrl)
              DispatchQueue.main.async {
                result(["saved": false, "reason": "stale_map_epoch"])
              }
              return
            }
            Self.removeLegacyWorldFiles()
            DispatchQueue.main.async {
              result(["saved": true])
            }
          } catch {
            DispatchQueue.main.async {
              result(["saved": false, "reason": error.localizedDescription])
            }
          }
        }
      }
    }
  }

  private func clearSavedWorldMap(result: @escaping FlutterResult) {
    spatialQueue.async { [weak self] in
      guard let self else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      let clearEpoch = self.bumpMapPersistenceEpoch()
      self.setHasSavedWorldMapCache(false)
      self.loadedInitialWorldMap = false
      self.relocalizedFromSavedMap = false
      self.worldIoQueue.async {
        try? FileManager.default.removeItem(at: Self.worldBundleFileURL())
        Self.removeLegacyWorldFiles()
        self.stateLock.lock()
        if self.mapPersistenceEpoch == clearEpoch {
          self.hasSavedWorldMapCache = false
        }
        self.stateLock.unlock()
        DispatchQueue.main.async { result(nil) }
      }
    }
  }

  private func stopSession(result: @escaping FlutterResult) {
    spatialQueue.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      self.isRunningSession = false
      self.lidarMeshActive = false
      self.lastTrackingNormal = false
      self.session?.pause()
      self.session?.delegate = nil
      self.session = nil
      self.stateLock.lock()
      self.streamEpoch &+= 1
      self.visionEpoch &+= 1
      self.latestSnapshotImage = nil
      self.latestSnapshotTimestamp = 0
      self.latestLidarMeshActive = false
      self.personDetectionEnabled = false
      self.clearCachedVisionLocked()
      self.stateLock.unlock()
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func resetMap(result: @escaping FlutterResult) {
    spatialQueue.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      _ = self.bumpMapPersistenceEpoch()
      self.resetGridStateLocked(lidarActive: self.lidarMeshActive)
      self.loadedInitialWorldMap = false
      self.relocalizedFromSavedMap = false
      self.lastTrackingNormal = false
      if self.isRunningSession, let arSession = self.session {
        let (config, hasLiDAR, hasClassification, _, _) = self.buildConfiguration(loadSavedMap: false)
        self.lidarMeshActive = hasLiDAR
        self.meshClassificationActive = hasClassification
        self.stateLock.lock()
        self.latestLidarMeshActive = hasLiDAR
        self.stateLock.unlock()
        arSession.run(config, options: [.resetTracking, .removeExistingAnchors])
      }
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func resetGridStateLocked(lidarActive: Bool) {
    grid = [UInt8](repeating: 0, count: gridWidth * gridHeight)
    semanticGrid = [UInt8](repeating: 0, count: gridWidth * gridHeight)
    gridDirty = true
    hasFloorAnchor = false
    floorAnchorId = nil
    estimatedFloorY = -0.11
    lastCamY = 0.0
    meshAnchorIds.removeAll()
    meshAnchorOccupiedCells.removeAll()
    meshAnchorFreeCells.removeAll()
    occupiedCellRefCount.removeAll()
    freeCellRefCount.removeAll()
    meshAnchorSemanticCells.removeAll()
    semanticCellAnchors.removeAll()
    meshAnchorLastProcessedAt.removeAll()
    lastTrackingNormal = false
    lastEventTime = 0
    lastGridEmitTime = 0
    lastSnapshotTime = 0
    stateLock.lock()
    streamEpoch &+= 1
    visionEpoch &+= 1
    latestSnapshotImage = nil
    latestSnapshotTimestamp = 0
    latestFloorY = -0.11
    latestLidarMeshActive = lidarActive
    clearCachedVisionLocked()
    stateLock.unlock()
  }

  private func rasterizeFrame(
    pixelBuffer: CVPixelBuffer,
    camera: ARCamera
  ) -> (cgImage: CGImage, viewMatrix: simd_float4x4, projectionMatrix: simd_float4x4, viewportSize: CGSize)? {
    let ciRaw = CIImage(cvPixelBuffer: pixelBuffer)
    let ext = ciRaw.extent
    guard ext.width > 0, ext.height > 0 else { return nil }
    let targetWidth: CGFloat = 640
    let targetHeight = max(1, (targetWidth * ext.height / ext.width).rounded())
    let viewportSize = CGSize(width: targetWidth, height: targetHeight)
    let sx = viewportSize.width / ext.width
    let sy = viewportSize.height / ext.height
    let normalized = ciRaw
      .transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
      .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
    guard let cgImg = ciContext.createCGImage(
      normalized,
      from: CGRect(origin: .zero, size: viewportSize)
    ) else {
      return nil
    }
    let vMat = camera.viewMatrix(for: .landscapeRight)
    let pMat = camera.projectionMatrix(
      for: .landscapeRight,
      viewportSize: viewportSize,
      zNear: 0.05,
      zFar: 10.0
    )
    return (cgImg, vMat, pMat, viewportSize)
  }

  // MARK: - ARSessionDelegate (serialized on spatialQueue)

  func session(_ session: ARSession, didUpdate frame: ARFrame) {
    guard isRunningSession else { return }

    let t = frame.camera.transform
    let camX = t.columns.3.x
    let camY = t.columns.3.y
    let camZ = t.columns.3.z
    lastCamY = camY
    if !hasFloorAnchor {
      estimatedFloorY = camY - 0.11
    }

    // ARKit カメラ (-Z 視線) の XZ 方位角 (Dart 基準: -Z=0, +X=+pi/2)
    let rearYawRad = Double(atan2(-t.columns.2.x, t.columns.2.z))
    let frontYawRad = Double(atan2(t.columns.2.x, -t.columns.2.z))

    let trackingStr: String
    let isTrackingNormal: Bool
    switch frame.camera.trackingState {
    case .normal:
      trackingStr = "normal"
      isTrackingNormal = true
      if loadedInitialWorldMap {
        relocalizedFromSavedMap = true
      }
    case .limited:
      trackingStr = "limited"
      isTrackingNormal = false
    case .notAvailable:
      trackingStr = "notAvailable"
      isTrackingNormal = false
    @unknown default:
      trackingStr = "limited"
      isTrackingNormal = false
    }
    lastTrackingNormal = isTrackingNormal

    let canMutateGrid = !((loadedInitialWorldMap && !relocalizedFromSavedMap) || !lastTrackingNormal)
    if canMutateGrid {
      // ロボット足元の半径 0.12m は常に通行可能として自己スタックを防止
      markDiskLocked(worldX: camX, worldZ: camZ, radiusM: 0.12, value: 1, overwriteOccupied: true)

      // LiDAR メッシュ未取得時の feature points フォールバック
      if !lidarMeshActive, let points = frame.rawFeaturePoints {
        let count = points.__count
        let ptr = points.__points
        for i in stride(from: 0, to: Int(count), by: 2) {
          let p = ptr[i]
          let relY = p.y - estimatedFloorY
          if relY >= 0.05 && relY <= 0.45 {
            markCellLocked(worldX: p.x, worldZ: p.z, value: 2, overwriteOccupied: true)
          } else if relY >= -0.06 && relY < 0.05 {
            markCellLocked(worldX: p.x, worldZ: p.z, value: 1, overwriteOccupied: false)
          }
        }
      }
    }

    let now = CFAbsoluteTimeGetCurrent()
    stateLock.lock()
    let wantPersonDetection = personDetectionEnabled
    stateLock.unlock()
    let snapshotMinInterval = max(0.35, eventMinIntervalSec)
    if wantPersonDetection && (now - lastSnapshotTime >= snapshotMinInterval) {
      lastSnapshotTime = now
      autoreleasepool {
        if let rasterized = rasterizeFrame(pixelBuffer: frame.capturedImage, camera: frame.camera) {
          stateLock.lock()
          latestSnapshotImage = rasterized.cgImage
          latestSnapshotTimestamp = now
          latestViewMatrix = rasterized.viewMatrix
          latestProjectionMatrix = rasterized.projectionMatrix
          latestViewportSize = rasterized.viewportSize
          latestFloorY = estimatedFloorY
          let shouldRunVision =
            personDetectionEnabled && !visionBusy && (now - lastVisionTime >= 0.40)
          var expectedVisionEpoch: UInt64 = 0
          if shouldRunVision {
            visionBusy = true
            lastVisionTime = now
            expectedVisionEpoch = visionEpoch
          }
          stateLock.unlock()
          if shouldRunVision {
            let cgImg = rasterized.cgImage
            let minEventInterval = eventMinIntervalSec
            visionQueue.async { [weak self] in
              self?.runSpatialVisionDetection(
                on: cgImg,
                epoch: expectedVisionEpoch,
                eventMinIntervalSec: minEventInterval,
                now: now
              )
            }
          }
        }
      }
    }

    guard now - lastEventTime >= eventMinIntervalSec else { return }
    lastEventTime = now

    switch frame.worldMappingStatus {
    case .notAvailable:
      latestWorldMappingStatus = "notAvailable"
    case .limited:
      latestWorldMappingStatus = "limited"
    case .extending:
      latestWorldMappingStatus = "extending"
    case .mapped:
      latestWorldMappingStatus = "mapped"
    @unknown default:
      latestWorldMappingStatus = "limited"
    }

    var gridBytes: FlutterStandardTypedData?
    var semanticGridBytes: FlutterStandardTypedData?
    if gridDirty && (now - lastGridEmitTime >= gridMinIntervalSec) {
      lastGridEmitTime = now
      gridDirty = false
      gridBytes = FlutterStandardTypedData(bytes: Data(grid))
      semanticGridBytes = FlutterStandardTypedData(bytes: Data(semanticGrid))
    }

    let payload = buildSpatialPayload(
      x: Double(camX),
      y: Double(camY),
      z: Double(camZ),
      frontYawRad: frontYawRad,
      rearYawRad: rearYawRad,
      trackingState: trackingStr,
      gridBytes: gridBytes,
      semanticGridBytes: semanticGridBytes
    )

    emitPayload(payload, epoch: currentEpoch())
  }

  func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
    processAnchorsLocked(anchors)
  }

  func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
    processAnchorsLocked(anchors)
  }

  func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
    guard isRunningSession else { return }
    for anchor in anchors {
      let id = anchor.identifier
      if id == floorAnchorId {
        hasFloorAnchor = false
        floorAnchorId = nil
      }
      applyAnchorOccupancyLocked(anchorId: id, newOccupied: [], newFree: [])
      applyAnchorSemanticCellsLocked(anchorId: id, newCells: [:])
      meshAnchorIds.remove(id)
      meshAnchorLastProcessedAt.removeValue(forKey: id)
    }
  }

  private static func semanticPriority(for code: UInt8) -> Int {
    switch code {
    case 3, 4, 5: // table, seat, door
      return 3
    case 2: // wall
      return 2
    case 1: // floor
      return 1
    default:
      return 0
    }
  }

  private func recomputeSemanticCellLocked(_ idx: Int) {
    guard idx >= 0 && idx < semanticGrid.count else { return }
    guard let contributors = semanticCellAnchors[idx], !contributors.isEmpty else {
      semanticCellAnchors.removeValue(forKey: idx)
      if semanticGrid[idx] != 0 {
        semanticGrid[idx] = 0
        gridDirty = true
      }
      return
    }
    var bestCode: UInt8 = 0
    var bestPri = -1
    for code in contributors.values {
      let pri = Self.semanticPriority(for: code)
      if pri > bestPri || (pri == bestPri && code > bestCode) {
        bestPri = pri
        bestCode = code
      }
    }
    if semanticGrid[idx] != bestCode {
      semanticGrid[idx] = bestCode
      gridDirty = true
    }
  }

  private func applyAnchorSemanticCellsLocked(anchorId: UUID, newCells: [Int: UInt8]) {
    let prevCells = meshAnchorSemanticCells[anchorId] ?? [:]
    if prevCells.isEmpty && newCells.isEmpty {
      return
    }
    if newCells.isEmpty {
      meshAnchorSemanticCells.removeValue(forKey: anchorId)
    } else {
      meshAnchorSemanticCells[anchorId] = newCells
    }
    for idx in prevCells.keys where newCells[idx] == nil {
      semanticCellAnchors[idx]?.removeValue(forKey: anchorId)
      recomputeSemanticCellLocked(idx)
    }
    for (idx, code) in newCells {
      if prevCells[idx] == code {
        continue
      }
      semanticCellAnchors[idx, default: [:]][anchorId] = code
      recomputeSemanticCellLocked(idx)
    }
  }

  private func applyAnchorOccupancyLocked(
    anchorId: UUID,
    newOccupied: Set<Int>,
    newFree: Set<Int>
  ) {
    let prevOccupied = meshAnchorOccupiedCells[anchorId] ?? Set<Int>()
    let prevFree = meshAnchorFreeCells[anchorId] ?? Set<Int>()
    if prevOccupied.isEmpty && newOccupied.isEmpty && prevFree.isEmpty && newFree.isEmpty {
      return
    }
    if newOccupied.isEmpty {
      meshAnchorOccupiedCells.removeValue(forKey: anchorId)
    } else {
      meshAnchorOccupiedCells[anchorId] = newOccupied
    }
    if newFree.isEmpty {
      meshAnchorFreeCells.removeValue(forKey: anchorId)
    } else {
      meshAnchorFreeCells[anchorId] = newFree
    }

    for idx in prevFree where !newFree.contains(idx) {
      let next = (freeCellRefCount[idx] ?? 1) - 1
      if next <= 0 {
        freeCellRefCount.removeValue(forKey: idx)
      } else {
        freeCellRefCount[idx] = next
      }
    }
    for idx in newFree where !prevFree.contains(idx) {
      freeCellRefCount[idx, default: 0] += 1
      if grid[idx] == 0 {
        grid[idx] = 1
        gridDirty = true
      }
    }

    for idx in prevOccupied where !newOccupied.contains(idx) {
      let next = (occupiedCellRefCount[idx] ?? 1) - 1
      if next <= 0 {
        occupiedCellRefCount.removeValue(forKey: idx)
        if grid[idx] == 2 {
          grid[idx] = (freeCellRefCount[idx] ?? 0) > 0 ? 1 : 0
          gridDirty = true
        }
      } else {
        occupiedCellRefCount[idx] = next
      }
    }
    for idx in newOccupied where !prevOccupied.contains(idx) {
      occupiedCellRefCount[idx, default: 0] += 1
      if grid[idx] != 2 {
        grid[idx] = 2
        gridDirty = true
      }
    }
  }

  private func clearCachedVisionLocked() {
    latestPersonDetected = false
    latestFaceDetected = false
    latestTargetCx = 0.5
    latestTargetCy = 0.5
    latestTargetWidth = 0.0
    latestTargetHeight = 0.0
    latestFaceWidth = 0.0
    latestFaceHeight = 0.0
    latestPersonWidth = 0.0
    latestPersonHeight = 0.0
    latestRecognizedPersonName = ""
    lastSpatialFaceIdTime = 0
  }

  private func runSpatialVisionDetection(
    on cgImage: CGImage,
    epoch expectedEpoch: UInt64,
    eventMinIntervalSec: Double,
    now: CFAbsoluteTime
  ) {
    defer {
      stateLock.lock()
      visionBusy = false
      stateLock.unlock()
    }
    stateLock.lock()
    let stillValid = personDetectionEnabled && visionEpoch == expectedEpoch
    let lastFaceIdTs = lastSpatialFaceIdTime
    let prevRecognizedName = latestRecognizedPersonName
    stateLock.unlock()
    guard stillValid else { return }

    autoreleasepool {
      let faceRequest = reusableFaceRectRequest
      var requests: [VNRequest] = [faceRequest]
      let humanRequest = reusableHumanRectRequest
      if let hReq = humanRequest {
        requests.append(hReq)
      }

      let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
      do {
        try handler.perform(requests)
        let largestFace = (faceRequest.results ?? []).max(by: {
          ($0.boundingBox.width * $0.boundingBox.height)
            < ($1.boundingBox.width * $1.boundingBox.height)
        })
        var largestHuman: VNHumanObservation?
        if #available(iOS 13.0, *), let hReq = humanRequest {
          largestHuman = (hReq.results ?? []).max(by: {
            ($0.boundingBox.width * $0.boundingBox.height)
              < ($1.boundingBox.width * $1.boundingBox.height)
          })
        }

        let faceDetected = largestFace != nil
        let personDetected = largestHuman != nil
        let faceWidth = largestFace.map { Double($0.boundingBox.width) } ?? 0.0
        let faceHeight = largestFace.map { Double($0.boundingBox.height) } ?? 0.0
        let personWidth = largestHuman.map { Double($0.boundingBox.width) } ?? 0.0
        let personHeight = largestHuman.map { Double($0.boundingBox.height) } ?? 0.0
        let targetBox = largestFace?.boundingBox ?? largestHuman?.boundingBox
        let cx = targetBox.map { Double($0.midX) } ?? 0.5
        let cy = targetBox.map { Double(1.0 - $0.midY) } ?? 0.5
        let width = targetBox.map { Double($0.width) } ?? 0.0
        let height = targetBox.map { Double($0.height) } ?? 0.0
        var recognizedPersonName = prevRecognizedName
        if let face = largestFace,
          face.boundingBox.width >= 0.10,
          eventMinIntervalSec < 0.25,
          FaceIdentityStore.shared.hasEnrolledPeople
        {
          let cooldown: Double = prevRecognizedName.isEmpty ? 1.2 : 3.5
          if (now - lastFaceIdTs) >= cooldown {
            if let match = FaceIdentityStore.shared.identifyFace(in: cgImage, faceBox: face.boundingBox) {
              recognizedPersonName = match.name
            } else {
              recognizedPersonName = ""
            }
            stateLock.lock()
            if personDetectionEnabled && visionEpoch == expectedEpoch {
              lastSpatialFaceIdTime = now
            }
            stateLock.unlock()
          }
        } else {
          recognizedPersonName = ""
        }

        stateLock.lock()
        if personDetectionEnabled && visionEpoch == expectedEpoch {
          latestFaceDetected = faceDetected
          latestPersonDetected = personDetected
          latestTargetCx = cx
          latestTargetCy = cy
          latestTargetWidth = width
          latestTargetHeight = height
          latestFaceWidth = faceWidth
          latestFaceHeight = faceHeight
          latestPersonWidth = personWidth
          latestPersonHeight = personHeight
          latestRecognizedPersonName = recognizedPersonName
        }
        stateLock.unlock()
      } catch {
        // 1フレーム失敗時はスキップ
      }
    }
  }

  private func buildSpatialPayload(
    x: Double,
    y: Double,
    z: Double,
    frontYawRad: Double,
    rearYawRad: Double,
    trackingState: String,
    gridBytes: FlutterStandardTypedData? = nil,
    semanticGridBytes: FlutterStandardTypedData? = nil
  ) -> SpatialEventDto {
    stateLock.lock()
    let personDetected = personDetectionEnabled && latestPersonDetected
    let faceDetected = personDetectionEnabled && latestFaceDetected
    let targetCx = latestTargetCx
    let targetCy = latestTargetCy
    let targetWidth = latestTargetWidth
    let targetHeight = latestTargetHeight
    let faceWidth = latestFaceWidth
    let faceHeight = latestFaceHeight
    let personWidth = latestPersonWidth
    let personHeight = latestPersonHeight
    let recognizedPersonName = personDetectionEnabled ? latestRecognizedPersonName : ""
    let hasSavedMap = hasSavedWorldMapCache
    stateLock.unlock()

    return SpatialEventDto(
      trackingState: trackingState,
      lidarMeshActive: lidarMeshActive,
      x: x,
      y: y,
      z: z,
      frontYawRad: frontYawRad,
      rearYawRad: rearYawRad,
      floorY: Double(estimatedFloorY),
      meshAnchorCount: Int64(meshAnchorIds.count),
      personDetected: personDetected,
      faceDetected: faceDetected,
      targetCx: targetCx,
      targetCy: targetCy,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
      faceWidth: faceWidth,
      faceHeight: faceHeight,
      personWidth: personWidth,
      personHeight: personHeight,
      meshClassificationActive: meshClassificationActive,
      worldMappingStatus: latestWorldMappingStatus,
      relocalizedFromSavedMap: relocalizedFromSavedMap,
      hasSavedWorldMap: hasSavedMap,
      recognizedPersonName: recognizedPersonName,
      gridBytes: gridBytes,
      semanticGridBytes: semanticGridBytes,
      gridWidth: Int64(gridWidth),
      gridHeight: Int64(gridHeight),
      cellSizeM: Double(cellSizeM),
      originX: Double(originX),
      originZ: Double(originZ)
    )
  }

  func session(_ session: ARSession, didFailWithError error: Error) {
    guard isRunningSession else { return }
    let payload = buildSpatialPayload(
      x: 0.0,
      y: Double(lastCamY),
      z: 0.0,
      frontYawRad: 0.0,
      rearYawRad: Double.pi,
      trackingState: "notAvailable"
    )
    emitPayload(payload, epoch: currentEpoch())
  }

  private func processAnchorsLocked(_ anchors: [ARAnchor]) {
    guard isRunningSession else { return }
    guard !((loadedInitialWorldMap && !relocalizedFromSavedMap) || !lastTrackingNormal) else {
      return
    }
    let now = CFAbsoluteTimeGetCurrent()
    let meshMinInterval = max(0.25, gridMinIntervalSec)
    for anchor in anchors {
      if let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal {
        let planeY = plane.transform.columns.3.y + plane.center.y
        // カメラ高さより低い水平面のうち最も低い平面（または同床アンカー更新）のみ採用
        if planeY <= lastCamY - 0.04 {
          if !hasFloorAnchor || planeY < estimatedFloorY {
            estimatedFloorY = planeY
            floorAnchorId = plane.identifier
            hasFloorAnchor = true
          } else if plane.identifier == floorAnchorId {
            estimatedFloorY = planeY
          }
        }
        // テーブル天板や椅子座面を通行可能扱いしないよう床面近傍のみを塗る
        guard hasFloorAnchor, abs(planeY - estimatedFloorY) <= 0.05 else {
          continue
        }
        let ext = plane.extent
        let halfX = min(1.5, ext.x * 0.5)
        let halfZ = min(1.5, ext.z * 0.5)
        var lx = -halfX
        while lx <= halfX {
          var lz = -halfZ
          while lz <= halfZ {
            let localPt = SIMD4<Float>(plane.center.x + lx, 0, plane.center.z + lz, 1.0)
            let worldPt = plane.transform * localPt
            markCellLocked(worldX: worldPt.x, worldZ: worldPt.z, value: 1, overwriteOccupied: false)
            lz += cellSizeM
          }
          lx += cellSizeM
        }
      } else if let meshAnchor = anchor as? ARMeshAnchor {
        let id = meshAnchor.identifier
        let isNew = meshAnchorIds.insert(id).inserted
        if !isNew, let lastAt = meshAnchorLastProcessedAt[id], (now - lastAt) < meshMinInterval {
          continue
        }
        meshAnchorLastProcessedAt[id] = now
        updateGridFromMeshLocked(meshAnchor)
      }
    }
  }

  private func updateGridFromMeshLocked(_ anchor: ARMeshAnchor) {
    let geometry = anchor.geometry
    let vertices = geometry.vertices
    let packedPointSize = 3 * MemoryLayout<Float>.size
    guard vertices.format == .float3,
      vertices.componentsPerVector == 3,
      vertices.count > 0,
      vertices.stride >= packedPointSize
    else { return }

    let requiredBytes =
      vertices.offset + vertices.stride * (vertices.count - 1) + packedPointSize
    guard requiredBytes <= vertices.buffer.length else { return }

    let rawBase = vertices.buffer.contents()
    let floatSize = MemoryLayout<Float>.size
    var newOccupied = Set<Int>()
    var newFree = Set<Int>()
    for i in stride(from: 0, to: vertices.count, by: 4) {
      let ptr = rawBase.advanced(by: vertices.offset + vertices.stride * i)
      let lx = ptr.loadUnaligned(as: Float.self)
      let ly = ptr.advanced(by: floatSize).loadUnaligned(as: Float.self)
      let lz = ptr.advanced(by: floatSize * 2).loadUnaligned(as: Float.self)
      let localPos = SIMD3<Float>(lx, ly, lz)
      let worldPos = anchor.transform * SIMD4<Float>(localPos, 1.0)
      let relY = worldPos.y - estimatedFloorY
      if relY >= 0.05 && relY <= 0.45 {
        let gx = Int(floor((worldPos.x - originX) / cellSizeM))
        let gz = Int(floor((worldPos.z - originZ) / cellSizeM))
        if gx >= 0 && gx < gridWidth && gz >= 0 && gz < gridHeight {
          newOccupied.insert(gz * gridWidth + gx)
        }
      } else if relY >= -0.06 && relY < 0.05 {
        let gx = Int(floor((worldPos.x - originX) / cellSizeM))
        let gz = Int(floor((worldPos.z - originZ) / cellSizeM))
        if gx >= 0 && gx < gridWidth && gz >= 0 && gz < gridHeight {
          newFree.insert(gz * gridWidth + gx)
        }
      }
    }
    applyAnchorOccupancyLocked(
      anchorId: anchor.identifier,
      newOccupied: newOccupied,
      newFree: newFree
    )

    // ARMeshClassification（床・壁・テーブル・椅子/ソファ・ドア）をセマンティック格子へ反映
    if let classification = geometry.classification,
      classification.format == .uchar,
      classification.count > 0
    {
      let faces = geometry.faces
      let faceCount = min(classification.count, faces.count)
      let idxPerFace = faces.indexCountPerPrimitive
      let bytesPerIdx = faces.bytesPerIndex
      if idxPerFace >= 3 && (bytesPerIdx == 2 || bytesPerIdx == 4) {
        var newSemanticCells: [Int: UInt8] = [:]
        let faceBufBase = faces.buffer.contents()
        let faceBufLen = faces.buffer.length
        let classBufBase = classification.buffer.contents()
        let classBufLen = classification.buffer.length
        for f in stride(from: 0, to: faceCount, by: 2) {
          let cOff = classification.offset + classification.stride * f
          guard cOff < classBufLen else { break }
          let rawClass = classBufBase.advanced(by: cOff).load(as: UInt8.self)
          guard let meshClass = ARMeshClassification(rawValue: Int(rawClass)) else { continue }
          let semCode: UInt8
          switch meshClass {
          case .floor:
            semCode = 1
          case .wall:
            semCode = 2
          case .table:
            semCode = 3
          case .seat:
            semCode = 4
          case .door:
            semCode = 5
          case .ceiling, .window, .none:
            continue
          @unknown default:
            semCode = 6
          }

          let faceByteOff = f * idxPerFace * bytesPerIdx
          guard faceByteOff + bytesPerIdx <= faceBufLen else { break }
          let vIdx: Int
          if bytesPerIdx == 4 {
            vIdx = Int(faceBufBase.advanced(by: faceByteOff).loadUnaligned(as: UInt32.self))
          } else {
            vIdx = Int(faceBufBase.advanced(by: faceByteOff).loadUnaligned(as: UInt16.self))
          }
          guard vIdx >= 0 && vIdx < vertices.count else { continue }
          let vPtr = rawBase.advanced(by: vertices.offset + vertices.stride * vIdx)
          let lx = vPtr.loadUnaligned(as: Float.self)
          let ly = vPtr.advanced(by: floatSize).loadUnaligned(as: Float.self)
          let lz = vPtr.advanced(by: floatSize * 2).loadUnaligned(as: Float.self)
          let worldPos = anchor.transform * SIMD4<Float>(lx, ly, lz, 1.0)
          let relY = worldPos.y - estimatedFloorY
          guard relY >= -0.08 && relY <= 1.65 else { continue }
          let gx = Int(floor((worldPos.x - originX) / cellSizeM))
          let gz = Int(floor((worldPos.z - originZ) / cellSizeM))
          guard gx >= 0 && gx < gridWidth && gz >= 0 && gz < gridHeight else { continue }
          let idx = gz * gridWidth + gx
          if let existing = newSemanticCells[idx] {
            let existingPri = Self.semanticPriority(for: existing)
            let newPri = Self.semanticPriority(for: semCode)
            if newPri > existingPri || (newPri == existingPri && semCode > existing) {
              newSemanticCells[idx] = semCode
            }
          } else {
            newSemanticCells[idx] = semCode
          }
        }
        applyAnchorSemanticCellsLocked(anchorId: anchor.identifier, newCells: newSemanticCells)
      }
    } else {
      applyAnchorSemanticCellsLocked(anchorId: anchor.identifier, newCells: [:])
    }
  }

  private func markCellLocked(
    worldX: Float,
    worldZ: Float,
    value: UInt8,
    overwriteOccupied: Bool
  ) {
    let gx = Int(floor((worldX - originX) / cellSizeM))
    let gz = Int(floor((worldZ - originZ) / cellSizeM))
    guard gx >= 0, gx < gridWidth, gz >= 0, gz < gridHeight else { return }
    let idx = gz * gridWidth + gx
    let current = grid[idx]
    if current == 2 && !overwriteOccupied {
      return
    }
    if current != value {
      grid[idx] = value
      gridDirty = true
    }
  }

  private func markDiskLocked(
    worldX: Float,
    worldZ: Float,
    radiusM: Float,
    value: UInt8,
    overwriteOccupied: Bool
  ) {
    let steps = max(1, Int(ceil(radiusM / cellSizeM)))
    for dz in -steps...steps {
      for dx in -steps...steps {
        let offX = Float(dx) * cellSizeM
        let offZ = Float(dz) * cellSizeM
        if offX * offX + offZ * offZ <= radiusM * radiusM {
          markCellLocked(
            worldX: worldX + offX,
            worldZ: worldZ + offZ,
            value: value,
            overwriteOccupied: overwriteOccupied
          )
        }
      }
    }
  }

  // MARK: - RoBart AnnotatingCamera Snapshot

  private func captureAnnotatedJpeg(
    waypoints: [[String: Any]],
    quality: Double,
    result: @escaping FlutterResult
  ) {
    let now = CFAbsoluteTimeGetCurrent()
    stateLock.lock()
    let cachedImg = latestSnapshotImage
    let cachedTs = latestSnapshotTimestamp
    let cachedVMat = latestViewMatrix
    let cachedPMat = latestProjectionMatrix
    let cachedViewport = latestViewportSize
    let cachedFloorY = latestFloorY
    let cachedLidarOn = latestLidarMeshActive
    stateLock.unlock()

    if let image = cachedImg, (now - cachedTs) <= 0.5 {
      encodeAnnotatedJpeg(
        image: image,
        vMat: cachedVMat,
        pMat: cachedPMat,
        viewport: cachedViewport,
        floorY: cachedFloorY,
        lidarOn: cachedLidarOn,
        waypoints: waypoints,
        quality: quality,
        result: result
      )
      return
    }

    // キャッシュ未作成・古い場合は spatialQueue 上で currentFrame からオンデマンド生成
    spatialQueue.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      var captured: (cgImage: CGImage, viewMatrix: simd_float4x4, projectionMatrix: simd_float4x4, viewportSize: CGSize)?
      let floorY = self.estimatedFloorY
      let lidarOn = self.lidarMeshActive
      if let frame = self.session?.currentFrame {
        autoreleasepool {
          captured = self.rasterizeFrame(pixelBuffer: frame.capturedImage, camera: frame.camera)
        }
      }
      guard let rasterized = captured else {
        if let fallbackImg = cachedImg {
          self.encodeAnnotatedJpeg(
            image: fallbackImg,
            vMat: cachedVMat,
            pMat: cachedPMat,
            viewport: cachedViewport,
            floorY: cachedFloorY,
            lidarOn: cachedLidarOn,
            waypoints: waypoints,
            quality: quality,
            result: result
          )
        } else {
          DispatchQueue.main.async { result(nil) }
        }
        return
      }
      let snapNow = CFAbsoluteTimeGetCurrent()
      self.stateLock.lock()
      self.latestSnapshotImage = rasterized.cgImage
      self.latestSnapshotTimestamp = snapNow
      self.latestViewMatrix = rasterized.viewMatrix
      self.latestProjectionMatrix = rasterized.projectionMatrix
      self.latestViewportSize = rasterized.viewportSize
      self.latestFloorY = floorY
      self.latestLidarMeshActive = lidarOn
      self.stateLock.unlock()

      self.encodeAnnotatedJpeg(
        image: rasterized.cgImage,
        vMat: rasterized.viewMatrix,
        pMat: rasterized.projectionMatrix,
        viewport: rasterized.viewportSize,
        floorY: floorY,
        lidarOn: lidarOn,
        waypoints: waypoints,
        quality: quality,
        result: result
      )
    }
  }

  private func encodeAnnotatedJpeg(
    image: CGImage,
    vMat: simd_float4x4,
    pMat: simd_float4x4,
    viewport: CGSize,
    floorY: Float,
    lidarOn: Bool,
    waypoints: [[String: Any]],
    quality: Double,
    result: @escaping FlutterResult
  ) {
    let vpMatrix = pMat * vMat
    // ARSessionDelegate の spatialQueue を止めないよう専用 encodeQueue + 1x レンダラーで生成
    encodeQueue.async {
      autoreleasepool {
        let renderer = PixelImageRenderer.makeRenderer(size: viewport)
        let annotated = renderer.image { ctx in
          UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: viewport))
          let cgCtx = ctx.cgContext

          // モードバッジ
          let label: NSString = lidarOn ? " ARKit LiDAR SLAM " : " ARKit SLAM "
          let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 13),
            .foregroundColor: UIColor.white,
            .backgroundColor: UIColor.systemIndigo.withAlphaComponent(0.8),
          ]
          label.draw(at: CGPoint(x: 10, y: 10), withAttributes: badgeAttrs)

          let numAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 15),
            .foregroundColor: UIColor.white,
          ]

          for wp in waypoints {
            guard let idNum = wp["id"] as? Int,
              let wx = (wp["x"] as? NSNumber)?.floatValue,
              let wz = (wp["z"] as? NSNumber)?.floatValue
            else { continue }

            let worldPos = SIMD4<Float>(wx, floorY + 0.02, wz, 1.0)
            let viewPos = vMat * worldPos
            // ARKit カメラ前方は z < 0
            guard viewPos.z < -0.15 else { continue }

            let clip = vpMatrix * worldPos
            guard abs(clip.w) > 0.0001 else { continue }
            let ndcX = clip.x / clip.w
            let ndcY = clip.y / clip.w
            guard ndcX >= -0.92, ndcX <= 0.92, ndcY >= -0.92, ndcY <= 0.92 else { continue }

            let px = CGFloat(ndcX * 0.5 + 0.5) * viewport.width
            let py = CGFloat(0.5 - ndcY * 0.5) * viewport.height
            let radius: CGFloat = 15
            let circleRect = CGRect(
              x: px - radius,
              y: py - radius,
              width: radius * 2,
              height: radius * 2
            )

            cgCtx.setFillColor(UIColor.systemTeal.withAlphaComponent(0.88).cgColor)
            cgCtx.fillEllipse(in: circleRect)
            cgCtx.setStrokeColor(UIColor.white.cgColor)
            cgCtx.setLineWidth(2.2)
            cgCtx.strokeEllipse(in: circleRect)

            let text = "\(idNum)" as NSString
            let textSize = text.size(withAttributes: numAttrs)
            text.draw(
              at: CGPoint(x: px - textSize.width / 2, y: py - textSize.height / 2),
              withAttributes: numAttrs
            )
          }
        }

        let data = annotated.jpegData(compressionQuality: CGFloat(quality))
        DispatchQueue.main.async {
          if let jpeg = data {
            result(FlutterStandardTypedData(bytes: jpeg))
          } else {
            result(nil)
          }
        }
      }
    }
  }
}
