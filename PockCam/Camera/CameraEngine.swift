import Foundation
import AVFoundation
import AVKit
import Photos
import UIKit
import CoreImage

final class CameraEngine: NSObject, ObservableObject {
    static let shared = CameraEngine()

    let session = AVCaptureSession()
    let photoOutput = AVCapturePhotoOutput()
    let videoOutput = AVCaptureVideoDataOutput()

    private let sessionQueue = DispatchQueue(label: "app.pockcam.session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "app.pockcam.video", qos: .userInitiated)
    private var delegateLock = NSLock()
    private var captureDelegates: [Int64: CaptureJob] = [:]
    private var coordPreviewLayer: AVCaptureVideoPreviewLayer?

    // Live frame callback (called on videoQueue)
    var frameHandler: ((CVPixelBuffer) -> Void)?

    @Published var permissionStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published var isRunning = false
    @Published var isReady = false
    @Published var isCapturing = false
    @Published var isFrontCamera = false
    @Published var availableZoomSteps: [Double] = [1.0]
    @Published var currentZoom: Double = 1.0
    @Published var minZoom: Double = 1.0
    @Published var maxZoom: Double = 10.0
    @Published var flashSupported = true
    @Published var rawSupported = false
    @Published var proRawSupported = false

    // Telemetry for UI readouts
    @Published var liveISO: Double = 100
    @Published var liveShutter: Double = 1.0 / 125.0
    @Published var liveKelvin: Double = 5600
    @Published var liveEV: Double = 0.0
    @Published var liveFocus: Double = 0.5
    @Published var aeAfLocked = false
    @Published var minISO: Double = 32
    @Published var maxISO: Double = 3200
    @Published var minShutter: Double = 1.0 / 8000.0
    @Published var maxShutter: Double = 1.0

    // Histogram (64 bins normalized 0...1)
    @Published var histLuma: [Double] = Array(repeating: 0, count: 64)
    @Published var histR: [Double] = Array(repeating: 0, count: 64)
    @Published var histG: [Double] = Array(repeating: 0, count: 64)
    @Published var histB: [Double] = Array(repeating: 0, count: 64)

    @Published var previewAspect: CGFloat = 0.75
    @Published var alertMessage: String?

    private var settings: SettingsStore!
    private var configured = false
    private var lastHistogramTime: CFAbsoluteTime = 0
    private var lastTelemetryTime: CFAbsoluteTime = 0
    private var currentAngle: CGFloat = 90
    private var referenceOrientation: UIDeviceOrientation = .portrait
    private var previewViewSize: CGSize = CGSize(width: 900, height: 1200)

    private override init() {
        super.init()
    }

    func attach(settings: SettingsStore) {
        self.settings = settings
        currentZoom = settings.config.zoomFactor
        checkPermissionAndConfigure()
    }

    func checkPermissionAndConfigure() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        permissionStatus = status
        switch status {
        case .authorized:
            configureSessionIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.permissionStatus = granted ? .authorized : .denied
                    if granted { self?.configureSessionIfNeeded() }
                }
            }
        default:
            break
        }
    }

    private func configureSessionIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self = self, let settings = self.settings else { return }
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                // Add video data output
                if self.session.canAddOutput(self.videoOutput) {
                    self.videoOutput.setSampleBufferDelegate(self, queue: self.videoQueue)
                    self.videoOutput.alwaysDiscardsLateVideoFrames = true
                    self.videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                    self.session.addOutput(self.videoOutput)
                }

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                    self.photoOutput.isHighResolutionCaptureEnabled = false
                }

                // Pre-enable ProRAW if desired before session starts
                if self.photoOutput.isAppleProRAWSupported && settings.config.rawMode == 2 {
                    self.photoOutput.isAppleProRAWEnabled = true
                }

                self.session.commitConfiguration()
                self.coordPreviewLayer = AVCaptureVideoPreviewLayer(session: self.session)
                self.coordPreviewLayer?.videoGravity = .resizeAspectFill
                self.configured = true
            }

            let rawPref = settings.config.rawMode
            self.reconfigureRawModeOnSessionQueue(mode: rawPref)
            self.selectCameraOnSessionQueue(front: self.isFrontCamera, preserveZoom: true)

            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = self.session.isRunning
                self.isReady = true
            }
            self.applyAngleOnSessionQueue(self.currentAngle)
            self.publishDeviceCapabilities()
        }
    }

    func start() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.configured && !self.session.isRunning {
                self.session.startRunning()
                DispatchQueue.main.async { self.isRunning = true }
            } else if !self.configured {
                DispatchQueue.main.async { self.checkPermissionAndConfigure() }
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    // MARK: - Orientation
    func updateOrientationFromDevice() {
        let o = UIDevice.current.orientation
        let angle: CGFloat
        switch o {
        case .portrait: angle = 90; referenceOrientation = o
        case .landscapeLeft: angle = 180; referenceOrientation = o
        case .landscapeRight: angle = 0; referenceOrientation = o
        case .portraitUpsideDown: angle = 270; referenceOrientation = o
        default: angle = currentAngle
        }
        guard angle != currentAngle else { return }
        currentAngle = angle
        sessionQueue.async { [weak self] in
            self?.applyAngleOnSessionQueue(angle)
        }
    }

    private func applyAngleOnSessionQueue(_ angle: CGFloat) {
        for output in [videoOutput as AVCaptureOutput, photoOutput as AVCaptureOutput] {
            if let conn = output.connection(with: .video), conn.isVideoRotationAngleSupported(angle) {
                conn.videoRotationAngle = angle
            }
        }
        if let conn = videoOutput.connection(with: .video) {
            if isFrontCamera && conn.isVideoMirroringSupported {
                // Mirror handled in Metal shader; keep sensor buffer unmirrored for shader UV logic
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = false
            }
        }
    }

    func updatePreviewFrame(size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        previewViewSize = size
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.coordPreviewLayer?.frame = CGRect(origin: .zero, size: size)
            if let layer = self.coordPreviewLayer?.connection {
                let angle = self.currentAngle
                if layer.isVideoRotationAngleSupported(angle) {
                    layer.videoRotationAngle = angle
                }
                layer.automaticallyAdjustsVideoMirroring = false
                layer.isVideoMirrored = self.isFrontCamera
            }
        }
    }

    // MARK: - Camera switching & zoom
    private func makeBackDevice() -> AVCaptureDevice? {
        if let d = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) { return d }
        if let d = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) { return d }
        if let d = AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back) { return d }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    private func makeFrontDevice() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    private func selectCameraOnSessionQueue(front: Bool, preserveZoom: Bool, desiredZoom: Double? = nil) {
        guard let device = front ? makeFrontDevice() : makeBackDevice() else { return }
        session.beginConfiguration()
        for input in session.inputs {
            session.removeInput(input)
        }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
            }
        } catch {
            DispatchQueue.main.async { self.alertMessage = "镜头初始化失败：\(error.localizedDescription)" }
        }

        // Ensure outputs still attached
        if !session.outputs.contains(videoOutput), session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }
        if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }

        if device.hasFlash == false {
            photoOutput.isAppleProRAWEnabled = photoOutput.isAppleProRAWEnabled
        }

        session.commitConfiguration()
        applyAngleOnSessionQueue(currentAngle)

        let minZ = Double(device.minAvailableVideoZoomFactor)
        let maxZ = min(Double(device.maxAvailableVideoZoomFactor), 20.0)

        var steps = Set<Double>()
        steps.insert(round(minZ * 10) / 10.0)
        if minZ <= 1.0 { steps.insert(1.0) }
        for sw in device.virtualDeviceSwitchOverVideoZoomFactors {
            let v = sw.doubleValue
            if v >= minZ - 0.05 && v <= maxZ { steps.insert((v * 10).rounded() / 10.0) }
        }
        // Common optical focal lengths if within reach
        for candidate in [0.5, 1.0, 2.0, 5.0] where candidate >= minZ - 0.03 && candidate <= maxZ {
            steps.insert(candidate)
        }
        let sortedSteps = steps.sorted()

        let targetZoom: Double
        if let desired = desiredZoom {
            targetZoom = max(minZ, min(maxZ, desired))
        } else if preserveZoom {
            targetZoom = max(minZ, min(maxZ, currentZoom))
        } else {
            targetZoom = min(max(1.0, minZ), maxZ)
        }

        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = CGFloat(targetZoom)
            device.unlockForConfiguration()
        } catch {}

        DispatchQueue.main.async {
            self.isFrontCamera = front
            self.availableZoomSteps = front ? [1.0] : (sortedSteps.isEmpty ? [1.0] : sortedSteps)
            self.minZoom = minZ
            self.maxZoom = maxZ
            self.currentZoom = targetZoom
            self.flashSupported = device.hasFlash
            if front {
                self.isFrontCamera = true
            }
            self.publishDeviceCapabilities()
            self.applyExposureOnSessionQueue()
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let nextFront = !self.isFrontCamera
            self.selectCameraOnSessionQueue(front: nextFront, preserveZoom: false)
        }
    }

    func setZoom(_ zoom: Double, animatedHaptic: Bool = false) {
        sessionQueue.async { [weak self] in
            guard let self = self, let device = (self.session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
            let z = max(Double(device.minAvailableVideoZoomFactor), min(Double(device.maxAvailableVideoZoomFactor), zoom))
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = CGFloat(z)
                device.unlockForConfiguration()
            } catch {}
            let clamped = z
            let rounded = (clamped * 100).rounded() / 100
            DispatchQueue.main.async {
                if abs(self.currentZoom - rounded) > 0.005 {
                    self.currentZoom = rounded
                    if let settings = self.settings, settings.config.preserveSettings {
                        var c = settings.config
                        c.zoomFactor = rounded
                        settings.config = c
                    }
                }
            }
        }
    }

    func cycleZoomStep(direction: Int = 1) {
        let steps = availableZoomSteps.isEmpty ? [1.0] : availableZoomSteps
        let current = currentZoom
        let idx: Int
        if direction > 0 {
            idx = steps.firstIndex(where: { $0 > current + 0.06 }) ?? 0
        } else {
            idx = steps.lastIndex(where: { $0 < current - 0.06 }) ?? (steps.count - 1)
        }
        setZoom(steps[idx])
        FeedbackEngine.shared.tick()
    }

    // MARK: - Flash & torch
    func cycleFlashMode() {
        guard let settings = settings else { return }
        let next = (settings.config.flashMode + 1) % 3
        var c = settings.config
        c.flashMode = next
        settings.config = c
        if next == 0 { setTorch(false) } else { setTorch(false) }
        FeedbackEngine.shared.slide()
    }

    func setFlashMode(_ mode: Int) {
        guard let settings = settings else { return }
        var c = settings.config
        c.flashMode = mode
        settings.config = c
        FeedbackEngine.shared.slide()
    }

    func setTorch(_ on: Bool) {
        sessionQueue.async { [weak self] in
            guard let self = self, let device = (self.session.inputs.first as? AVCaptureDeviceInput)?.device, device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                if on {
                    if device.isTorchModeSupported(.on) { try device.setTorchModeOn(level: 0.8) }
                } else if device.isTorchModeSupported(.off) {
                    device.torchMode = .off
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Focus & exposure points
    func focusAndExpose(atNormalizedPoint p: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self = self, let device = (self.session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
            let size = self.previewViewSize
            var devicePoint = CGPoint(x: p.x * size.width, y: p.y * size.height)
            if let layer = self.coordPreviewLayer, layer.bounds.width > 0 {
                devicePoint = layer.captureDevicePointConverted(fromLayerPoint: CGPoint(x: p.x * layer.bounds.width, y: p.y * layer.bounds.height))
            }

            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch {}
            DispatchQueue.main.async {
                self.aeAfLocked = false
            }
        }
    }

    func toggleAEAFLock(atNormalizedPoint p: CGPoint?) {
        sessionQueue.async { [weak self] in
            guard let self = self, let device = (self.session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
            do {
                try device.lockForConfiguration()
                let newLock = !self.aeAfLocked
                if newLock {
                    if let p = p, let layer = self.coordPreviewLayer {
                        let dp = layer.captureDevicePointConverted(fromLayerPoint: CGPoint(x: p.x * layer.bounds.width, y: p.y * layer.bounds.height))
                        if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = dp }
                        if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = dp }
                    }
                    if device.isFocusModeSupported(.locked) { device.focusMode = .locked }
                    if device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
                } else {
                    if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                    if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                }
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.aeAfLocked = newLock }
            } catch {}
        }
    }

    // MARK: - Manual & Auto parameters
    static let shutterOptions: [Double] = [
        1.0/8000.0, 1.0/6400.0, 1.0/5000.0, 1.0/4000.0, 1.0/3200.0, 1.0/2500.0, 1.0/2000.0,
        1.0/1600.0, 1.0/1250.0, 1.0/1000.0, 1.0/800.0, 1.0/640.0, 1.0/500.0, 1.0/400.0,
        1.0/320.0, 1.0/250.0, 1.0/200.0, 1.0/160.0, 1.0/125.0, 1.0/100.0, 1.0/80.0, 1.0/60.0,
        1.0/50.0, 1.0/40.0, 1.0/30.0, 1.0/25.0, 1.0/20.0, 1.0/15.0, 1.0/10.0, 1.0/8.0,
        1.0/6.0, 1.0/4.0, 1.0/3.0, 0.5, 1.0, 2.0
    ]

    static let isoOptions: [Double] = [25, 32, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200]

    static func formatShutter(_ seconds: Double) -> String {
        if seconds >= 1.0 {
            return seconds == floor(seconds) ? String(format: "%.0f″", seconds) : String(format: "%.1f″", seconds)
        }
        let denom = Int((1.0 / seconds).rounded())
        return "1/\(max(1, denom))"
    }

    func adjustEV(by delta: Double) {
        guard let settings = settings else { return }
        let next = max(-3.0, min(3.0, (settings.transientEV + delta) * 1.0))
        settings.transientEV = (next * 6).rounded() / 6
        sessionQueue.async { [weak self] in self?.applyExposureOnSessionQueue() }
    }

    func setEV(_ ev: Double) {
        guard let settings = settings else { return }
        settings.transientEV = max(-3.0, min(3.0, ev))
        sessionQueue.async { [weak self] in self?.applyExposureOnSessionQueue() }
    }

    func setManualShutter(_ seconds: Double) {
        guard let settings = settings else { return }
        var c = settings.config
        c.manualShutterSeconds = seconds
        settings.config = c
        applySettingsToCamera()
    }

    func stepManualShutter(direction: Int) {
        guard let settings = settings else { return }
        let opts = Self.shutterOptions.filter { $0 >= minShutter * 0.98 && $0 <= maxShutter * 1.02 }
        guard !opts.isEmpty else { return }
        let cur = settings.config.manualShutterSeconds
        let targetIdx: Int
        if direction > 0 {
            targetIdx = opts.firstIndex(where: { $0 > cur * 1.03 }) ?? (opts.count - 1)
        } else {
            targetIdx = opts.lastIndex(where: { $0 < cur * 0.97 }) ?? 0
        }
        setManualShutter(opts[max(0, min(opts.count - 1, targetIdx))])
        FeedbackEngine.shared.tick()
    }

    func setManualISO(_ iso: Double) {
        guard let settings = settings else { return }
        var c = settings.config
        c.manualISO = max(minISO, min(maxISO, iso))
        settings.config = c
        applySettingsToCamera()
    }

    func stepManualISO(direction: Int) {
        guard let settings = settings else { return }
        let opts = Self.isoOptions.filter { $0 >= minISO * 0.98 && $0 <= maxISO * 1.02 }
        guard !opts.isEmpty else { return }
        let cur = settings.config.manualISO
        let targetIdx: Int
        if direction > 0 {
            targetIdx = opts.firstIndex(where: { $0 > cur * 1.03 }) ?? (opts.count - 1)
        } else {
            targetIdx = opts.lastIndex(where: { $0 < cur * 0.97 }) ?? 0
        }
        setManualISO(opts[max(0, min(opts.count - 1, targetIdx))])
        FeedbackEngine.shared.tick()
    }

    func setKelvin(_ kelvin: Double) {
        guard let settings = settings else { return }
        var c = settings.config
        c.manualKelvin = max(2000, min(10000, kelvin.rounded()))
        settings.config = c
        applySettingsToCamera()
    }

    func stepKelvin(direction: Int) {
        guard let settings = settings else { return }
        let cur = settings.config.manualKelvin
        let next = max(2000, min(10000, cur + Double(direction) * 100))
        setKelvin(next)
        FeedbackEngine.shared.tick()
    }

    func setManualFocus(_ value: Double) {
        guard let settings = settings else { return }
        var c = settings.config
        c.manualFocus = max(0, min(1, value))
        settings.config = c
        applySettingsToCamera()
    }

    func stepManualFocus(by delta: Double) {
        guard let settings = settings else { return }
        let next = max(0, min(1, settings.config.manualFocus + delta))
        setManualFocus(next)
        FeedbackEngine.shared.tick()
    }

    func applySettingsToCamera() {
        sessionQueue.async { [weak self] in
            self?.applyExposureOnSessionQueue()
            self?.applyWBandFocusOnSessionQueue()
        }
    }

    private func applyExposureOnSessionQueue() {
        guard let settings = settings, let device = (session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
        do {
            try device.lockForConfiguration()
            let mode = settings.config.exposureMode
            let ev = Float(max(-3, min(3, settings.transientEV)))
            let fmt = device.activeFormat
            let minS = CMTimeGetSeconds(fmt.minExposureDuration)
            let maxS = min(CMTimeGetSeconds(fmt.maxExposureDuration), 2.0)
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            if mode == 0 && !aeAfLocked {
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    let biasRange = device.minExposureTargetBias...device.maxExposureTargetBias
                    let bias = max(Float(biasRange.lowerBound), min(Float(biasRange.upperBound), ev))
                    device.setExposureTargetBias(bias, completionHandler: nil)
                }
            } else if mode == 1 && device.isExposureModeSupported(.custom) {
                let s = max(minS, min(maxS, settings.config.manualShutterSeconds))
                let iso = Float(max(Double(fmt.minISO), min(Double(fmt.maxISO), settings.config.manualISO)))
                let dur = CMTimeMakeWithSeconds(s, preferredTimescale: 1_000_000)
                try device.setExposureModeCustom(duration: dur, iso: iso, completionHandler: nil)
                DispatchQueue.main.async { self.manualModeActiveMirror() }
            }
            device.unlockForConfiguration()
        } catch {
            DispatchQueue.main.async { self.alertMessage = "曝光参数设置失败：\(error.localizedDescription)" }
        }
    }

    private func manualModeActiveMirror() {}

    private func applyWBandFocusOnSessionQueue() {
        guard let settings = settings, let device = (session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
        do {
            try device.lockForConfiguration()
            // White balance: manual Kelvin in M or when WB override enabled, otherwise continuous auto
            if (settings.config.exposureMode == 1 || settings.config.wbManualOverride) && !aeAfLocked && device.isWhiteBalanceModeSupported(.locked) {
                let gains = Self.whiteBalanceGains(forKelvin: CGFloat(settings.config.manualKelvin), maxGain: device.maxWhiteBalanceGain)
                if device.isWhiteBalanceModeSupported(.locked) {
                    device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                }
            } else if !aeAfLocked && device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }

            // Focus
            if (settings.config.exposureMode == 1 || settings.config.focusManualOverride) && !aeAfLocked && device.isFocusModeSupported(.locked) {
                let lensPos = Float(max(0, min(1, settings.config.manualFocus)))
                device.setFocusModeLocked(lensPosition: lensPos, completionHandler: nil)
            } else if settings.config.exposureMode == 0 && !aeAfLocked && device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            device.unlockForConfiguration()
        } catch {}
    }

    static func whiteBalanceGains(forKelvin kelvin: CGFloat, maxGain: Float) -> AVCaptureDevice.WhiteBalanceGains {
        // Tanner Helland approximation of blackbody color (for a 100 brightness scale)
        let t = kelvin / 100.0
        var r: Double, g: Double, b: Double
        if t <= 66 {
            r = 255
            g = 99.4708025861 * log(t) - 161.1195681661
            b = t <= 19 ? 0 : (138.5177312231 * log(t - 10) - 305.0447927307)
        } else {
            r = 329.698727446 * pow(t - 60, -0.1332047592)
            g = 288.1221695283 * pow(t - 60, -0.0755148492)
            b = 255
        }
        r = max(1, min(255, r))
        g = max(1, min(255, g))
        b = max(1, min(255, b))

        // Gains inverse of light spectrum so neutral grey renders neutral
        var gr = Float(255.0 / r)
        var gg = Float(255.0 / g)
        var gb = Float(255.0 / b)
        let scale = max(max(gr, gg), gb)
        let targetMax = max(1.0, min(Float(maxGain) * 0.98, 4.0))
        let norm = targetMax / max(scale, 0.0001)
        gr *= norm; gg *= norm; gb *= norm
        return AVCaptureDevice.WhiteBalanceGains(redGain: gr, greenGain: gg, blueGain: gb)
    }

    private func publishDeviceCapabilities() {
        sessionQueue.async { [weak self] in
            guard let self = self, let device = (self.session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
            let fmt = device.activeFormat
            let rawOK = self.photoOutput.availableRawPhotoPixelFormatTypes.isEmpty == false
            let prOK = self.photoOutput.isAppleProRAWSupported
            let minIso = Double(fmt.minISO), maxIso = Double(fmt.maxISO)
            let minS = max(1.0/8000.0, CMTimeGetSeconds(fmt.minExposureDuration))
            let maxS = min(2.0, CMTimeGetSeconds(fmt.maxExposureDuration))
            let expBias = Double(device.exposureTargetBias)
            let isoVal = Double(device.iso)
            let shVal = CMTimeGetSeconds(device.exposureDuration)
            let focusVal = Double(device.lensPosition)
            DispatchQueue.main.async {
                self.minISO = minIso
                self.maxISO = maxIso
                self.minShutter = minS
                self.maxShutter = maxS
                self.rawSupported = rawOK
                self.proRawSupported = prOK
                self.liveEV = expBias
                if isoVal > 0 { self.liveISO = isoVal }
                if shVal > 0 { self.liveShutter = shVal }
                self.liveFocus = focusVal
            }
        }
    }

    // MARK: - RAW Mode toggle
    func setRawMode(_ mode: Int) {
        guard let settings = settings else { return }
        var c = settings.config
        c.rawMode = mode
        settings.config = c
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.reconfigureRawModeOnSessionQueue(mode: mode)
        }
    }

    private func reconfigureRawModeOnSessionQueue(mode: Int) {
        let targetProRaw = (mode == 2) && photoOutput.isAppleProRAWSupported
        let needPro = photoOutput.isAppleProRAWEnabled != targetProRaw
        if needPro {
            let wasRunning = session.isRunning
            if wasRunning { session.stopRunning() }
            session.beginConfiguration()
            photoOutput.isAppleProRAWEnabled = targetProRaw
            session.commitConfiguration()
            if wasRunning { session.startRunning() }
        }
        publishDeviceCapabilities()
    }

    // MARK: - Capture
    func capturePhoto(style: FilmStyle, intensity: Double, aspectOverride: String? = nil) {
        guard !isCapturing else { return }
        guard permissionStatus == .authorized else {
            checkPermissionAndConfigure()
            return
        }
        let settings = self.settings
        let recipe = makeRecipe(from: settings, style: style, intensity: intensity, aspectOverride: aspectOverride)
        let flashMode = currentFlashModeForCapture()

        isCapturing = true
        FeedbackEngine.shared.shutter(soundMode: settings?.config.soundMode ?? 1)

        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let jpegFormat: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.jpeg]
            let rawMode = settings?.config.rawMode ?? 0
            let rawTypes = self.photoOutput.availableRawPhotoPixelFormatTypes
            var rawType: OSType = 0

            if rawMode == 2 {
                rawType = rawTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) ?? 0
            } else if rawMode == 1 {
                rawType = rawTypes.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }) ?? (rawTypes.first ?? 0)
            }

            let ps: AVCapturePhotoSettings
            if rawType != 0 {
                ps = AVCapturePhotoSettings(rawPixelFormatType: rawType, processedFormat: jpegFormat)
            } else {
                ps = AVCapturePhotoSettings(format: jpegFormat)
            }
            ps.photoQualityPrioritization = .balanced
            ps.flashMode = self.flashSupported ? flashMode : .off

            if let conn = self.photoOutput.connection(with: .video), conn.isVideoRotationAngleSupported(self.currentAngle) {
                conn.videoRotationAngle = self.currentAngle
            }

            let job = CaptureJob { [weak self] jpg, raw, errMsg in
                guard let self = self else { return }
                self.removeDelegate(for: ps.uniqueID)
                DispatchQueue.main.async {
                    self.isCapturing = false
                    if let errMsg = errMsg, jpg == nil {
                        self.alertMessage = "拍摄失败：\(errMsg)"
                        return
                    }
                    guard let jpgData = jpg else {
                        self.alertMessage = "没有获取到照片数据"
                        return
                    }
                    PhotoLibraryStore.shared.ingest(
                        jpegData: jpgData,
                        rawData: raw,
                        recipe: recipe,
                        autoSavePhotos: settings?.config.autoSaveToPhotos ?? true
                    ) { record in
                        if let record = record, let onCaptured = self.onCaptureCompleted {
                            onCaptured(record)
                        }
                    }
                }
            }

            self.addDelegate(job, for: ps.uniqueID)
            self.photoOutput.capturePhoto(with: ps, delegate: job)
        }
    }

    var onCaptureCompleted: ((PhotoRecord) -> Void)?

    private func makeRecipe(from settings: SettingsStore?, style: FilmStyle, intensity: Double, aspectOverride: String?) -> EditRecipe {
        var r = EditRecipe()
        r.styleID = style.id
        r.intensity = settings?.config.naturalColor == true ? 0.0 : intensity
        r.grainAmount = Double(style.grain)
        r.vignetteAmount = Double(style.vignette)
        r.aspect = aspectOverride ?? settings?.config.presetAspect ?? "3:4"
        return r
    }

    private func currentFlashModeForCapture() -> AVCaptureDevice.FlashMode {
        let mode = settings?.config.flashMode ?? 0
        switch mode {
        case 1: return .on
        case 2: return .auto
        default: return .off
        }
    }

    private func addDelegate(_ job: CaptureJob, for id: Int64) {
        delegateLock.lock()
        captureDelegates[id] = job
        delegateLock.unlock()
    }

    private func removeDelegate(for id: Int64) {
        delegateLock.lock()
        captureDelegates.removeValue(forKey: id)
        delegateLock.unlock()
    }

    // MARK: - AVCapturePhotoCaptureDelegate (forwarded per-job)
    private final class CaptureJob: NSObject, AVCapturePhotoCaptureDelegate {
        private var jpegData: Data?
        private var rawData: Data?
        private var errorMessage: String?
        private var finished = false
        private let lock = NSLock()
        private let completion: (Data?, Data?, String?) -> Void

        init(completion: @escaping (Data?, Data?, String?) -> Void) {
            self.completion = completion
        }

        func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
            lock.lock()
            defer { lock.unlock() }
            if let error = error {
                errorMessage = error.localizedDescription
                return
            }
            if photo.isRawPhoto {
                rawData = photo.fileDataRepresentation()
            } else {
                jpegData = photo.fileDataRepresentation()
            }
        }

        func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
            lock.lock()
            defer { lock.unlock() }
            guard !finished else { return }
            finished = true
            if let error = error { errorMessage = error.localizedDescription }
            completion(jpegData, rawData, errorMessage)
        }
    }

}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameHandler?(pixelBuffer)

        let now = CFAbsoluteTimeGetCurrent()
        if now - lastHistogramTime >= 0.22 {
            lastHistogramTime = now
            computeHistogram(pixelBuffer)
        }
        if now - lastTelemetryTime >= 0.35 {
            lastTelemetryTime = now
            sessionQueue.async { [weak self] in
                self?.sampleDeviceTelemetry()
            }
        }
    }

    private func sampleDeviceTelemetry() {
        guard let device = (session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
        let iso = Double(device.iso)
        let sh = CMTimeGetSeconds(device.exposureDuration)
        let bias = Double(device.exposureTargetBias)
        let focus = Double(device.lensPosition)
        let fmt = device.activeFormat
        let minI = Double(fmt.minISO), maxI = Double(fmt.maxISO)
        let minS = max(1.0/8000.0, CMTimeGetSeconds(fmt.minExposureDuration))
        let maxS = min(2.0, CMTimeGetSeconds(fmt.maxExposureDuration))
        // Approximate Kelvin from RGB gains: higher B/R ratio -> cooler light
        let gains = device.deviceWhiteBalanceGains
        let ratio = Double(gains.blueGain) / max(0.01, Double(gains.redGain))
        let approxK = 9000 / max(0.65, min(2.5, ratio)) * 0.85
        let k = max(2200, min(9500, approxK.rounded() / 100 * 100))

        DispatchQueue.main.async {
            if self.settings?.config.exposureMode == 0 {
                self.liveISO = iso
                self.liveShutter = sh
            }
            self.liveEV = bias
            self.liveFocus = focus
            self.liveKelvin = k
            self.minISO = minI; self.maxISO = maxI
            self.minShutter = minS; self.maxShutter = maxS
        }
    }

    private func computeHistogram(_ pb: CVPixelBuffer) {
        guard CVPixelBufferLockBaseAddress(pb, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let width = CVPixelBufferGetWidth(pb)
        let height = CVPixelBufferGetHeight(pb)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        guard width > 0, height > 0 else { return }

        var binsL = [Int](repeating: 0, count: 64)
        var binsR = [Int](repeating: 0, count: 64)
        var binsG = [Int](repeating: 0, count: 64)
        var binsB = [Int](repeating: 0, count: 64)
        let stepX = max(4, width / 240)
        let stepY = max(4, height / 180)
        var count = 0.0
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        var y = 0
        while y < height {
            let row = ptr + y * bytesPerRow
            var x = 0
            while x < width {
                let off = x * 4 // BGRA
                let b = Int(row[off])
                let g = Int(row[off + 1])
                let r = Int(row[off + 2])
                let luma = (54 * r + 183 * g + 19 * b) >> 8
                binsL[min(63, luma >> 2)] += 1
                binsR[min(63, r >> 2)] += 1
                binsG[min(63, g >> 2)] += 1
                binsB[min(63, b >> 2)] += 1
                count += 1
                x += stepX
            }
            y += stepY
        }
        guard count > 0 else { return }
        let lumaN = binsL.map { Double($0) / count * 8.0 }
        let rN = binsR.map { Double($0) / count * 8.0 }
        let gN = binsG.map { Double($0) / count * 8.0 }
        let bN = binsB.map { Double($0) / count * 8.0 }
        let peak = max(1.0, (lumaN.max() ?? 1))
        let lNorm = lumaN.map { min(1.0, $0 / peak) }
        let rMax = max(0.2, rN.max() ?? 1), gMax = max(0.2, gN.max() ?? 1), bMax = max(0.2, bN.max() ?? 1)
        let rn = rN.map { min(1.0, $0 / rMax) }
        let gn = gN.map { min(1.0, $0 / gMax) }
        let bn = bN.map { min(1.0, $0 / bMax) }

        DispatchQueue.main.async {
            self.histLuma = lNorm
            self.histR = rn
            self.histG = gn
            self.histB = bn
        }
    }
}
