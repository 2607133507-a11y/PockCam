import Foundation
import SwiftUI

struct CameraSettings: Codable {
    var gridMode: Int = 1             // 0 off, 1 3x3, 2 4x4, 3 6x4
    var twoFingerTapGrid: Bool = true
    var showLevel: Bool = false
    var showHistogram: Bool = true
    var histogramRGB: Bool = false
    var peakingEnabled: Bool = false
    var peakingColorIndex: Int = 0
    var zebraEnabled: Bool = false
    var zebraThreshold: Double = 0.95
    var autoSaveToPhotos: Bool = true
    var rawMode: Int = 0              // 0 JPG, 1 RAW+JPG, 2 ProRAW+JPG
    var naturalColor: Bool = false
    var reviewDuration: Double = 1.5  // 0 = off
    var keepScreenAwake: Bool = true
    var hardwareShutter: Bool = true
    var soundMode: Int = 1            // 0 follow silent switch, 1 always, 2 mute
    var hapticsEnabled: Bool = true
    var dynamicLighting: Bool = true
    var preserveSettings: Bool = true
    var topWheelAssignment: Int = 0   // 0 style,1 EV,2 shutter,3 ISO,4 WB,5 focus,6 zoom
    var rightWheelAssignment: Int = 1 // default EV
    var shutterRingAssignment: Int = 1
    var exposureMode: Int = 0         // 0 A, 1 M, 2 S, 3 P
    var presetAspect: String = "auto"
    var flashMode: Int = 0            // 0 off, 1 on, 2 auto
    var selectedStyleID: String = "standard"
    var styleIntensity: Double = 1.0
    var zoomFactor: Double = 1.0
    var manualShutterSeconds: Double = 1.0 / 125.0
    var manualISO: Double = 100.0
    var manualKelvin: Double = 5600.0
    var manualFocus: Double = 0.5
    var wbManualOverride: Bool = false
    var focusManualOverride: Bool = false

    // Not persisted live state
    enum CodingKeys: String, CodingKey {
        case gridMode, twoFingerTapGrid, showLevel, showHistogram, histogramRGB
        case peakingEnabled, peakingColorIndex, zebraEnabled, zebraThreshold
        case autoSaveToPhotos, rawMode, naturalColor, reviewDuration, keepScreenAwake
        case hardwareShutter, soundMode, hapticsEnabled, dynamicLighting, preserveSettings
        case topWheelAssignment, rightWheelAssignment, shutterRingAssignment, exposureMode
        case presetAspect, flashMode, selectedStyleID, styleIntensity, zoomFactor
        case manualShutterSeconds, manualISO, manualKelvin, manualFocus
        case wbManualOverride, focusManualOverride
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gridMode = try c.decodeIfPresent(Int.self, forKey: .gridMode) ?? 1
        twoFingerTapGrid = try c.decodeIfPresent(Bool.self, forKey: .twoFingerTapGrid) ?? true
        showLevel = try c.decodeIfPresent(Bool.self, forKey: .showLevel) ?? false
        showHistogram = try c.decodeIfPresent(Bool.self, forKey: .showHistogram) ?? true
        histogramRGB = try c.decodeIfPresent(Bool.self, forKey: .histogramRGB) ?? false
        peakingEnabled = try c.decodeIfPresent(Bool.self, forKey: .peakingEnabled) ?? false
        peakingColorIndex = try c.decodeIfPresent(Int.self, forKey: .peakingColorIndex) ?? 0
        zebraEnabled = try c.decodeIfPresent(Bool.self, forKey: .zebraEnabled) ?? false
        zebraThreshold = try c.decodeIfPresent(Double.self, forKey: .zebraThreshold) ?? 0.95
        autoSaveToPhotos = try c.decodeIfPresent(Bool.self, forKey: .autoSaveToPhotos) ?? true
        rawMode = try c.decodeIfPresent(Int.self, forKey: .rawMode) ?? 0
        naturalColor = try c.decodeIfPresent(Bool.self, forKey: .naturalColor) ?? false
        reviewDuration = try c.decodeIfPresent(Double.self, forKey: .reviewDuration) ?? 1.5
        keepScreenAwake = try c.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? true
        hardwareShutter = try c.decodeIfPresent(Bool.self, forKey: .hardwareShutter) ?? true
        soundMode = try c.decodeIfPresent(Int.self, forKey: .soundMode) ?? 1
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        dynamicLighting = try c.decodeIfPresent(Bool.self, forKey: .dynamicLighting) ?? true
        preserveSettings = try c.decodeIfPresent(Bool.self, forKey: .preserveSettings) ?? true
        topWheelAssignment = try c.decodeIfPresent(Int.self, forKey: .topWheelAssignment) ?? 0
        rightWheelAssignment = try c.decodeIfPresent(Int.self, forKey: .rightWheelAssignment) ?? 1
        shutterRingAssignment = try c.decodeIfPresent(Int.self, forKey: .shutterRingAssignment) ?? 1
        exposureMode = try c.decodeIfPresent(Int.self, forKey: .exposureMode) ?? 0
        presetAspect = try c.decodeIfPresent(String.self, forKey: .presetAspect) ?? "auto"
        flashMode = try c.decodeIfPresent(Int.self, forKey: .flashMode) ?? 0
        selectedStyleID = try c.decodeIfPresent(String.self, forKey: .selectedStyleID) ?? "standard"
        styleIntensity = try c.decodeIfPresent(Double.self, forKey: .styleIntensity) ?? 1.0
        zoomFactor = try c.decodeIfPresent(Double.self, forKey: .zoomFactor) ?? 1.0
        manualShutterSeconds = try c.decodeIfPresent(Double.self, forKey: .manualShutterSeconds) ?? (1.0 / 125.0)
        manualISO = try c.decodeIfPresent(Double.self, forKey: .manualISO) ?? 100.0
        manualKelvin = try c.decodeIfPresent(Double.self, forKey: .manualKelvin) ?? 5600.0
        manualFocus = try c.decodeIfPresent(Double.self, forKey: .manualFocus) ?? 0.5
        wbManualOverride = try c.decodeIfPresent(Bool.self, forKey: .wbManualOverride) ?? false
        focusManualOverride = try c.decodeIfPresent(Bool.self, forKey: .focusManualOverride) ?? false
    }
}

