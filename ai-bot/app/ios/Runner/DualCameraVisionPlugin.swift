import AVFoundation
import CoreGraphics
import CoreImage
import Flutter
import UIKit
import Vision

final class DualCameraVisionPlugin: NSObject, FlutterPlugin, FlutterStreamHandler,
  AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureDepthDataOutputDelegate
{
  private let sessionQueue = DispatchQueue(label: "ai_bot.camera.session")
  private let visionQueue = DispatchQueue(label: "ai_bot.camera.vision")
  private let depthQueue = DispatchQueue(label: "ai_bot.camera.depth")
  private let telephotoQueue = DispatchQueue(label: "ai_bot.camera.telephoto")
  private let encodeQueue = DispatchQueue(label: "ai_bot.camera.encode", qos: .userInitiated)
  private let sessionQueueKey = DispatchSpecificKey<UInt8>()
  private let frameLock = NSLock()
  private let depthLock = NSLock()
  private let stateLock = NSLock()
  private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

  private var _visionMinIntervalSec: Double = 0.066
  private var visionMinIntervalSec: Double {
    get {
      stateLock.lock()
      defer { stateLock.unlock() }
      return _visionMinIntervalSec
    }
    set {
      stateLock.lock()
      _visionMinIntervalSec = newValue
      stateLock.unlock()
    }
  }

  private var captureSession: AVCaptureSession?
  private var _frontOutput: AVCaptureVideoDataOutput?
  private var frontOutput: AVCaptureVideoDataOutput? {
    get {
      stateLock.lock()
      defer { stateLock.unlock() }
      return _frontOutput
    }
    set {
      stateLock.lock()
      _frontOutput = newValue
      stateLock.unlock()
    }
  }
  private var rearOutput: AVCaptureVideoDataOutput?
  private var depthOutput: AVCaptureDepthDataOutput?

  private var latestFrontImage: CGImage?
  private var latestRearImage: CGImage?

  private var _isDualActive = false
  private var isDualActive: Bool {
    get {
      stateLock.lock()
      defer { stateLock.unlock() }
      return _isDualActive
    }
    set {
      stateLock.lock()
      _isDualActive = newValue
      stateLock.unlock()
    }
  }

  private var _isLiDARActive = false
  private var isLiDARActive: Bool {
    get {
      stateLock.lock()
      defer { stateLock.unlock() }
      return _isLiDARActive
    }
    set {
      stateLock.lock()
      _isLiDARActive = newValue
      stateLock.unlock()
    }
  }

  private var _isFrontTrueDepthActive = false
  private var isFrontTrueDepthActive: Bool {
    get {
      stateLock.lock()
      defer { stateLock.unlock() }
      return _isFrontTrueDepthActive
    }
    set {
      stateLock.lock()
      _isFrontTrueDepthActive = newValue
      stateLock.unlock()
    }
  }

  private var _preferredCamera = "front"
  private var preferredCamera: String {
    get {
      stateLock.lock()
      defer { stateLock.unlock() }
      return _preferredCamera
    }
    set {
      stateLock.lock()
      _preferredCamera = newValue
      stateLock.unlock()
    }
  }

  private var lastVisionTimestamp: CFAbsoluteTime = 0
  private var lastHandPoseTimestamp: CFAbsoluteTime = 0
  private let handPoseMinIntervalSec: CFAbsoluteTime = 0.20
  private var lastBodyPoseTimestamp: CFAbsoluteTime = 0
  private let bodyPoseMinIntervalSec: CFAbsoluteTime = 0.26
  private var lastFaceIdTimestamp: CFAbsoluteTime = 0
  private let faceIdMinIntervalSec: CFAbsoluteTime = 1.0
  private var lastRecognizedPersonName: String = ""
  private var lastRecognizedPersonConfidence: Double = 0.0
  private var wristXHistory: [(ts: CFAbsoluteTime, x: Double)] = []
  private let faceIdentityStore = FaceIdentityStore()
  private var lastFrontSnapshotTs: CFAbsoluteTime = 0
  private var lastRearSnapshotTs: CFAbsoluteTime = 0
  private let snapshotMinIntervalSec: CFAbsoluteTime = 0.18
  private var visionBusy = false
  private var sessionShouldRun = false
  private var desiredDualCamera = true
  private var pressureObservations: [NSKeyValueObservation] = []

  private var rearDepthMinMm = 0xFFFF
  private var rearDepthLeftMm = 0xFFFF
  private var rearDepthCenterMm = 0xFFFF
  private var rearDepthRightMm = 0xFFFF
  private var frontDepthMm = 0xFFFF
  private var depthIsFromFront = false
  private var heatmapEnabled = false
  private var latestDepthHeatmapGrid: [UInt8] = []

  private let eventSink = LockedEventSink()
  private var interruptionObservers: [NSObjectProtocol] = []

  // visionQueue 専用（単一シリアルキュー上でのみ参照し毎フレーム再生成を抑制）
  private lazy var reusableFaceRequest = VNDetectFaceLandmarksRequest()
  private lazy var reusableHumanRequest: VNDetectHumanRectanglesRequest? = {
    if #available(iOS 13.0, *) {
      let req = VNDetectHumanRectanglesRequest()
      if #available(iOS 15.0, *) {
        req.upperBodyOnly = false
      }
      return req
    }
    return nil
  }()
  private lazy var reusableHandPoseRequest: AnyObject? = {
    if #available(iOS 14.0, *) {
      let req = VNDetectHumanHandPoseRequest()
      req.maximumHandCount = 1
      return req
    }
    return nil
  }()
  private lazy var reusableBodyPoseRequest: AnyObject? = {
    if #available(iOS 14.0, *) {
      return VNDetectHumanBodyPoseRequest()
    }
    return nil
  }()

  override init() {
    super.init()
    sessionQueue.setSpecific(key: sessionQueueKey, value: 1)
    let nc = NotificationCenter.default
    interruptionObservers.append(
      nc.addObserver(
        forName: AVCaptureSession.wasInterruptedNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.emitSessionInterruption(interrupted: true)
      }
    )
    interruptionObservers.append(
      nc.addObserver(
        forName: AVCaptureSession.interruptionEndedNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.emitSessionInterruption(interrupted: false)
        self?.resumeSessionIfNeeded()
      }
    )
    interruptionObservers.append(
      nc.addObserver(
        forName: UIApplication.didBecomeActiveNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.resumeSessionIfNeeded()
      }
    )
  }

  private func resumeSessionIfNeeded() {
    sessionQueue.async { [weak self] in
      guard let self = self, self.sessionShouldRun else { return }
      if let session = self.captureSession {
        if !session.isRunning {
          session.startRunning()
        }
      } else {
        _ = self.startSessionLocked(
          dualCamera: self.desiredDualCamera,
          preferred: self.preferredCamera
        )
      }
    }
  }

  deinit {
    let nc = NotificationCenter.default
    for obs in interruptionObservers {
      nc.removeObserver(obs)
    }
    interruptionObservers.removeAll()
    if DispatchQueue.getSpecific(key: sessionQueueKey) != nil {
      teardownSessionLocked()
    } else {
      sessionQueue.sync {
        teardownSessionLocked()
      }
    }
  }

  private func snapshotDepthState() -> (
    minMm: Int,
    leftMm: Int,
    centerMm: Int,
    rightMm: Int,
    frontMm: Int
  ) {
    depthLock.lock()
    defer { depthLock.unlock() }
    return (rearDepthMinMm, rearDepthLeftMm, rearDepthCenterMm, rearDepthRightMm, frontDepthMm)
  }

  private func buildVisionPayload(
    detected: Bool = false,
    cx: Double = 0.5,
    cy: Double = 0.5,
    width: Double = 0.0,
    height: Double = 0.0,
    personDetected: Bool = false,
    personCx: Double = 0.5,
    personCy: Double = 0.5,
    personWidth: Double = 0.0,
    personHeight: Double = 0.0,
    smileScore: Double = 0.0,
    isLookingAtRobot: Bool = false,
    handGesture: String = "none",
    handCx: Double = 0.5,
    handCy: Double = 0.5,
    handConfidence: Double = 0.0,
    bodyPose: String = "none",
    ambientBrightness: Double = 0.5,
    recognizedPersonName: String = "",
    recognizedPersonConfidence: Double = 0.0,
    sourceIsFront: Bool = true,
    interrupted: Bool? = nil
  ) -> [String: Any] {
    let depth = snapshotDepthState()
    var payload: [String: Any] = [
      "detected": detected,
      "cx": cx,
      "cy": cy,
      "width": width,
      "height": height,
      "personDetected": personDetected,
      "personCx": personCx,
      "personCy": personCy,
      "personWidth": personWidth,
      "personHeight": personHeight,
      "dualActive": isDualActive,
      "lidarActive": isLiDARActive,
      "rearDepthMinMm": depth.minMm,
      "rearDepthLeftMm": depth.leftMm,
      "rearDepthCenterMm": depth.centerMm,
      "rearDepthRightMm": depth.rightMm,
      "frontTrueDepthActive": isFrontTrueDepthActive,
      "frontDepthMm": depth.frontMm,
      "smileScore": smileScore,
      "isLookingAtRobot": isLookingAtRobot,
      "handGesture": handGesture,
      "handCx": handCx,
      "handCy": handCy,
      "handConfidence": handConfidence,
      "bodyPose": bodyPose,
      "ambientBrightness": ambientBrightness,
      "recognizedPersonName": recognizedPersonName,
      "recognizedPersonConfidence": recognizedPersonConfidence,
      "activeCamera": preferredCamera,
      "sourceIsFront": sourceIsFront,
    ]
    if let interrupted {
      payload["interrupted"] = interrupted
    }
    return payload
  }

  private func emitSessionInterruption(interrupted: Bool) {
    eventSink.sendOnMain(buildVisionPayload(interrupted: interrupted))
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = DualCameraVisionPlugin()
    let methodChannel = FlutterMethodChannel(
      name: "ai_bot/camera",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)

    let eventChannel = FlutterEventChannel(
      name: "ai_bot/vision_events",
      binaryMessenger: registrar.messenger()
    )
    eventChannel.setStreamHandler(instance)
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

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isMultiCamSupported":
      result(checkDualCamHardwareSupport())
    case "isLiDARSupported":
      result(checkLiDARHardwareSupport())
    case "isTelephotoSupported":
      result(AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: .back) != nil)
    case "start":
      let args = call.arguments as? [String: Any]
      let dual = args?["dualCamera"] as? Bool ?? true
      let preferred = args?["preferredCamera"] as? String ?? "front"
      startSession(dualCamera: dual, preferred: preferred, result: result)
    case "stop":
      stopSession(result: result)
    case "switchCamera":
      let args = call.arguments as? [String: Any]
      let cam = args?["camera"] as? String ?? "front"
      switchCamera(to: cam, result: result)
    case "setVisionThrottle":
      let args = call.arguments as? [String: Any]
      let interval = max(0.05, min(1.0, args?["minIntervalSec"] as? Double ?? 0.066))
      visionMinIntervalSec = interval
      result(nil)
    case "setDepthHeatmapEnabled":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? false
      depthLock.lock()
      heatmapEnabled = enabled
      if !enabled {
        latestDepthHeatmapGrid = []
      }
      depthLock.unlock()
      result(nil)
    case "captureDepthHeatmapJpeg":
      captureDepthHeatmapJpeg(result: result)
    case "captureTelephotoJpeg":
      let args = call.arguments as? [String: Any]
      let maxWidth = args?["maxWidth"] as? Int ?? 1024
      let quality = args?["quality"] as? Double ?? 0.80
      captureTelephotoJpeg(maxWidth: maxWidth, quality: quality, result: result)
    case "captureJpeg":
      let args = call.arguments as? [String: Any]
      let mode = args?["mode"] as? String ?? "composite"
      let maxWidth = args?["maxWidth"] as? Int ?? 640
      let quality = args?["quality"] as? Double ?? 0.65
      captureJpeg(mode: mode, maxWidth: maxWidth, quality: quality, result: result)
    case "enrollFace":
      let args = call.arguments as? [String: Any]
      let name = (args?["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      enrollCurrentFace(name: name, result: result)
    case "listEnrolledFaces":
      result(faceIdentityStore.enrolledNames())
    case "deleteEnrolledFace":
      let args = call.arguments as? [String: Any]
      let name = (args?["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let remaining = faceIdentityStore.deletePerson(name: name)
      result(remaining)
    case "clearEnrolledFaces":
      faceIdentityStore.clearAll()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func checkDualCamHardwareSupport() -> Bool {
    guard AVCaptureMultiCamSession.isMultiCamSupported else { return false }
    let pairs = findFrontAndRearDevicePairs()
    return pairs.lidarPair != nil || pairs.standardPair != nil
  }

  private func checkLiDARHardwareSupport() -> Bool {
    if #available(iOS 15.4, *) {
      return AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) != nil
    }
    return false
  }

  private func findFrontAndRearDevicePairs() -> (
    lidarPair: (front: AVCaptureDevice, rear: AVCaptureDevice)?,
    standardPair: (front: AVCaptureDevice, rear: AVCaptureDevice)?
  ) {
    var deviceTypes: [AVCaptureDevice.DeviceType] = [
      .builtInUltraWideCamera,
      .builtInWideAngleCamera,
    ]
    if #available(iOS 15.4, *) {
      deviceTypes.insert(.builtInLiDARDepthCamera, at: 0)
    }
    let discovery = AVCaptureDevice.DiscoverySession(
      deviceTypes: deviceTypes,
      mediaType: .video,
      position: .unspecified
    )
    var lidarPair: (front: AVCaptureDevice, rear: AVCaptureDevice)?
    var standardPair: (front: AVCaptureDevice, rear: AVCaptureDevice)?
    for deviceSet in discovery.supportedMultiCamDeviceSets {
      var frontCam: AVCaptureDevice?
      var rearLiDAR: AVCaptureDevice?
      var rearUltra: AVCaptureDevice?
      var rearWide: AVCaptureDevice?
      for device in deviceSet {
        if device.position == .front && device.deviceType == .builtInWideAngleCamera {
          frontCam = device
        } else if #available(iOS 15.4, *),
          device.position == .back && device.deviceType == .builtInLiDARDepthCamera
        {
          rearLiDAR = device
        } else if device.position == .back && device.deviceType == .builtInUltraWideCamera {
          rearUltra = device
        } else if device.position == .back && device.deviceType == .builtInWideAngleCamera {
          rearWide = device
        }
      }
      if lidarPair == nil, let f = frontCam, let l = rearLiDAR {
        lidarPair = (f, l)
      }
      if standardPair == nil, let f = frontCam, let r = rearUltra ?? rearWide {
        standardPair = (f, r)
      }
    }
    return (lidarPair, standardPair)
  }

  private func startSession(
    dualCamera: Bool,
    preferred: String,
    result: @escaping FlutterResult
  ) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      let ok = self.startSessionLocked(dualCamera: dualCamera, preferred: preferred)
      let dual = self.isDualActive
      let lidar = self.isLiDARActive
      let cam = self.preferredCamera
      DispatchQueue.main.async {
        if ok {
          result([
            "dualActive": dual,
            "lidarActive": lidar,
            "activeCamera": cam,
          ])
        } else {
          result(
            FlutterError(
              code: "CAMERA_UNAVAILABLE",
              message: "カメラセッションの初期化に失敗しました（実機・権限を確認してください）",
              details: nil
            )
          )
        }
      }
    }
  }

  @discardableResult
  private func startSessionLocked(dualCamera: Bool, preferred: String) -> Bool {
    teardownSessionLocked()
    sessionShouldRun = true
    desiredDualCamera = dualCamera
    preferredCamera = preferred

    if dualCamera, AVCaptureMultiCamSession.isMultiCamSupported {
      let pairs = findFrontAndRearDevicePairs()
      var dualStarted = false
      if let lp = pairs.lidarPair {
        if configureMultiCam(frontDevice: lp.front, rearDevice: lp.rear, enableDepth: true) {
          dualStarted = true
        } else {
          teardownSessionLocked()
          if let sp = pairs.standardPair,
            configureMultiCam(frontDevice: sp.front, rearDevice: sp.rear, enableDepth: false)
          {
            dualStarted = true
          } else {
            teardownSessionLocked()
            if configureMultiCam(frontDevice: lp.front, rearDevice: lp.rear, enableDepth: false) {
              dualStarted = true
            }
          }
        }
      } else if let sp = pairs.standardPair {
        dualStarted = configureMultiCam(
          frontDevice: sp.front,
          rearDevice: sp.rear,
          enableDepth: false
        )
      }
      if dualStarted {
        return true
      }
      teardownSessionLocked()
    }

    return configureSingleCam(position: preferred == "rear" ? .back : .front)
  }

  private func stopSession(result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      self?.sessionShouldRun = false
      self?.teardownSessionLocked()
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func switchCamera(to camera: String, result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      self.preferredCamera = camera
      if self.isDualActive {
        let lidar = self.isLiDARActive
        DispatchQueue.main.async {
          result([
            "dualActive": true,
            "lidarActive": lidar,
            "activeCamera": camera,
          ])
        }
        return
      }
      self.teardownSessionLocked()
      let ok = self.configureSingleCam(position: camera == "rear" ? .back : .front)
      let lidar = self.isLiDARActive
      DispatchQueue.main.async {
        result([
          "dualActive": false,
          "lidarActive": lidar,
          "activeCamera": camera,
          "ok": ok,
        ])
      }
    }
  }

  private func teardownSessionLocked() {
    pressureObservations.forEach { $0.invalidate() }
    pressureObservations.removeAll()
    // stopRunning 前にデリゲートを外して破棄中のコールバック競合を防ぐ
    frontOutput?.setSampleBufferDelegate(nil, queue: nil)
    rearOutput?.setSampleBufferDelegate(nil, queue: nil)
    depthOutput?.setDelegate(nil, callbackQueue: nil)
    if let session = captureSession, session.isRunning {
      session.stopRunning()
    }
    captureSession = nil
    frontOutput = nil
    rearOutput = nil
    depthOutput = nil
    isDualActive = false
    isLiDARActive = false
    isFrontTrueDepthActive = false
    frameLock.lock()
    latestFrontImage = nil
    latestRearImage = nil
    frameLock.unlock()
    depthLock.lock()
    rearDepthMinMm = 0xFFFF
    rearDepthLeftMm = 0xFFFF
    rearDepthCenterMm = 0xFFFF
    rearDepthRightMm = 0xFFFF
    frontDepthMm = 0xFFFF
    depthIsFromFront = false
    latestDepthHeatmapGrid = []
    depthLock.unlock()
  }

  private func applyFrameRateCapLocked(to device: AVCaptureDevice, maxFps: Double = 15.0) {
    let ranges = device.activeFormat.videoSupportedFrameRateRanges
    guard let bestRange = ranges.first(where: { $0.minFrameRate <= maxFps && maxFps <= $0.maxFrameRate })
      ?? ranges.min(by: { $0.minFrameRate < $1.minFrameRate })
    else { return }
    let clampedFps = max(bestRange.minFrameRate, min(maxFps, bestRange.maxFrameRate))
    let minDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, Int32(clampedFps.rounded()))))
    device.activeVideoMinFrameDuration = minDuration
  }

  private func observeSystemPressureLocked(for device: AVCaptureDevice) {
    let obs = device.observe(\.systemPressureState, options: [.new]) { [weak self] _, change in
      guard let self = self, let level = change.newValue?.level else { return }
      if level == .serious || level == .critical || level == .shutdown {
        DispatchQueue.main.async {
          self.emitSessionInterruption(interrupted: true)
        }
      }
    }
    pressureObservations.append(obs)
  }

  private func selectAndLockFormat(
    for device: AVCaptureDevice,
    maxWidth: Int32,
    requireMultiCam: Bool,
    preferDepth: Bool
  ) -> Bool {
    let baseCandidates = device.formats.filter { format in
      if requireMultiCam && !format.isMultiCamSupported {
        return false
      }
      if preferDepth && !requireMultiCam && format.supportedDepthDataFormats.isEmpty {
        return false
      }
      let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
      return dims.width >= 640 && dims.width <= maxWidth
    }.sorted { a, b in
      let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
      let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
      return da.width < db.width
    }

    let depthCandidates = preferDepth
      ? baseCandidates.filter { !$0.supportedDepthDataFormats.isEmpty }
      : []
    guard let chosen = depthCandidates.first ?? baseCandidates.first else { return false }
    do {
      try device.lockForConfiguration()
      device.activeFormat = chosen
      applyFrameRateCapLocked(to: device, maxFps: 15.0)
      device.unlockForConfiguration()
      observeSystemPressureLocked(for: device)
      return !chosen.supportedDepthDataFormats.isEmpty
    } catch {
      return false
    }
  }

  @discardableResult
  private func configureMultiCamFormat(
    device: AVCaptureDevice,
    requireDepth: Bool = false
  ) -> Bool {
    selectAndLockFormat(
      for: device,
      maxWidth: 1280,
      requireMultiCam: true,
      preferDepth: requireDepth
    )
  }

  private func configureSingleCamDepthCapableFormat(device: AVCaptureDevice) -> Bool {
    selectAndLockFormat(
      for: device,
      maxWidth: 1920,
      requireMultiCam: false,
      preferDepth: true
    )
  }

  private func configureDepthFormat(for device: AVCaptureDevice) -> Bool {
    let isDepthDevice: Bool
    if #available(iOS 15.4, *) {
      isDepthDevice =
        device.deviceType == .builtInLiDARDepthCamera
        || device.deviceType == .builtInTrueDepthCamera
    } else {
      isDepthDevice = device.deviceType == .builtInTrueDepthCamera
    }
    guard isDepthDevice else {
      return false
    }
    let formats = device.activeFormat.supportedDepthDataFormats
    let float32Format = formats.first {
      CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_DepthFloat32
    }
    let float16Format = formats.first {
      CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_DepthFloat16
    }
    guard let chosen = float32Format ?? float16Format else {
      return false
    }
    do {
      try device.lockForConfiguration()
      device.activeDepthDataFormat = chosen
      device.unlockForConfiguration()
      return true
    } catch {
      return false
    }
  }

  private func makeDepthOutput() -> AVCaptureDepthDataOutput {
    let output = AVCaptureDepthDataOutput()
    output.isFilteringEnabled = true
    output.alwaysDiscardsLateDepthData = true
    output.setDelegate(self, callbackQueue: depthQueue)
    return output
  }

  private func configureMultiCam(
    frontDevice: AVCaptureDevice,
    rearDevice: AVCaptureDevice,
    enableDepth: Bool
  ) -> Bool {
    let session = AVCaptureMultiCamSession()
    session.automaticallyConfiguresApplicationAudioSession = false
    session.beginConfiguration()

    configureMultiCamFormat(device: frontDevice)
    let depthFormatAvailable = configureMultiCamFormat(
      device: rearDevice,
      requireDepth: enableDepth
    )
    let depthConfigured = enableDepth && depthFormatAvailable && configureDepthFormat(for: rearDevice)

    guard let frontInput = try? AVCaptureDeviceInput(device: frontDevice),
      let rearInput = try? AVCaptureDeviceInput(device: rearDevice),
      session.canAddInput(frontInput),
      session.canAddInput(rearInput)
    else {
      session.commitConfiguration()
      return false
    }

    session.addInputWithNoConnections(frontInput)
    session.addInputWithNoConnections(rearInput)

    let fOutput = makeVideoOutput()
    let rOutput = makeVideoOutput()
    guard session.canAddOutput(fOutput), session.canAddOutput(rOutput) else {
      session.commitConfiguration()
      return false
    }
    session.addOutputWithNoConnections(fOutput)
    session.addOutputWithNoConnections(rOutput)

    guard let frontPort = frontInput.ports(
      for: .video,
      sourceDeviceType: frontDevice.deviceType,
      sourceDevicePosition: .front
    ).first,
      let rearPort = rearInput.ports(
        for: .video,
        sourceDeviceType: rearDevice.deviceType,
        sourceDevicePosition: .back
      ).first
    else {
      session.commitConfiguration()
      return false
    }

    let frontConn = AVCaptureConnection(inputPorts: [frontPort], output: fOutput)
    let rearConn = AVCaptureConnection(inputPorts: [rearPort], output: rOutput)
    // 前面カメラもロボット視点の非反転（右側が cx > 0.5）に統一し、顔追従の左右一致と Gemini Live の文字正立を両立
    applyOrientation(to: frontConn, mirrored: false)
    applyOrientation(to: rearConn, mirrored: false)

    guard session.canAddConnection(frontConn), session.canAddConnection(rearConn) else {
      session.commitConfiguration()
      return false
    }
    session.addConnection(frontConn)
    session.addConnection(rearConn)

    var attachedDepthOutput: AVCaptureDepthDataOutput?
    if depthConfigured,
      let depthPort = rearInput.ports(
        for: .depthData,
        sourceDeviceType: rearDevice.deviceType,
        sourceDevicePosition: .back
      ).first
    {
      let dOutput = makeDepthOutput()
      if session.canAddOutput(dOutput) {
        session.addOutputWithNoConnections(dOutput)
        let depthConn = AVCaptureConnection(inputPorts: [depthPort], output: dOutput)
        applyOrientation(to: depthConn, mirrored: false)
        if session.canAddConnection(depthConn) {
          session.addConnection(depthConn)
          attachedDepthOutput = dOutput
        } else {
          session.removeOutput(dOutput)
        }
      }
    }

    session.commitConfiguration()
    session.startRunning()
    guard session.isRunning else {
      session.stopRunning()
      return false
    }

    frontOutput = fOutput
    rearOutput = rOutput
    depthOutput = attachedDepthOutput
    isDualActive = true
    depthLock.lock()
    depthIsFromFront = false
    depthLock.unlock()
    isFrontTrueDepthActive = false
    isLiDARActive = attachedDepthOutput != nil
    captureSession = session
    return true
  }

  private func configureSingleCam(position: AVCaptureDevice.Position) -> Bool {
    let device: AVCaptureDevice?
    if position == .back {
      if #available(iOS 15.4, *) {
        device = AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back)
          ?? AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
          ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
      } else {
        device = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
          ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
      }
    } else {
      device = AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
        ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }
    guard let cam = device, let input = try? AVCaptureDeviceInput(device: cam) else {
      return false
    }

    let session = AVCaptureSession()
    session.automaticallyConfiguresApplicationAudioSession = false
    session.beginConfiguration()

    let isDepthCapableDevice: Bool
    if #available(iOS 15.4, *), position == .back, cam.deviceType == .builtInLiDARDepthCamera {
      isDepthCapableDevice = true
    } else if position == .front, cam.deviceType == .builtInTrueDepthCamera {
      isDepthCapableDevice = true
    } else {
      isDepthCapableDevice = false
    }

    var depthConfigured = false
    if isDepthCapableDevice, configureSingleCamDepthCapableFormat(device: cam) {
      session.sessionPreset = .inputPriority
      depthConfigured = configureDepthFormat(for: cam)
    } else if session.canSetSessionPreset(.vga640x480) {
      session.sessionPreset = .vga640x480
      if (try? cam.lockForConfiguration()) != nil {
        applyFrameRateCapLocked(to: cam, maxFps: 15.0)
        cam.unlockForConfiguration()
      }
      observeSystemPressureLocked(for: cam)
    } else {
      observeSystemPressureLocked(for: cam)
    }

    guard session.canAddInput(input) else {
      session.commitConfiguration()
      return false
    }
    session.addInput(input)

    let output = makeVideoOutput()
    guard session.canAddOutput(output) else {
      session.commitConfiguration()
      return false
    }
    session.addOutput(output)
    if let conn = output.connection(with: .video) {
      // 前面カメラもロボット視点の非反転に統一
      applyOrientation(to: conn, mirrored: false)
    }

    var attachedDepthOutput: AVCaptureDepthDataOutput?
    if depthConfigured {
      let dOutput = makeDepthOutput()
      if session.canAddOutput(dOutput) {
        session.addOutput(dOutput)
        if let depthConn = dOutput.connection(with: .depthData) {
          applyOrientation(to: depthConn, mirrored: false)
        }
        attachedDepthOutput = dOutput
      }
    }

    session.commitConfiguration()
    session.startRunning()
    guard session.isRunning else {
      session.stopRunning()
      return false
    }

    if position == .front {
      frontOutput = output
      rearOutput = nil
      depthOutput = attachedDepthOutput
      isDualActive = false
      isLiDARActive = false
      depthLock.lock()
      depthIsFromFront = (attachedDepthOutput != nil)
      depthLock.unlock()
      isFrontTrueDepthActive = (attachedDepthOutput != nil)
    } else {
      rearOutput = output
      frontOutput = nil
      depthOutput = attachedDepthOutput
      isDualActive = false
      isLiDARActive = attachedDepthOutput != nil
      depthLock.lock()
      depthIsFromFront = false
      depthLock.unlock()
      isFrontTrueDepthActive = false
    }
    captureSession = session
    return true
  }

  private func makeVideoOutput() -> AVCaptureVideoDataOutput {
    let output = AVCaptureVideoDataOutput()
    output.videoSettings = [
      kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
    ]
    output.alwaysDiscardsLateVideoFrames = true
    output.setSampleBufferDelegate(self, queue: visionQueue)
    return output
  }

  private func applyOrientation(to connection: AVCaptureConnection, mirrored: Bool) {
    if connection.isVideoOrientationSupported {
      connection.videoOrientation = .landscapeRight
    }
    if connection.isVideoMirroringSupported {
      connection.automaticallyAdjustsVideoMirroring = false
      connection.isVideoMirrored = mirrored
    }
  }

  func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    // 毎フレームの CIImage / CGImage / Vision 一時オブジェクトを即解放し IOSurface 枯渇を防ぐ
    autoreleasepool {
      guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

      let currentFront = frontOutput
      let isFront = (output === currentFront)
      let now = CFAbsoluteTimeGetCurrent()
      let shouldRunVision = isFront || (!isDualActive && currentFront == nil)
      let visionDue =
        shouldRunVision && !visionBusy && (now - lastVisionTimestamp) >= visionMinIntervalSec
      let snapshotDue = isFront
        ? (now - lastFrontSnapshotTs) >= snapshotMinIntervalSec
        : (now - lastRearSnapshotTs) >= snapshotMinIntervalSec

      // Vision 実行・スナップショット更新のどちらも不要なフレームは CGImage 変換をスキップし発熱を削減
      guard visionDue || snapshotDue else { return }

      let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
      guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }

      if isFront {
        lastFrontSnapshotTs = now
      } else {
        lastRearSnapshotTs = now
      }
      frameLock.lock()
      if isFront {
        latestFrontImage = cgImage
      } else {
        latestRearImage = cgImage
      }
      frameLock.unlock()

      if visionDue {
        lastVisionTimestamp = now
        visionBusy = true
        runVisionDetection(on: cgImage, isFront: isFront, now: now)
      }
    }
  }

  func depthDataOutput(
    _ output: AVCaptureDepthDataOutput,
    didOutput depthData: AVDepthData,
    timestamp: CMTime,
    connection: AVCaptureConnection
  ) {
    autoreleasepool {
      processDepthData(depthData)
    }
  }

  private func processDepthData(_ depthData: AVDepthData) {
    let converted = depthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
    let depthMap = converted.depthDataMap
    CVPixelBufferLockBaseAddress(depthMap, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }

    guard let baseAddress = CVPixelBufferGetBaseAddress(depthMap) else { return }
    let width = CVPixelBufferGetWidth(depthMap)
    let height = CVPixelBufferGetHeight(depthMap)
    let rowFloats = CVPixelBufferGetBytesPerRow(depthMap) / MemoryLayout<Float32>.size
    guard width >= 6, height >= 6, rowFloats >= width else { return }

    let ptr = baseAddress.assumingMemoryBound(to: Float32.self)
    depthLock.lock()
    let captureFrontDepth = depthIsFromFront
    let wantHeatmap = heatmapEnabled
    depthLock.unlock()

    var heatmapGrid: [UInt8]?
    if wantHeatmap {
      var grid = [UInt8](repeating: 0, count: 48 * 36)
      for gy in 0..<36 {
        let sy = min(height - 1, max(0, Int((Double(gy) + 0.5) / 36.0 * Double(height))))
        let rowBase = sy * rowFloats
        for gx in 0..<48 {
          let sx = min(width - 1, max(0, Int((Double(gx) + 0.5) / 48.0 * Double(width))))
          let d = ptr[rowBase + sx]
          if d.isFinite && d >= 0.15 && d <= 4.0 {
            let norm = max(0.0, min(1.0, (Double(d) - 0.15) / 3.85))
            grid[gy * 48 + gx] = UInt8(1 + Int((1.0 - norm) * 254.0))
          }
        }
      }
      heatmapGrid = grid
    }

    func percentile10(_ samples: [Int]) -> Int {
      guard samples.count >= 3 else { return 0xFFFF }
      let sorted = samples.sorted()
      let idx = max(0, min(sorted.count - 1, Int(Double(sorted.count) * 0.10)))
      return sorted[idx]
    }

    if captureFrontDepth {
      let yStart = Int(Double(height) * 0.25)
      let yEnd = Int(Double(height) * 0.75)
      let xStart = Int(Double(width) * 0.30)
      let xEnd = Int(Double(width) * 0.70)
      var samples: [Int] = []
      for y in stride(from: yStart, to: yEnd, by: 3) {
        let rowBase = y * rowFloats
        for x in stride(from: xStart, to: xEnd, by: 3) {
          let d = ptr[rowBase + x]
          if d.isFinite && d >= 0.15 && d <= 5.0 {
            samples.append(Int((d * 1000.0).rounded()))
          }
        }
      }
      let fMm = percentile10(samples)
      depthLock.lock()
      frontDepthMm = fMm
      if let grid = heatmapGrid {
        latestDepthHeatmapGrid = grid
      }
      depthLock.unlock()
      return
    }

    let yStart = Int(Double(height) * 0.25)
    let yEnd = Int(Double(height) * 0.85)
    let xThird = max(1, width / 3)
    let xTwoThirds = max(xThird + 1, (width * 2) / 3)

    var leftSamples: [Int] = []
    var centerSamples: [Int] = []
    var rightSamples: [Int] = []
    for y in stride(from: yStart, to: yEnd, by: 4) {
      let rowBase = y * rowFloats
      for x in stride(from: 0, to: width, by: 4) {
        let d = ptr[rowBase + x]
        if d.isFinite && d >= 0.15 && d <= 5.0 {
          let mm = Int((d * 1000.0).rounded())
          if x < xThird {
            leftSamples.append(mm)
          } else if x < xTwoThirds {
            centerSamples.append(mm)
          } else {
            rightSamples.append(mm)
          }
        }
      }
    }

    let leftMm = percentile10(leftSamples)
    let centerMm = percentile10(centerSamples)
    let rightMm = percentile10(rightSamples)
    let minMm = min(leftMm, min(centerMm, rightMm))

    depthLock.lock()
    rearDepthLeftMm = leftMm
    rearDepthCenterMm = centerMm
    rearDepthRightMm = rightMm
    rearDepthMinMm = minMm
    if let grid = heatmapGrid {
      latestDepthHeatmapGrid = grid
    }
    depthLock.unlock()
  }

  private func runVisionDetection(on cgImage: CGImage, isFront: Bool, now: CFAbsoluteTime) {
    defer { visionBusy = false }
    let faceRequest = reusableFaceRequest
    var requests: [VNRequest] = [faceRequest]
    let humanRequest = reusableHumanRequest
    if let hReq = humanRequest {
      requests.append(hReq)
    }

    let handPoseMinGap = max(handPoseMinIntervalSec, visionMinIntervalSec)
    var activeHandRequest: VNRequest?
    if #available(iOS 14.0, *),
      isFront,
      visionMinIntervalSec < 0.45,
      (now - lastHandPoseTimestamp) >= handPoseMinGap,
      let handReq = reusableHandPoseRequest as? VNDetectHumanHandPoseRequest
    {
      lastHandPoseTimestamp = now
      requests.append(handReq)
      activeHandRequest = handReq
    }

    let bodyPoseMinGap = max(bodyPoseMinIntervalSec, visionMinIntervalSec)
    var activeBodyRequest: VNRequest?
    if #available(iOS 14.0, *),
      isFront,
      visionMinIntervalSec < 0.45,
      (now - lastBodyPoseTimestamp) >= bodyPoseMinGap,
      let bodyReq = reusableBodyPoseRequest as? VNDetectHumanBodyPoseRequest
    {
      lastBodyPoseTimestamp = now
      requests.append(bodyReq)
      activeBodyRequest = bodyReq
    }

    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
    do {
      try handler.perform(requests)
      let faces = faceRequest.results ?? []
      let largestFace = faces.max(by: {
        ($0.boundingBox.width * $0.boundingBox.height)
          < ($1.boundingBox.width * $1.boundingBox.height)
      })

      let smileScore = Self.computeSmileScore(from: largestFace)
      let isLookingAtRobot: Bool
      if let face = largestFace {
        if let yaw = face.yaw {
          isLookingAtRobot = abs(yaw.doubleValue) <= 0.30
        } else {
          isLookingAtRobot = true
        }
      } else {
        isLookingAtRobot = false
      }

      var personDetected = false
      var personCx = 0.5
      var personCy = 0.5
      var personWidth = 0.0
      var personHeight = 0.0
      if #available(iOS 13.0, *), let hReq = humanRequest {
        let humans = hReq.results ?? []
        if let largestHuman = humans.max(by: {
          ($0.boundingBox.width * $0.boundingBox.height)
            < ($1.boundingBox.width * $1.boundingBox.height)
        }) {
          let hBox = largestHuman.boundingBox
          personDetected = true
          personCx = Double(hBox.midX)
          personCy = Double(1.0 - hBox.midY)
          personWidth = Double(hBox.width)
          personHeight = Double(hBox.height)
        }
      }

      var handGesture = "none"
      var handCx = 0.5
      var handCy = 0.5
      var handConfidence = 0.0
      if #available(iOS 14.0, *),
        let handReq = activeHandRequest as? VNDetectHumanHandPoseRequest
      {
        if let obs = handReq.results?.first {
          let classified = classifyHandPose(obs, now: now)
          handGesture = classified.gesture
          handCx = classified.cx
          handCy = classified.cy
          handConfidence = classified.confidence
        } else {
          wristXHistory.removeAll(where: { (now - $0.ts) > 1.2 })
        }
      } else if !isFront {
        wristXHistory.removeAll()
      }

      var bodyPose = "none"
      if #available(iOS 14.0, *),
        let bodyReq = activeBodyRequest as? VNDetectHumanBodyPoseRequest,
        let bodyObs = bodyReq.results?.first
      {
        bodyPose = Self.classifyBodyPose(bodyObs)
      }

      let ambientBrightness = Self.computeAverageBrightness(from: cgImage)

      if !isFront || largestFace == nil {
        lastRecognizedPersonName = ""
        lastRecognizedPersonConfidence = 0.0
      } else if let face = largestFace,
        face.boundingBox.width >= 0.12,
        faceIdentityStore.hasEnrolledPeople,
        (now - lastFaceIdTimestamp) >= faceIdMinIntervalSec
      {
        lastFaceIdTimestamp = now
        if let match = faceIdentityStore.identifyFace(in: cgImage, faceBox: face.boundingBox) {
          lastRecognizedPersonName = match.name
          lastRecognizedPersonConfidence = match.confidence
        } else {
          lastRecognizedPersonName = ""
          lastRecognizedPersonConfidence = 0.0
        }
      }

      // Vision は左下原点 (0..1) -> UI向けに Y 反転 (0=上, 1=下)
      let payload = buildVisionPayload(
        detected: largestFace != nil,
        cx: largestFace.map { Double($0.boundingBox.midX) } ?? 0.5,
        cy: largestFace.map { Double(1.0 - $0.boundingBox.midY) } ?? 0.5,
        width: largestFace.map { Double($0.boundingBox.width) } ?? 0.0,
        height: largestFace.map { Double($0.boundingBox.height) } ?? 0.0,
        personDetected: personDetected,
        personCx: personCx,
        personCy: personCy,
        personWidth: personWidth,
        personHeight: personHeight,
        smileScore: smileScore,
        isLookingAtRobot: isLookingAtRobot,
        handGesture: handGesture,
        handCx: handCx,
        handCy: handCy,
        handConfidence: handConfidence,
        bodyPose: bodyPose,
        ambientBrightness: ambientBrightness,
        recognizedPersonName: lastRecognizedPersonName,
        recognizedPersonConfidence: lastRecognizedPersonConfidence,
        sourceIsFront: isFront
      )
      eventSink.sendOnMain(payload)
    } catch {
      // 1フレーム失敗時はスキップ
    }
  }

  @available(iOS 14.0, *)
  private func classifyHandPose(
    _ observation: VNHumanHandPoseObservation,
    now: CFAbsoluteTime
  ) -> (gesture: String, cx: Double, cy: Double, confidence: Double) {
    guard let points = try? observation.recognizedPoints(.all),
      let wrist = points[.wrist], wrist.confidence >= 0.30
    else {
      wristXHistory.removeAll(where: { (now - $0.ts) > 1.2 })
      return ("none", 0.5, 0.5, 0.0)
    }

    func dist(_ a: VNRecognizedPoint, _ b: VNRecognizedPoint) -> Double {
      let dx = a.location.x - b.location.x
      let dy = a.location.y - b.location.y
      return sqrt(dx * dx + dy * dy)
    }

    func isFingerExtended(
      mcp: VNHumanHandPoseObservation.JointName,
      pip: VNHumanHandPoseObservation.JointName,
      tip: VNHumanHandPoseObservation.JointName
    ) -> Bool? {
      guard let pMcp = points[mcp], pMcp.confidence >= 0.25,
        let pPip = points[pip], pPip.confidence >= 0.25,
        let pTip = points[tip], pTip.confidence >= 0.25
      else {
        return nil
      }
      return dist(wrist, pTip) > dist(wrist, pPip) * 1.12
        && dist(pMcp, pTip) > dist(pMcp, pPip) * 1.05
    }

    let indexExt = isFingerExtended(mcp: .indexMCP, pip: .indexPIP, tip: .indexTip)
    let middleExt = isFingerExtended(mcp: .middleMCP, pip: .middlePIP, tip: .middleTip)
    let ringExt = isFingerExtended(mcp: .ringMCP, pip: .ringPIP, tip: .ringTip)
    let littleExt = isFingerExtended(mcp: .littleMCP, pip: .littlePIP, tip: .littleTip)

    let thumbExt: Bool
    if let pCmc = points[.thumbCMC], pCmc.confidence >= 0.25,
      let pIp = points[.thumbIP], pIp.confidence >= 0.25,
      let pTip = points[.thumbTip], pTip.confidence >= 0.25,
      let pIndexMcp = points[.indexMCP], pIndexMcp.confidence >= 0.25
    {
      thumbExt = dist(pCmc, pTip) > dist(pCmc, pIp) * 1.15
        && dist(wrist, pTip) > dist(wrist, pIndexMcp) * 0.85
    } else {
      thumbExt = false
    }

    let wristX = Double(wrist.location.x)
    let wristY = Double(1.0 - wrist.location.y)
    wristXHistory.append((ts: now, x: wristX))
    wristXHistory.removeAll(where: { (now - $0.ts) > 1.2 })
    if wristXHistory.count > 8 {
      wristXHistory.removeFirst(wristXHistory.count - 8)
    }

    let states = [indexExt, middleExt, ringExt, littleExt].compactMap { $0 }
    let extendedCount = states.filter { $0 }.count
    let baseConfidence = Double(wrist.confidence)

    // 手首の左右往復（バイバイ）の判定
    if extendedCount >= 2 && wristXHistory.count >= 4 {
      var minX = Double.greatestFiniteMagnitude
      var maxX = -Double.greatestFiniteMagnitude
      var directionChanges = 0
      var lastSign = 0
      for i in 0..<wristXHistory.count {
        let vx = wristXHistory[i].x
        minX = min(minX, vx)
        maxX = max(maxX, vx)
        if i > 0 {
          let delta = vx - wristXHistory[i - 1].x
          if abs(delta) >= 0.025 {
            let sign = delta > 0 ? 1 : -1
            if lastSign != 0 && sign != lastSign {
              directionChanges += 1
            }
            lastSign = sign
          }
        }
      }
      if directionChanges >= 2 && (maxX - minX) >= 0.08 {
        return ("wave", wristX, wristY, baseConfidence)
      }
    }

    if extendedCount >= 4 || (extendedCount >= 3 && thumbExt) {
      return ("open_palm", wristX, wristY, baseConfidence)
    }
    if indexExt == true && middleExt == true && ringExt == false && littleExt == false {
      return ("peace", wristX, wristY, baseConfidence)
    }
    if states.count >= 3 && extendedCount == 0 && !thumbExt {
      return ("fist", wristX, wristY, baseConfidence)
    }
    return ("none", wristX, wristY, 0.0)
  }

  private static func computeSmileScore(from face: VNFaceObservation?) -> Double {
    guard let pts = face?.landmarks?.outerLips?.normalizedPoints, pts.count >= 6 else {
      return 0.0
    }
    var minX = CGFloat.greatestFiniteMagnitude
    var maxX = -CGFloat.greatestFiniteMagnitude
    var leftY: CGFloat = 0
    var rightY: CGFloat = 0
    var sumY: CGFloat = 0
    for pt in pts {
      sumY += pt.y
      if pt.x < minX {
        minX = pt.x
        leftY = pt.y
      }
      if pt.x > maxX {
        maxX = pt.x
        rightY = pt.y
      }
    }
    let width = max(0.0, Double(maxX - minX))
    let midY = Double(sumY / CGFloat(pts.count))
    let cornerY = Double((leftY + rightY) * 0.5)
    let widthScore = max(0.0, min(1.0, (width - 0.34) / 0.18))
    let liftScore = max(0.0, min(1.0, (cornerY - midY + 0.005) / 0.045))
    return min(1.0, widthScore * 0.65 + liftScore * 0.35)
  }

  @available(iOS 14.0, *)
  private static func classifyBodyPose(_ observation: VNHumanBodyPoseObservation) -> String {
    guard let pts = try? observation.recognizedPoints(.all) else { return "none" }
    let leftShoulder = pts[.leftShoulder]
    let rightShoulder = pts[.rightShoulder]
    let leftWrist = pts[.leftWrist]
    let rightWrist = pts[.rightWrist]
    let nose = pts[.nose]
    let root = pts[.root]
    let leftKnee = pts[.leftKnee]
    let rightKnee = pts[.rightKnee]

    let leftUp: Bool
    if let lw = leftWrist, lw.confidence >= 0.35, let ls = leftShoulder, ls.confidence >= 0.35 {
      leftUp = lw.location.y > ls.location.y + 0.10
    } else {
      leftUp = false
    }
    let rightUp: Bool
    if let rw = rightWrist, rw.confidence >= 0.35, let rs = rightShoulder, rs.confidence >= 0.35 {
      rightUp = rw.location.y > rs.location.y + 0.10
    } else {
      rightUp = false
    }

    if leftUp && rightUp {
      return "arms_raised"
    }
    if leftUp {
      return "left_hand_up"
    }
    if rightUp {
      return "right_hand_up"
    }

    // しゃがみ判定: 腰(root)と膝の垂直距離が極端に縮んでいる、または頭が画面下部に寄っている
    if let r = root, r.confidence >= 0.35 {
      let kneeY = [leftKnee, rightKnee]
        .compactMap { ($0?.confidence ?? 0) >= 0.30 ? $0?.location.y : nil }
        .first
      if let ky = kneeY, abs(r.location.y - ky) < 0.08 {
        return "crouch"
      }
      if let n = nose, n.confidence >= 0.35, n.location.y < 0.36, r.location.y < 0.25 {
        return "crouch"
      }
    }
    return "none"
  }

  private static func computeAverageBrightness(from cgImage: CGImage) -> Double {
    let w = 8
    let h = 8
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
      data: &pixels,
      width: w,
      height: h,
      bitsPerComponent: 8,
      bytesPerRow: w * 4,
      space: colorSpace,
      bitmapInfo: bitmapInfo
    ) else {
      return 0.5
    }
    ctx.interpolationQuality = .low
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
    var lumaSum = 0.0
    for i in 0..<(w * h) {
      let base = i * 4
      let r = Double(pixels[base]) / 255.0
      let g = Double(pixels[base + 1]) / 255.0
      let b = Double(pixels[base + 2]) / 255.0
      lumaSum += 0.299 * r + 0.587 * g + 0.114 * b
    }
    return max(0.0, min(1.0, lumaSum / Double(w * h)))
  }

  private func enrollCurrentFace(name: String, result: @escaping FlutterResult) {
    guard !name.isEmpty else {
      result(["enrolled": false, "sampleCount": 0, "names": faceIdentityStore.enrolledNames(), "error": "empty_name"])
      return
    }
    encodeQueue.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async { result(["enrolled": false, "sampleCount": 0, "names": [], "error": "disposed"]) }
        return
      }
      self.frameLock.lock()
      let front = self.latestFrontImage
      self.frameLock.unlock()

      guard let cgImage = front else {
        let names = self.faceIdentityStore.enrolledNames()
        DispatchQueue.main.async {
          result(["enrolled": false, "sampleCount": 0, "names": names, "error": "no_camera_frame"])
        }
        return
      }

      let req = VNDetectFaceRectanglesRequest()
      let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
      do {
        try handler.perform([req])
        guard let largest = (req.results ?? []).max(by: {
          ($0.boundingBox.width * $0.boundingBox.height)
            < ($1.boundingBox.width * $1.boundingBox.height)
        }) else {
          let names = self.faceIdentityStore.enrolledNames()
          DispatchQueue.main.async {
            result(["enrolled": false, "sampleCount": 0, "names": names, "error": "no_face_detected"])
          }
          return
        }

        if let count = self.faceIdentityStore.enroll(
          name: name,
          in: cgImage,
          faceBox: largest.boundingBox
        ) {
          let names = self.faceIdentityStore.enrolledNames()
          DispatchQueue.main.async {
            result(["enrolled": true, "sampleCount": count, "names": names])
          }
        } else {
          let names = self.faceIdentityStore.enrolledNames()
          DispatchQueue.main.async {
            result(["enrolled": false, "sampleCount": 0, "names": names, "error": "feature_print_failed"])
          }
        }
      } catch {
        let names = self.faceIdentityStore.enrolledNames()
        DispatchQueue.main.async {
          result(["enrolled": false, "sampleCount": 0, "names": names, "error": error.localizedDescription])
        }
      }
    }
  }

  private func captureJpeg(
    mode: String,
    maxWidth: Int,
    quality: Double,
    result: @escaping FlutterResult
  ) {
    // リサイズ・合成・JPEG エンコードを専用バックグラウンドキューへ逃がしメインスレッド詰まりを解消
    encodeQueue.async { [weak self] in
      autoreleasepool {
        guard let self = self else {
          DispatchQueue.main.async { result(nil) }
          return
        }
        self.frameLock.lock()
        let front = self.latestFrontImage
        let rear = self.latestRearImage
        self.frameLock.unlock()

        let imageToEncode: UIImage?
        switch mode {
        case "front":
          if let img = front ?? rear {
            imageToEncode = self.resizeImage(UIImage(cgImage: img), maxWidth: CGFloat(maxWidth))
          } else {
            imageToEncode = nil
          }
        case "rear":
          if let img = rear ?? front {
            imageToEncode = self.resizeImage(UIImage(cgImage: img), maxWidth: CGFloat(maxWidth))
          } else {
            imageToEncode = nil
          }
        default: // "composite"
          if let f = front, let r = rear {
            imageToEncode = self.composeSideBySide(
              front: UIImage(cgImage: f),
              rear: UIImage(cgImage: r),
              totalWidth: CGFloat(maxWidth)
            )
          } else if let single = front ?? rear {
            imageToEncode = self.resizeImage(UIImage(cgImage: single), maxWidth: CGFloat(maxWidth))
          } else {
            imageToEncode = nil
          }
        }

        guard let uiImg = imageToEncode,
          let data = uiImg.jpegData(compressionQuality: CGFloat(quality))
        else {
          DispatchQueue.main.async { result(nil) }
          return
        }
        let typed = FlutterStandardTypedData(bytes: data)
        DispatchQueue.main.async {
          result(typed)
        }
      }
    }
  }

  private func resizeImage(_ image: UIImage, maxWidth: CGFloat) -> UIImage {
    let size = image.size
    guard size.width > maxWidth, size.width > 0 else { return image }
    let scale = maxWidth / size.width
    let target = CGSize(width: maxWidth, height: (size.height * scale).rounded())
    let renderer = PixelImageRenderer.makeRenderer(size: target)
    return renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
  }

  private func composeSideBySide(front: UIImage, rear: UIImage, totalWidth: CGFloat) -> UIImage {
    let halfW = totalWidth / 2.0
    let aspect = front.size.width > 0 ? (front.size.height / front.size.width) : 0.75
    let height = (halfW * aspect).rounded()
    let size = CGSize(width: totalWidth, height: height)
    let renderer = PixelImageRenderer.makeRenderer(size: size)
    return renderer.image { ctx in
      front.draw(in: CGRect(x: 0, y: 0, width: halfW, height: height))
      rear.draw(in: CGRect(x: halfW, y: 0, width: halfW, height: height))

      // 中央境界線とラベル
      UIColor.white.setFill()
      ctx.fill(CGRect(x: halfW - 1, y: 0, width: 2, height: height))
      let attrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.boldSystemFont(ofSize: 12),
        .foregroundColor: UIColor.white,
        .backgroundColor: UIColor.black.withAlphaComponent(0.55),
      ]
      let depthMinMm = snapshotDepthState().minMm
      let rearLabel: NSString = (isLiDARActive && depthMinMm < 5000)
        ? String(format: " REAR %.1fm ", Double(depthMinMm) / 1000.0) as NSString
        : " REAR "
      (" FRONT " as NSString).draw(at: CGPoint(x: 6, y: 6), withAttributes: attrs)
      rearLabel.draw(at: CGPoint(x: halfW + 6, y: 6), withAttributes: attrs)
    }
  }

  private func captureDepthHeatmapJpeg(result: @escaping FlutterResult) {
    depthLock.lock()
    let grid = latestDepthHeatmapGrid
    let fromFront = depthIsFromFront
    let lMm = rearDepthLeftMm
    let cMm = rearDepthCenterMm
    let rMm = rearDepthRightMm
    let fMm = frontDepthMm
    depthLock.unlock()

    guard grid.count == 48 * 36 else {
      DispatchQueue.main.async { result(nil) }
      return
    }

    // 描画と JPEG エンコードは encodeQueue 上で実行し visionQueue の顔追跡を止めない
    encodeQueue.async {
      autoreleasepool {
        let outW = 240
        let outH = 180
        let cellW = CGFloat(outW) / 48.0
        let cellH = CGFloat(outH) / 36.0
        let renderer = PixelImageRenderer.makeRenderer(size: CGSize(width: outW, height: outH))
        let img = renderer.image { ctx in
          let cg = ctx.cgContext
          UIColor(red: 0.09, green: 0.11, blue: 0.15, alpha: 1.0).setFill()
          cg.fill(CGRect(x: 0, y: 0, width: outW, height: outH))

          for gy in 0..<36 {
            for gx in 0..<48 {
              let v = grid[gy * 48 + gx]
              if v == 0 {
                continue
              }
              // v=255 (近) -> hue=0.0 (赤), v=1 (遠) -> hue=0.62 (青)
              let norm = CGFloat(v - 1) / 254.0
              let hue = 0.62 * (1.0 - norm)
              UIColor(hue: hue, saturation: 0.90, brightness: 0.92, alpha: 1.0).setFill()
              cg.fill(
                CGRect(
                  x: CGFloat(gx) * cellW,
                  y: CGFloat(gy) * cellH,
                  width: cellW + 0.4,
                  height: cellH + 0.4
                )
              )
            }
          }

          let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 10),
            .foregroundColor: UIColor.white,
            .backgroundColor: UIColor.black.withAlphaComponent(0.55),
          ]
          if fromFront {
            let label = fMm < 5000 ? String(format: " TrueDepth %.2fm ", Double(fMm) / 1000.0) : " TrueDepth "
            (label as NSString).draw(at: CGPoint(x: 6, y: 6), withAttributes: attrs)
          } else {
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.55).cgColor)
            cg.setLineWidth(1.0)
            cg.move(to: CGPoint(x: CGFloat(outW) / 3.0, y: 0))
            cg.addLine(to: CGPoint(x: CGFloat(outW) / 3.0, y: CGFloat(outH)))
            cg.move(to: CGPoint(x: CGFloat(outW) * 2.0 / 3.0, y: 0))
            cg.addLine(to: CGPoint(x: CGFloat(outW) * 2.0 / 3.0, y: CGFloat(outH)))
            cg.strokePath()

            func fmt(_ mm: Int, _ prefix: String) -> NSString {
              mm < 5000 ? String(format: " %@:%.1fm ", prefix, Double(mm) / 1000.0) as NSString : " \(prefix):-- " as NSString
            }
            fmt(lMm, "L").draw(at: CGPoint(x: 6, y: 6), withAttributes: attrs)
            fmt(cMm, "C").draw(at: CGPoint(x: outW / 3 + 6, y: 6), withAttributes: attrs)
            fmt(rMm, "R").draw(at: CGPoint(x: (outW * 2) / 3 + 6, y: 6), withAttributes: attrs)
          }
        }

        let data = img.jpegData(compressionQuality: 0.72)
        DispatchQueue.main.async {
          if let d = data {
            result(FlutterStandardTypedData(bytes: d))
          } else {
            result(nil)
          }
        }
      }
    }
  }

  private func captureTelephotoJpeg(
    maxWidth: Int,
    quality: Double,
    result: @escaping FlutterResult
  ) {
    sessionQueue.async { [weak self] in
      autoreleasepool {
        guard let self = self else {
          DispatchQueue.main.async { result(nil) }
          return
        }

        self.frameLock.lock()
        let preTeardownFallback = self.latestRearImage ?? self.latestFrontImage
        self.frameLock.unlock()

        if let teleCam = AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: .back),
          let input = try? AVCaptureDeviceInput(device: teleCam)
        {
          let wasRunning = self.captureSession != nil
          let wasDual = self.isDualActive
          let savedPreferred = self.preferredCamera
          if wasRunning {
            self.teardownSessionLocked()
          }
          defer {
            if wasRunning {
              _ = self.startSessionLocked(dualCamera: wasDual, preferred: savedPreferred)
            }
          }

          let session = AVCaptureSession()
          session.automaticallyConfiguresApplicationAudioSession = false
          session.beginConfiguration()
          if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
          } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
          }

          let grabber = _TelephotoFrameGrabber(ciContext: self.ciContext)
          let output = AVCaptureVideoDataOutput()
          output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
          ]
          output.alwaysDiscardsLateVideoFrames = true
          output.setSampleBufferDelegate(grabber, queue: self.telephotoQueue)

          if session.canAddInput(input), session.canAddOutput(output) {
            session.addInput(input)
            session.addOutput(output)
            if let conn = output.connection(with: .video) {
              self.applyOrientation(to: conn, mirrored: false)
            }
            session.commitConfiguration()
            session.startRunning()
            let captured = grabber.waitForImage(timeoutSec: 1.8)
            output.setSampleBufferDelegate(nil, queue: nil)
            session.stopRunning()

            if let cg = captured {
              let stamped = self.renderSpotZoomImage(
                UIImage(cgImage: cg),
                maxWidth: CGFloat(maxWidth),
                badge: " TELE 2x "
              )
              if let data = stamped.jpegData(compressionQuality: CGFloat(quality)) {
                DispatchQueue.main.async {
                  result([
                    "jpeg": FlutterStandardTypedData(bytes: data),
                    "opticalTelephoto": true,
                  ])
                }
                return
              }
            }
          } else {
            output.setSampleBufferDelegate(nil, queue: nil)
            session.commitConfiguration()
          }
        }

        // 非望遠端末・タイムアウト・セッション失敗時向け 2x 中央クロップフォールバック
        self.frameLock.lock()
        let fallback = self.latestRearImage ?? self.latestFrontImage ?? preTeardownFallback
        self.frameLock.unlock()

        guard let src = fallback,
          let cropped = src.cropping(
            to: CGRect(
              x: CGFloat(src.width) * 0.25,
              y: CGFloat(src.height) * 0.25,
              width: CGFloat(src.width) * 0.5,
              height: CGFloat(src.height) * 0.5
            )
          )
        else {
          DispatchQueue.main.async { result(nil) }
          return
        }
        let stamped = self.renderSpotZoomImage(
          UIImage(cgImage: cropped),
          maxWidth: CGFloat(maxWidth),
          badge: " ZOOM 2x "
        )
        guard let data = stamped.jpegData(compressionQuality: CGFloat(quality)) else {
          DispatchQueue.main.async { result(nil) }
          return
        }
        DispatchQueue.main.async {
          result([
            "jpeg": FlutterStandardTypedData(bytes: data),
            "opticalTelephoto": false,
          ])
        }
      }
    }
  }

  private func renderSpotZoomImage(_ image: UIImage, maxWidth: CGFloat, badge: String) -> UIImage {
    let resized = resizeImage(image, maxWidth: maxWidth)
    let renderer = PixelImageRenderer.makeRenderer(size: resized.size)
    return renderer.image { _ in
      resized.draw(in: CGRect(origin: .zero, size: resized.size))
      let attrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.boldSystemFont(ofSize: 14),
        .foregroundColor: UIColor.white,
        .backgroundColor: UIColor.systemIndigo.withAlphaComponent(0.85),
      ]
      (badge as NSString).draw(at: CGPoint(x: 10, y: 10), withAttributes: attrs)
    }
  }
}

