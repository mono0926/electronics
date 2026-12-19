import ARKit
import CoreImage
import Flutter
import UIKit
import Vision
import simd

final class ArkitSpatialPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, ARSessionDelegate {
  private struct PersistedWorldBundle: Codable {
    var worldMapData: Data
    var grid: Data
    var semanticGrid: Data
  }

  private static let maxWorldBundleBytes = 64 * 1024 * 1024

  private let spatialQueue = DispatchQueue(label: "ai_bot.spatial.worker")
  private let encodeQueue = DispatchQueue(label: "ai_bot.spatial.encode", qos: .userInitiated)
  private let visionQueue = DispatchQueue(label: "ai_bot.spatial.vision", qos: .userInitiated)
  private let spatialQueueKey = DispatchSpecificKey<UInt8>()
  private let stateLock = NSLock()
  private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

  private var session: ARSession?
  private var eventSink: FlutterEventSink?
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
  private var meshAnchorSemanticCells: [UUID: Set<Int>] = [:]
  private var lifecycleObservers: [NSObjectProtocol] = []
  private var lastEventTime: CFAbsoluteTime = 0
  private var lastGridEmitTime: CFAbsoluteTime = 0
  private var lastSnapshotTime: CFAbsoluteTime = 0
  private var eventMinIntervalSec: Double = 0.12
  private var gridMinIntervalSec: Double = 0.45

  // 最新スナップショット（AnnotatingCamera 用、ARFrame / CVPixelBuffer 自体は保持しない）
  private var latestSnapshotImage: CGImage?
  private var latestViewMatrix = matrix_identity_float4x4
  private var latestProjectionMatrix = matrix_identity_float4x4
  private var latestViewportSize = CGSize(width: 640, height: 480)
  private var latestFloorY: Float = -0.11
  private var latestLidarMeshActive = false

  // かくれんぼ探索中のみ有効化される ARKit 映像上での Apple Vision 人/顔検出キャッシュ
  private var personDetectionEnabled = false
  private var visionBusy = false
  private var lastVisionTime: CFAbsoluteTime = 0
  private var latestPersonDetected = false
  private var latestFaceDetected = false
  private var latestTargetCx = 0.5
  private var latestTargetCy = 0.5
  private var latestTargetWidth = 0.0
  private var latestTargetHeight = 0.0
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
    self.hasSavedWorldMapCache = FileManager.default.fileExists(atPath: Self.worldBundleFileURL().path)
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
      let (config, hasLiDAR, hasClassification, _, _) = self.buildConfiguration(loadSavedMap: false)
      self.lidarMeshActive = hasLiDAR
      self.meshClassificationActive = hasClassification
      arSession.run(config, options: [])
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ArkitSpatialPlugin()
    let methodChannel = FlutterMethodChannel(
      name: "ai_bot/spatial",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)