final class SettingsStore: ObservableObject {
    @Published var config: CameraSettings {
        didSet {
            save()
        }
    }

    @Published var transientEV: Double = 0.0       // live exposure compensation
    @Published var manualModeActive: Bool = false  // mirrors exposureMode != 0
    @Published var styleIntensitySession: Double = 1.0

    private let key = "pockcam.settings.v1"

    init() {
        let d = UserDefaults.standard
        var loaded = CameraSettings()
        if let data = d.data(forKey: key), let decoded = try? JSONDecoder().decode(CameraSettings.self, from: data) {
            loaded = decoded
        }
        self.config = loaded
        self.styleIntensitySession = loaded.styleIntensity
    }

    private func save() {
        if !config.preserveSettings {
            // Preserve general settings; reset only shooting parameters when preserve is off on next launch.
        }
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
        UIApplication.shared.isIdleTimerDisabled = config.keepScreenAwake
    }

    func prepareForLaunch() {
        UIApplication.shared.isIdleTimerDisabled = config.keepScreenAwake
        if !config.preserveSettings {
            var c = config
            c.zoomFactor = 1.0
            c.exposureMode = 0
            c.flashMode = 0
            c.presetAspect = "auto"
            c.styleIntensity = 1.0
            config = c
        }
        styleIntensitySession = config.styleIntensity
        manualModeActive = config.exposureMode != 0
    }

    func setExposureMode(_ mode: Int) {
        var c = config
        c.exposureMode = mode
        manualModeActive = (mode != 0)
        config = c
    }

    func toggleAutoManual() {
        setExposureMode(config.exposureMode == 0 ? 1 : 0)
    }

    var modeLetter: String {
        switch config.exposureMode {
        case 1: return "M"
        case 2: return "S"
        case 3: return "P"
        default: return "A"
        }
    }

    static let assignmentTitles = ["滤镜风格", "曝光补偿", "快门速度", "ISO 感光度", "色温白平衡", "手动对焦", "光学变焦"]
    static let assignmentIcons = ["hexagon.fill", "sun.max.fill", "timer", "square.grid.3x3.fill", "thermometer.medium", "viewfinder", "plus.magnifyingglass"]
}