private final class _TelephotoFrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  private let ciContext: CIContext
  private let semaphore = DispatchSemaphore(value: 0)
  private let lock = NSLock()
  private var frameCount = 0
  private var capturedImage: CGImage?

  init(ciContext: CIContext) {
    self.ciContext = ciContext
  }

  func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    lock.lock()
    if capturedImage != nil {
      lock.unlock()
      return
    }
    frameCount += 1
    let currentCount = frameCount
    lock.unlock()

    // AE/AF 安定のため最初の 3 フレームを捨てる
    autoreleasepool {
      guard currentCount >= 4,
        let pb = CMSampleBufferGetImageBuffer(sampleBuffer)
      else { return }
      let ci = CIImage(cvPixelBuffer: pb)
      guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return }

      lock.lock()
      if capturedImage == nil {
        capturedImage = cg
        semaphore.signal()
      }
      lock.unlock()
    }
  }

  func waitForImage(timeoutSec: TimeInterval) -> CGImage? {
    _ = semaphore.wait(timeout: .now() + timeoutSec)
    lock.lock()
    defer { lock.unlock() }
    return capturedImage
  }
}

/// Apple Vision `VNGenerateImageFeaturePrintRequest`（A14 Neural Engine・外部モデル不要）を用いた
/// 完全オンデバイスの家族顔登録・識別ストア。
private final class FaceIdentityStore {
  private struct PersistedStore: Codable {
    var revision: Int
    var entries: [String: [Data]]
  }