    let eventChannel = FlutterEventChannel(
      name: "ai_bot/spatial_events",
      binaryMessenger: registrar.messenger()
    )
    eventChannel.setStreamHandler(instance)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    stateLock.lock()
    eventSink = events
    stateLock.unlock()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stateLock.lock()
    eventSink = nil
    streamEpoch &+= 1
    stateLock.unlock()
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(ARWorldTrackingConfiguration.isSupported)
    case "isLiDARMeshSupported":
      result(ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh))
    case "start":
      let args = call.arguments as? [String: Any]
      let loadSavedMap = args?["loadSavedMap"] as? Bool ?? true
      startSession(loadSavedMap: loadSavedMap, result: result)
    case "stop":
      stopSession(result: result)
    case "resetMap":
      resetMap(result: result)
    case "saveWorldMap":
      saveWorldMap(result: result)
    case "hasSavedWorldMap":
      result(getHasSavedWorldMapCache())
    case "clearSavedWorldMap":
      clearSavedWorldMap(result: result)
    case "captureAnnotatedJpeg":
      let args = call.arguments as? [String: Any]
      let waypoints = args?["waypoints"] as? [[String: Any]] ?? []
      let quality = args?["quality"] as? Double ?? 0.65
      captureAnnotatedJpeg(waypoints: waypoints, quality: quality, result: result)
    case "setThrottle":
      let args = call.arguments as? [String: Any]
      let eventSec = max(0.08, min(1.0, args?["eventIntervalSec"] as? Double ?? 0.12))
      let gridSec = max(0.30, min(3.0, args?["gridIntervalSec"] as? Double ?? 0.45))
      spatialQueue.async { [weak self] in
        self?.eventMinIntervalSec = eventSec
        self?.gridMinIntervalSec = gridSec
        DispatchQueue.main.async { result(nil) }
      }
    case "setPersonDetectionEnabled":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? false
      stateLock.lock()
      personDetectionEnabled = enabled
      if !enabled {
        clearCachedVisionLocked()
      }
      stateLock.unlock()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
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

  private func currentEpoch() -> UInt64 {
    stateLock.lock()
    defer { stateLock.unlock() }
    return streamEpoch
  }

  private func emitPayload(_ payload: [String: Any], epoch expectedEpoch: UInt64) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.stateLock.lock()
      let ok = (self.streamEpoch == expectedEpoch)
      let sink = self.eventSink
      self.stateLock.unlock()
      if ok {
        sink?(payload)
      }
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
      let bundleUrl = Self.worldBundleFileURL()
      let expected = gridWidth * gridHeight
      if let resourceValues = try? bundleUrl.resourceValues(forKeys: [.fileSizeKey]),
        let fileSize = resourceValues.fileSize,
        fileSize > 0,
        fileSize <= Self.maxWorldBundleBytes,
        let raw = try? Data(contentsOf: bundleUrl),
        let bundle = try? JSONDecoder().decode(PersistedWorldBundle.self, from: raw),
        let worldMap = try? NSKeyedUnarchiver.unarchivedObject(
          ofClass: ARWorldMap.self,
          from: bundle.worldMapData
        )
      {
        config.initialWorldMap = worldMap
        loadedMap = true
        if bundle.grid.count == expected && bundle.semanticGrid.count == expected {
          loadedGrids = (Array(bundle.grid), Array(bundle.semanticGrid))
        }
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

      self.mapPersistenceEpoch &+= 1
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
      let expectedEpoch = self.mapPersistenceEpoch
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
        self.spatialQueue.async {
          guard self.mapPersistenceEpoch == expectedEpoch else {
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
            let bundle = PersistedWorldBundle(
              worldMapData: mapData,
              grid: gridCopy,
              semanticGrid: semCopy
            )
            let encoded = try JSONEncoder().encode(bundle)
            guard encoded.count <= Self.maxWorldBundleBytes else {
              DispatchQueue.main.async {
                result(["saved": false, "reason": "bundle_too_large"])
              }
              return
            }
            var bundleUrl = Self.worldBundleFileURL()
            try encoded.write(to: bundleUrl, options: [.atomic, .completeFileProtectionUnlessOpen])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? bundleUrl.setResourceValues(values)
            Self.removeLegacyWorldFiles()
            self.setHasSavedWorldMapCache(true)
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
      self?.mapPersistenceEpoch &+= 1
      try? FileManager.default.removeItem(at: Self.worldBundleFileURL())
      Self.removeLegacyWorldFiles()
      self?.setHasSavedWorldMapCache(false)
      self?.loadedInitialWorldMap = false
      self?.relocalizedFromSavedMap = false
      DispatchQueue.main.async { result(nil) }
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
      self.latestSnapshotImage = nil
      self.latestLidarMeshActive = false
      self.personDetectionEnabled = false
      self.visionBusy = false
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
      self.mapPersistenceEpoch &+= 1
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
    meshAnchorSemanticCells.removeAll()
    lastTrackingNormal = false
    lastEventTime = 0
    lastGridEmitTime = 0
    lastSnapshotTime = 0
    stateLock.lock()
    streamEpoch &+= 1
    latestSnapshotImage = nil
    latestFloorY = -0.11
    latestLidarMeshActive = lidarActive
    visionBusy = false
    clearCachedVisionLocked()
    stateLock.unlock()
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
    if now - lastSnapshotTime >= 0.33 {
      lastSnapshotTime = now
      autoreleasepool {
        let ciRaw = CIImage(cvPixelBuffer: frame.capturedImage)
        let ext = ciRaw.extent
        if ext.width > 0, ext.height > 0 {
          let targetWidth: CGFloat = 640
          let targetHeight = max(1, (targetWidth * ext.height / ext.width).rounded())
          let viewportSize = CGSize(width: targetWidth, height: targetHeight)
          let sx = viewportSize.width / ext.width
          let sy = viewportSize.height / ext.height
          let normalized = ciRaw
            .transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
          if let cgImg = ciContext.createCGImage(
            normalized,
            from: CGRect(origin: .zero, size: viewportSize)
          ) {
            let vMat = frame.camera.viewMatrix(for: .landscapeRight)
            let pMat = frame.camera.projectionMatrix(
              for: .landscapeRight,
              viewportSize: viewportSize,
              zNear: 0.05,
              zFar: 10.0
            )
            stateLock.lock()
            latestSnapshotImage = cgImg
            latestViewMatrix = vMat
            latestProjectionMatrix = pMat
            latestViewportSize = viewportSize
            latestFloorY = estimatedFloorY
            let shouldRunVision =
              personDetectionEnabled && !visionBusy && (now - lastVisionTime >= 0.40)
            if shouldRunVision {
              visionBusy = true
              lastVisionTime = now
            }
            stateLock.unlock()
            if shouldRunVision {
              visionQueue.async { [weak self] in
                self?.runSpatialVisionDetection(on: cgImg)
              }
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

    var payload = buildSpatialPayload(
      x: Double(camX),
      y: Double(camY),
      z: Double(camZ),
      frontYawRad: frontYawRad,
      rearYawRad: rearYawRad,
      trackingState: trackingStr
    )

    if gridDirty && (now - lastGridEmitTime >= gridMinIntervalSec) {
      lastGridEmitTime = now
      gridDirty = false
      payload["gridBytes"] = FlutterStandardTypedData(bytes: Data(grid))
      payload["semanticGridBytes"] = FlutterStandardTypedData(bytes: Data(semanticGrid))
    }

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
    var removedCells = Set<Int>()
    var removedSemanticCells = Set<Int>()
    for anchor in anchors {
      if anchor.identifier == floorAnchorId {
        hasFloorAnchor = false
        floorAnchorId = nil
      }
      if let prevCells = meshAnchorOccupiedCells.removeValue(forKey: anchor.identifier) {
        removedCells.formUnion(prevCells)
      }
      if let prevSemCells = meshAnchorSemanticCells.removeValue(forKey: anchor.identifier) {
        removedSemanticCells.formUnion(prevSemCells)
      }
      meshAnchorIds.remove(anchor.identifier)
    }
    clearReleasedOccupiedCellsLocked(removedCells)
    clearReleasedSemanticCellsLocked(removedSemanticCells)
  }

  private func clearReleasedOccupiedCellsLocked(_ candidateIndices: Set<Int>) {
    guard !candidateIndices.isEmpty else { return }
    for idx in candidateIndices {
      guard idx >= 0 && idx < grid.count && grid[idx] == 2 else { continue }
      let stillOccupied = meshAnchorOccupiedCells.values.contains { $0.contains(idx) }
      if !stillOccupied {
        grid[idx] = 1
        gridDirty = true
      }
    }
  }

  private func clearReleasedSemanticCellsLocked(_ candidateIndices: Set<Int>) {
    guard !candidateIndices.isEmpty else { return }
    for idx in candidateIndices {
      guard idx >= 0 && idx < semanticGrid.count && semanticGrid[idx] != 0 else { continue }
      let stillTagged = meshAnchorSemanticCells.values.contains { $0.contains(idx) }
      if !stillTagged {
        semanticGrid[idx] = 0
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
    latestRecognizedPersonName = ""
  }

  private func runSpatialVisionDetection(on cgImage: CGImage) {
    defer {
      stateLock.lock()
      visionBusy = false
      stateLock.unlock()
    }
    stateLock.lock()
    let stillEnabled = personDetectionEnabled
    stateLock.unlock()
    guard stillEnabled else { return }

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
        let targetBox = largestFace?.boundingBox ?? largestHuman?.boundingBox
        let cx = targetBox.map { Double($0.midX) } ?? 0.5
        let cy = targetBox.map { Double(1.0 - $0.midY) } ?? 0.5
        let width = targetBox.map { Double($0.width) } ?? 0.0
        let height = targetBox.map { Double($0.height) } ?? 0.0
        var recognizedPersonName = ""
        if let face = largestFace,
          face.boundingBox.width >= 0.10,
          FaceIdentityStore.shared.hasEnrolledPeople,
          let match = FaceIdentityStore.shared.identifyFace(in: cgImage, faceBox: face.boundingBox)
        {
          recognizedPersonName = match.name
        }

        stateLock.lock()
        if personDetectionEnabled {
          latestFaceDetected = faceDetected
          latestPersonDetected = personDetected
          latestTargetCx = cx
          latestTargetCy = cy
          latestTargetWidth = width
          latestTargetHeight = height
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
    trackingState: String
  ) -> [String: Any] {
    stateLock.lock()
    let personDetected = personDetectionEnabled && latestPersonDetected
    let faceDetected = personDetectionEnabled && latestFaceDetected
    let targetCx = latestTargetCx
    let targetCy = latestTargetCy
    let targetWidth = latestTargetWidth
    let targetHeight = latestTargetHeight
    let recognizedPersonName = personDetectionEnabled ? latestRecognizedPersonName : ""
    let hasSavedMap = hasSavedWorldMapCache
    stateLock.unlock()

    return [
      "x": x,
      "y": y,
      "z": z,
      "frontYawRad": frontYawRad,
      "rearYawRad": rearYawRad,
      "floorY": Double(estimatedFloorY),
      "trackingState": trackingState,
      "lidarMeshActive": lidarMeshActive,
      "meshClassificationActive": meshClassificationActive,
      "worldMappingStatus": latestWorldMappingStatus,
      "relocalizedFromSavedMap": relocalizedFromSavedMap,
      "hasSavedWorldMap": hasSavedMap,
      "meshAnchorCount": meshAnchorIds.count,
      "gridWidth": gridWidth,
      "gridHeight": gridHeight,
      "cellSizeM": Double(cellSizeM),
      "originX": Double(originX),
      "originZ": Double(originZ),
      "personDetected": personDetected,
      "faceDetected": faceDetected,
      "targetCx": targetCx,
      "targetCy": targetCy,
      "targetWidth": targetWidth,
      "targetHeight": targetHeight,
      "recognizedPersonName": recognizedPersonName,
    ]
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
        meshAnchorIds.insert(meshAnchor.identifier)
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
        markCellLocked(worldX: worldPos.x, worldZ: worldPos.z, value: 2, overwriteOccupied: true)
      } else if relY >= -0.06 && relY < 0.05 {
        markCellLocked(worldX: worldPos.x, worldZ: worldPos.z, value: 1, overwriteOccupied: false)
      }
    }
    let prevOccupied = meshAnchorOccupiedCells[anchor.identifier] ?? Set<Int>()
    meshAnchorOccupiedCells[anchor.identifier] = newOccupied
    let released = prevOccupied.subtracting(newOccupied)
    clearReleasedOccupiedCellsLocked(released)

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
        var newSemanticCells = Set<Int>()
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
          newSemanticCells.insert(idx)
          // 家具・ドア（3..5）は床（1）や壁（2）より優先して表示
          let cur = semanticGrid[idx]
          if cur == 0 || cur == 1 || (semCode >= 3 && semCode <= 5) {
            if cur != semCode {
              semanticGrid[idx] = semCode
              gridDirty = true
            }
          }
        }
        let prevSemantic = meshAnchorSemanticCells[anchor.identifier] ?? Set<Int>()
        meshAnchorSemanticCells[anchor.identifier] = newSemanticCells
        let releasedSemantic = prevSemantic.subtracting(newSemanticCells)
        clearReleasedSemanticCellsLocked(releasedSemantic)
      }
    } else if let prevSemantic = meshAnchorSemanticCells.removeValue(forKey: anchor.identifier) {
      clearReleasedSemanticCellsLocked(prevSemantic)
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
    stateLock.lock()
    let cgImg = latestSnapshotImage
    let vMat = latestViewMatrix
    let pMat = latestProjectionMatrix
    let viewport = latestViewportSize
    let floorY = latestFloorY
    let lidarOn = latestLidarMeshActive
    stateLock.unlock()

    guard let image = cgImg else {
      DispatchQueue.main.async { result(nil) }
      return
    }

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
