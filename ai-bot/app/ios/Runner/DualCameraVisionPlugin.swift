import AVFoundation
import CoreGraphics
import CoreImage
import Flutter
import UIKit
import Vision

final class DualCameraVisionPlugin: NSObject, FlutterPlugin, FlutterStreamHandler,
  AVCaptureVideoDataOutputSampleBufferDelegate
{
  private let sessionQueue = DispatchQueue(label: "ai_bot.camera.session")
  private let visionQueue = DispatchQueue(label: "ai_bot.camera.vision")
  private let frameLock = NSLock()
  private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

  private var captureSession: AVCaptureSession?
  private var frontOutput: AVCaptureVideoDataOutput?
  private var rearOutput: AVCaptureVideoDataOutput?

  private var latestFrontImage: CGImage?
  private var latestRearImage: CGImage?

  private var isDualActive = false
  private var preferredCamera = "front"
  private var lastVisionTimestamp: CFAbsoluteTime = 0
  private var visionBusy = false

  private var eventSink: FlutterEventSink?
  private var interruptionObservers: [NSObjectProtocol] = []

  override init() {
    super.init()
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
      }
    )
  }

  deinit {
    let nc = NotificationCenter.default
    for obs in interruptionObservers {
      nc.removeObserver(obs)
    }
  }

  private func emitSessionInterruption(interrupted: Bool) {
    eventSink?([
      "interrupted": interrupted,
      "detected": false,
      "cx": 0.5,
      "cy": 0.5,
      "width": 0.0,
      "height": 0.0,
      "personDetected": false,
      "personCx": 0.5,
      "personCy": 0.5,
      "personWidth": 0.0,
      "personHeight": 0.0,
      "dualActive": isDualActive,
      "activeCamera": preferredCamera,
      "sourceIsFront": true,
    ])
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
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isMultiCamSupported":
      result(checkDualCamHardwareSupport())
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
    case "captureJpeg":
      let args = call.arguments as? [String: Any]
      let mode = args?["mode"] as? String ?? "composite"
      let maxWidth = args?["maxWidth"] as? Int ?? 640
      let quality = args?["quality"] as? Double ?? 0.65
      captureJpeg(mode: mode, maxWidth: maxWidth, quality: quality, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func checkDualCamHardwareSupport() -> Bool {
    guard AVCaptureMultiCamSession.isMultiCamSupported else { return false }
    return findFrontAndRearDevices() != nil
  }

  private func findFrontAndRearDevices() -> (front: AVCaptureDevice, rear: AVCaptureDevice)? {
    let discovery = AVCaptureDevice.DiscoverySession(
      deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera],
      mediaType: .video,
      position: .unspecified
    )
    for deviceSet in discovery.supportedMultiCamDeviceSets {
      var frontCam: AVCaptureDevice?
      var rearUltra: AVCaptureDevice?
      var rearWide: AVCaptureDevice?
      for device in deviceSet {
        if device.position == .front && device.deviceType == .builtInWideAngleCamera {
          frontCam = device
        } else if device.position == .back && device.deviceType == .builtInUltraWideCamera {
          rearUltra = device
        } else if device.position == .back && device.deviceType == .builtInWideAngleCamera {
          rearWide = device
        }
      }
      if let f = frontCam, let r = rearUltra ?? rearWide {
        return (f, r)
      }
    }
    return nil
  }

  private func startSession(
    dualCamera: Bool,
    preferred: String,
    result: @escaping FlutterResult
  ) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      self.teardownSessionLocked()
      self.preferredCamera = preferred

      let pair = dualCamera ? self.findFrontAndRearDevices() : nil
      if dualCamera, AVCaptureMultiCamSession.isMultiCamSupported, let pair = pair {
        if self.configureMultiCam(frontDevice: pair.front, rearDevice: pair.rear) {
          self.isDualActive = true
          DispatchQueue.main.async {
            result(["dualActive": true, "activeCamera": self.preferredCamera])
          }
          return
        }
      }

      let ok = self.configureSingleCam(position: preferred == "rear" ? .back : .front)
      self.isDualActive = false
      DispatchQueue.main.async {
        if ok {
          result(["dualActive": false, "activeCamera": self.preferredCamera])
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

  private func stopSession(result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      self?.teardownSessionLocked()
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func switchCamera(to camera: String, result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      self.preferredCamera = camera
      if self.isDualActive {
        DispatchQueue.main.async {
          result(["dualActive": true, "activeCamera": camera])
        }
        return
      }
      self.teardownSessionLocked()
      let ok = self.configureSingleCam(position: camera == "rear" ? .back : .front)
      DispatchQueue.main.async {
        result(["dualActive": false, "activeCamera": camera, "ok": ok])
      }
    }
  }

  private func teardownSessionLocked() {
    if let session = captureSession, session.isRunning {
      session.stopRunning()
    }
    captureSession = nil
    frontOutput = nil
    rearOutput = nil
    isDualActive = false
    frameLock.lock()
    latestFrontImage = nil
    latestRearImage = nil
    frameLock.unlock()
  }

  private func configureMultiCamFormat(device: AVCaptureDevice) {
    let candidates = device.formats.filter { format in
      guard format.isMultiCamSupported else { return false }
      let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
      return dims.width >= 640 && dims.width <= 1280
    }.sorted { a, b in
      let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
      let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
      return da.width < db.width
    }
    guard let chosen = candidates.first else { return }
    do {
      try device.lockForConfiguration()
      device.activeFormat = chosen
      device.unlockForConfiguration()
    } catch {
      // デフォルトフォーマットのまま続行
    }
  }

  private func configureMultiCam(
    frontDevice: AVCaptureDevice,
    rearDevice: AVCaptureDevice
  ) -> Bool {
    let session = AVCaptureMultiCamSession()
    session.automaticallyConfiguresApplicationAudioSession = false
    session.beginConfiguration()

    configureMultiCamFormat(device: frontDevice)
    configureMultiCamFormat(device: rearDevice)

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
    session.commitConfiguration()

    frontOutput = fOutput
    rearOutput = rOutput
    captureSession = session
    session.startRunning()
    return session.isRunning
  }

  private func configureSingleCam(position: AVCaptureDevice.Position) -> Bool {
    let device: AVCaptureDevice?
    if position == .back {
      device = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
        ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    } else {
      device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }
    guard let cam = device, let input = try? AVCaptureDeviceInput(device: cam) else {
      return false
    }

    let session = AVCaptureSession()
    session.automaticallyConfiguresApplicationAudioSession = false
    session.beginConfiguration()
    if session.canSetSessionPreset(.vga640x480) {
      session.sessionPreset = .vga640x480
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
    session.commitConfiguration()

    if position == .front {
      frontOutput = output
      rearOutput = nil
    } else {
      rearOutput = output
      frontOutput = nil
    }
    captureSession = session
    session.startRunning()
    return session.isRunning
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
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
    guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }

    let isFront = (output === frontOutput)
    frameLock.lock()
    if isFront {
      latestFrontImage = cgImage
    } else {
      latestRearImage = cgImage
    }
    frameLock.unlock()

    // 前面フレーム（または単眼アクティブカメラ）でのみ Vision 顔・全身検出を実行
    let shouldRunVision = isFront || (!isDualActive && frontOutput == nil)
    if shouldRunVision {
      let now = CFAbsoluteTimeGetCurrent()
      if !visionBusy && (now - lastVisionTimestamp) >= 0.10 {
        lastVisionTimestamp = now
        visionBusy = true
        runVisionDetection(on: cgImage, isFront: isFront)
      }
    }
  }

  private func runVisionDetection(on cgImage: CGImage, isFront: Bool) {
    defer { visionBusy = false }
    let faceRequest = VNDetectFaceRectanglesRequest()
    var requests: [VNRequest] = [faceRequest]
    var humanRequest: VNDetectHumanRectanglesRequest?
    if #available(iOS 13.0, *) {
      let hReq = VNDetectHumanRectanglesRequest()
      if #available(iOS 15.0, *) {
        hReq.upperBodyOnly = false
      }
      humanRequest = hReq
      requests.append(hReq)
    }

    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
    do {
      try handler.perform(requests)
      let faces = faceRequest.results ?? []
      let largestFace = faces.max(by: {
        ($0.boundingBox.width * $0.boundingBox.height)
          < ($1.boundingBox.width * $1.boundingBox.height)
      })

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

      // Vision は左下原点 (0..1) -> UI向けに Y 反転 (0=上, 1=下)
      let payload: [String: Any] = [
        "detected": largestFace != nil,
        "cx": largestFace.map { Double($0.boundingBox.midX) } ?? 0.5,
        "cy": largestFace.map { Double(1.0 - $0.boundingBox.midY) } ?? 0.5,
        "width": largestFace.map { Double($0.boundingBox.width) } ?? 0.0,
        "height": largestFace.map { Double($0.boundingBox.height) } ?? 0.0,
        "personDetected": personDetected,
        "personCx": personCx,
        "personCy": personCy,
        "personWidth": personWidth,
        "personHeight": personHeight,
        "dualActive": isDualActive,
        "activeCamera": preferredCamera,
        "sourceIsFront": isFront,
      ]
      DispatchQueue.main.async { [weak self] in
        self?.eventSink?(payload)
      }
    } catch {
      // 1フレーム失敗時はスキップ
    }
  }

  private func captureJpeg(
    mode: String,
    maxWidth: Int,
    quality: Double,
    result: @escaping FlutterResult
  ) {
    frameLock.lock()
    let front = latestFrontImage
    let rear = latestRearImage
    frameLock.unlock()

    let imageToEncode: UIImage?
    switch mode {
    case "front":
      if let img = front ?? rear {
        imageToEncode = resizeImage(UIImage(cgImage: img), maxWidth: CGFloat(maxWidth))
      } else {
        imageToEncode = nil
      }
    case "rear":
      if let img = rear ?? front {
        imageToEncode = resizeImage(UIImage(cgImage: img), maxWidth: CGFloat(maxWidth))
      } else {
        imageToEncode = nil
      }
    default: // "composite"
      if let f = front, let r = rear {
        imageToEncode = composeSideBySide(
          front: UIImage(cgImage: f),
          rear: UIImage(cgImage: r),
          totalWidth: CGFloat(maxWidth)
        )
      } else if let single = front ?? rear {
        imageToEncode = resizeImage(UIImage(cgImage: single), maxWidth: CGFloat(maxWidth))
      } else {
        imageToEncode = nil
      }
    }

    guard let uiImg = imageToEncode,
      let data = uiImg.jpegData(compressionQuality: CGFloat(quality))
    else {
      result(nil)
      return
    }
    result(FlutterStandardTypedData(bytes: data))
  }

  private func resizeImage(_ image: UIImage, maxWidth: CGFloat) -> UIImage {
    let size = image.size
    guard size.width > maxWidth, size.width > 0 else { return image }
    let scale = maxWidth / size.width
    let target = CGSize(width: maxWidth, height: size.height * scale)
    let renderer = UIGraphicsImageRenderer(size: target)
    return renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
  }

  private func composeSideBySide(front: UIImage, rear: UIImage, totalWidth: CGFloat) -> UIImage {
    let halfW = totalWidth / 2.0
    let aspect = front.size.width > 0 ? (front.size.height / front.size.width) : 0.75
    let height = halfW * aspect
    let size = CGSize(width: totalWidth, height: height)
    let renderer = UIGraphicsImageRenderer(size: size)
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
      (" FRONT " as NSString).draw(at: CGPoint(x: 6, y: 6), withAttributes: attrs)
      (" REAR " as NSString).draw(at: CGPoint(x: halfW + 6, y: 6), withAttributes: attrs)
    }
  }
}