  private let lock = NSLock()
  private let maxPeople = 12
  private let maxSamplesPerPerson = 5
  private var samplesByName: [String: [VNFeaturePrintObservation]] = [:]
  private var activeRevision: Int = 0

  init() {
    loadFromDiskLocked()
  }

  var hasEnrolledPeople: Bool {
    lock.lock()
    defer { lock.unlock() }
    return !samplesByName.isEmpty
  }

  func enrolledNames() -> [String] {
    lock.lock()
    defer { lock.unlock() }
    return samplesByName.keys.sorted()
  }

  func deletePerson(name: String) -> [String] {
    lock.lock()
    samplesByName.removeValue(forKey: name)
    saveToDiskLocked()
    let remaining = samplesByName.keys.sorted()
    lock.unlock()
    return remaining
  }

  func clearAll() {
    lock.lock()
    samplesByName.removeAll()
    try? FileManager.default.removeItem(at: Self.storeFileURL())
    lock.unlock()
  }

  func enroll(name: String, in cgImage: CGImage, faceBox: CGRect) -> Int? {
    guard let obs = computeFeaturePrint(in: cgImage, faceBox: faceBox) else {
      return nil
    }
    lock.lock()
    defer { lock.unlock() }
    if activeRevision != 0 && activeRevision != obs.requestRevision {
      samplesByName.removeAll()
    }
    activeRevision = obs.requestRevision
    var list = samplesByName[name] ?? []
    if samplesByName[name] == nil && samplesByName.count >= maxPeople {
      return nil
    }
    list.append(obs)
    if list.count > maxSamplesPerPerson {
      list.removeFirst(list.count - maxSamplesPerPerson)
    }
    samplesByName[name] = list
    saveToDiskLocked()
    return list.count
  }

  func identifyFace(
    in cgImage: CGImage,
    faceBox: CGRect
  ) -> (name: String, confidence: Double)? {
    guard let query = computeFeaturePrint(in: cgImage, faceBox: faceBox) else {
      return nil
    }
    lock.lock()
    let snapshot = samplesByName
    lock.unlock()
    guard !snapshot.isEmpty else { return nil }

    var bestName: String?
    var bestDist: Float = .greatestFiniteMagnitude
    var secondBestDist: Float = .greatestFiniteMagnitude

    for (name, samples) in snapshot {
      var personBest: Float = .greatestFiniteMagnitude
      for sample in samples {
        guard sample.requestRevision == query.requestRevision else { continue }
        var dist: Float = .greatestFiniteMagnitude
        do {
          try query.computeDistance(&dist, to: sample)
          if dist < personBest {
            personBest = dist
          }
        } catch {
          continue
        }
      }
      if personBest < bestDist {
        secondBestDist = bestDist
        bestDist = personBest
        bestName = name
      } else if personBest < secondBestDist {
        secondBestDist = personBest
      }
    }

    guard let matched = bestName else { return nil }

    // Vision FeaturePrint Revision 2 (iOS 17+) は単位ベクトル距離 [0..2], Revision 1 は [0..30+]
    let isRev2: Bool
    if #available(iOS 17.0, *) {
      isRev2 = (query.requestRevision == VNGenerateImageFeaturePrintRequestRevision2)
    } else {
      isRev2 = false
    }
    let threshold: Float = isRev2 ? 0.92 : 16.5
    let normScale: Float = isRev2 ? 1.25 : 22.0
    guard bestDist <= threshold else { return nil }

    // 複数人登録時に 1 位と 2 位の距離差がほぼない曖昧ケースは誤識別を避ける
    if snapshot.count >= 2 && secondBestDist < .greatestFiniteMagnitude {
      let minMargin: Float = isRev2 ? 0.04 : 0.8
      if (secondBestDist - bestDist) < minMargin {
        return nil
      }
    }

    let conf = max(0.0, min(1.0, Double(1.0 - (bestDist / normScale))))
    return (matched, conf)
  }

  private func computeFeaturePrint(
    in cgImage: CGImage,
    faceBox: CGRect
  ) -> VNFeaturePrintObservation? {
    let imgW = CGFloat(cgImage.width)
    let imgH = CGFloat(cgImage.height)
    guard imgW > 16, imgH > 16 else { return nil }

    // Vision 正規化座標（左下原点）-> CGImage ピクセル座標（左上原点）へ変換し周囲 12% マージンを付加
    let padX = faceBox.width * 0.12
    let padY = faceBox.height * 0.12
    let nx = max(0.0, faceBox.minX - padX)
    let nyTop = max(0.0, 1.0 - (faceBox.maxY + padY))
    let nw = min(1.0 - nx, faceBox.width + padX * 2)
    let nh = min(1.0 - nyTop, faceBox.height + padY * 2)

    let cropRect = CGRect(
      x: floor(nx * imgW),
      y: floor(nyTop * imgH),
      width: max(16.0, floor(nw * imgW)),
      height: max(16.0, floor(nh * imgH))
    ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

    guard cropRect.width >= 16, cropRect.height >= 16,
      let cropped = cgImage.cropping(to: cropRect)
    else {
      return nil
    }

    let req = VNGenerateImageFeaturePrintRequest()
    if #available(iOS 17.0, *) {
      req.revision = VNGenerateImageFeaturePrintRequestRevision2
    } else {
      req.revision = VNGenerateImageFeaturePrintRequestRevision1
    }
    let handler = VNImageRequestHandler(cgImage: cropped, orientation: .up, options: [:])
    do {
      try handler.perform([req])
      return req.results?.first as? VNFeaturePrintObservation
    } catch {
      return nil
    }
  }

  private static func storeFileURL() -> URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    return base.appendingPathComponent("ai_bot_faces_v1.json")
  }

  private func saveToDiskLocked() {
    var encodedEntries: [String: [Data]] = [:]
    for (name, list) in samplesByName {
      let blobs = list.compactMap {
        try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
      }
      if !blobs.isEmpty {
        encodedEntries[name] = blobs
      }
    }
    let payload = PersistedStore(revision: activeRevision, entries: encodedEntries)
    if let data = try? JSONEncoder().encode(payload) {
      try? data.write(to: Self.storeFileURL(), options: [.atomic])
    }
  }

  private func loadFromDiskLocked() {
    guard let data = try? Data(contentsOf: Self.storeFileURL()),
      let payload = try? JSONDecoder().decode(PersistedStore.self, from: data)
    else {
      return
    }
    activeRevision = payload.revision
    var restored: [String: [VNFeaturePrintObservation]] = [:]
    for (name, blobs) in payload.entries {
      let obsList = blobs.compactMap {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: $0)
      }
      if !obsList.isEmpty {
        restored[name] = obsList
      }
    }
    samplesByName = restored
  }
}
