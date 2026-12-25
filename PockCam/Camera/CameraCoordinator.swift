import Foundation
import SwiftUI
import UIKit
import Photos
import AVKit

final class CameraCoordinator: ObservableObject {
    let engine = CameraEngine.shared
    let settings: SettingsStore
    let colorways: ColorwayStore

    @Published var toast: String?
    @Published var reviewRecord: PhotoRecord?
    @Published var showStyleOverlay = false
    @Published var showControlPanel = false
    @Published var activeFocusPoint: CGPoint?
    @Published var showFocusReticle = false
    @Published var activeQuickParam: Int = 1 // currently selected parameter for slider
    var isLandscapeUI: Bool = false

    private var toastWork: DispatchWorkItem?
    private var reviewWork: DispatchWorkItem?
    private var styleOverlayWork: DispatchWorkItem?
    private var focusReticleWork: DispatchWorkItem?
    private var lastManualSwitchHint = Date.distantPast

    init(settings: SettingsStore, colorways: ColorwayStore) {
        self.settings = settings
        self.colorways = colorways

        engine.onCaptureCompleted = { [weak self] record in
            guard let self = self else { return }
            self.showReview(record)
        }
    }

    func bootstrap() {
        settings.prepareForLaunch()
        FeedbackEngine.shared.configure(soundMode: settings.config.soundMode, hapticsEnabled: settings.config.hapticsEnabled)
        MotionService.shared.dynamicLightingEnabled = settings.config.dynamicLighting
        MotionService.shared.start()
        engine.attach(settings: settings)

        NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.engine.updateOrientationFromDevice()
        }

        AVKitImportBridge.configureCaptureSoundDisabled(settings.config.soundMode == 1)
    }

    func refreshFeedback() {
        FeedbackEngine.shared.configure(soundMode: settings.config.soundMode, hapticsEnabled: settings.config.hapticsEnabled)
        MotionService.shared.dynamicLightingEnabled = settings.config.dynamicLighting
        AVKitImportBridge.configureCaptureSoundDisabled(settings.config.soundMode == 1)
    }

    func showToast(_ message: String) {
        toast = message
        toastWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
            }
        }
        toastWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.3, execute: item)
    }

    // MARK: - Shutter & Review
    func triggerShutter() {
        // If review is showing, dismiss and shoot immediately
        reviewRecord = nil
        reviewWork?.cancel()

        guard engine.permissionStatus == .authorized else {
            engine.checkPermissionAndConfigure()
            showToast("请在弹窗中允许使用相机")
            return
        }
        let style = StyleLibrary.shared.style(for: settings.config.selectedStyleID)
        engine.capturePhoto(style: style,
                            intensity: settings.config.styleIntensity,
                            aspectOverride: effectiveAspectString())
    }

    func effectiveAspectString() -> String {
        let p = settings.config.presetAspect
        if p == "auto" {
            return isLandscapeUI ? "4:3" : "3:4"
        }
        return p
    }

    private func showReview(_ record: PhotoRecord) {
        let dur = settings.config.reviewDuration
        guard dur > 0 else {
            reviewRecord = nil
            return
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
            reviewRecord = record
        }
        reviewWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async {
                withAnimation(.easeIn(duration: 0.2)) {
                    if self?.reviewRecord?.id == record.id {
                        self?.reviewRecord = nil
                    }
                }
            }
        }
        reviewWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + dur + 0.8, execute: item)
    }

    func dismissReview() {
        reviewWork?.cancel()
        withAnimation { reviewRecord = nil }
    }

    func toggleFlashAutoCycle() {
        engine.cycleFlashMode()
    }

    // MARK: - Wheel assignments
    func stepWheel(_ assignment: Int, direction: Int) {
        guard direction != 0 else { return }
        let dir = direction > 0 ? 1 : -1
        switch assignment {
        case 0:
            stepStyle(direction: dir)
        case 1:
            engine.adjustEV(by: Double(dir) * (1.0 / 6.0))
            FeedbackEngine.shared.tick()
        case 2:
            ensureManualMode()
            engine.stepManualShutter(direction: dir)
        case 3:
            ensureManualMode()
            engine.stepManualISO(direction: dir)
        case 4:
            var c = settings.config
            c.wbManualOverride = true
            settings.config = c
            engine.stepKelvin(direction: dir)
        case 5:
            var c = settings.config
            c.focusManualOverride = true
            settings.config = c
            engine.stepManualFocus(by: Double(dir) * 0.022)
        case 6:
            let factor = dir > 0 ? 1.10 : (1.0 / 1.10)
            engine.setZoom(engine.currentZoom * factor)
            FeedbackEngine.shared.tick()
        default:
            break
        }
    }

    func ensureManualMode() {
        if settings.config.exposureMode != 1 {
            settings.setExposureMode(1)
            engine.applySettingsToCamera()
            if Date().timeIntervalSince(lastManualSwitchHint) > 6 {
                lastManualSwitchHint = Date()
                showToast("已切至 M 档，手动曝光参数生效")
            }
        }
    }

    func stepStyle(direction: Int) {
        let styles = StyleLibrary.shared.allStyles
        guard !styles.isEmpty else { return }
        let cur = settings.config.selectedStyleID
        let idx = styles.firstIndex(where: { $0.id == cur }) ?? 0
        let nextIdx = (idx + direction % styles.count + styles.count) % styles.count
        var c = settings.config
        c.selectedStyleID = styles[nextIdx].id
        settings.config = c
        FeedbackEngine.shared.tick()
        showStyleOverlayBriefly()
    }

    func selectStyle(_ style: FilmStyle) {
        var c = settings.config
        c.selectedStyleID = style.id
        settings.config = c
        FeedbackEngine.shared.lightTap()
        showStyleOverlayBriefly(duration: 1.4)
    }

    func showStyleOverlayBriefly(duration: Double = 1.8) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            showStyleOverlay = true
        }
        styleOverlayWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.25)) { self?.showStyleOverlay = false }
            }
        }
        styleOverlayWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    func valueText(for assignment: Int) -> String {
        let cfg = settings.config
        switch assignment {
        case 0:
            return "LUT · " + StyleLibrary.shared.style(for: cfg.selectedStyleID).name
        case 1:
            let ev = settings.transientEV
            return String(format: "EV %@%.1f", ev >= 0 ? "+" : "", ev)
        case 2:
            let s = cfg.exposureMode == 1 ? cfg.manualShutterSeconds : engine.liveShutter
            return "快门 " + CameraEngine.formatShutter(s)
        case 3:
            let iso = cfg.exposureMode == 1 ? cfg.manualISO : engine.liveISO
            return "ISO \(Int(iso))"
        case 4:
            let k = cfg.exposureMode == 1 || cfg.wbManualOverride ? cfg.manualKelvin : engine.liveKelvin
            return String(format: "%.0fK", k)
        case 5:
            let f = cfg.exposureMode == 1 || cfg.focusManualOverride ? cfg.manualFocus : engine.liveFocus
            return f < 0.04 ? "对焦 ∞" : String(format: "对焦 %.2f", f)
        case 6:
            return String(format: "变焦 %.1f×", engine.currentZoom)
        default:
            return ""
        }
    }

    func shortTag(for assignment: Int) -> String {
        switch assignment {
        case 0: return "LUT"
        case 1: return "EV"
        case 2: return "S"
        case 3: return "ISO"
        case 4: return "K"
        case 5: return "MF"
        case 6: return "ZOOM"
        default: return ""
        }
    }

    func iconForAssignment(_ assignment: Int) -> String {
        switch assignment {
        case 0: return "hexagon.fill"
        case 1: return "sun.max.fill"
        case 2: return "timer"
        case 3: return "circle.grid.3x3.fill"
        case 4: return "thermometer.medium"
        case 5: return "viewfinder"
        case 6: return "plus.magnifyingglass"
        default: return "slider.horizontal.3"
        }
    }

    // MARK: - Viewfinder gestures
    func handleTapOnViewfinder(_ normalized: CGPoint) {
        if engine.aeAfLocked {
            engine.toggleAEAFLock(atNormalizedPoint: nil)
            showToast("已解除 AE/AF 锁定")
            return
        }
        engine.focusAndExpose(atNormalizedPoint: normalized)
        activeFocusPoint = normalized
        withAnimation(.spring(response: 0.3, dampingFraction: 0.65)) {
            showFocusReticle = true
        }
        FeedbackEngine.shared.lightTap()
        focusReticleWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.4)) { self?.showFocusReticle = false }
            }
        }
        focusReticleWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: item)
    }

    func handleLongPressOnViewfinder(_ normalized: CGPoint) {
        engine.toggleAEAFLock(atNormalizedPoint: normalized)
        FeedbackEngine.shared.lockFocus()
        activeFocusPoint = normalized
        showFocusReticle = true
        showToast("AE/AF 已锁定 · 再点取景器解锁")
    }

    func toggleGridViaTwoFingerTap() {
        guard settings.config.twoFingerTapGrid else { return }
        var c = settings.config
        c.gridMode = c.gridMode == 0 ? 1 : 0
        settings.config = c
        FeedbackEngine.shared.click()
        showToast(c.gridMode == 0 ? "网格已关闭" : "网格已开启")
    }

    func cycleAspect() {
        let list = ["auto", "3:4", "1:1", "16:9", "native"]
        let cur = settings.config.presetAspect
        let next = list[((list.firstIndex(of: cur) ?? 0) + 1) % list.count]
        var c = settings.config
        c.presetAspect = next
        settings.config = c
        FeedbackEngine.shared.lightTap()
        let names = ["auto": "跟随机身", "3:4": "3:4", "1:1": "1:1", "16:9": "16:9", "native": "传感器原生"]
        showToast("画幅 " + (names[next] ?? next))
    }

    func handleURL(_ url: URL) {
        guard url.scheme == "pockcam" else { return }
        let host = url.host ?? ""
        if host == "snap" || url.absoluteString.contains("pockcam://snap") {
            if engine.isRunning && engine.permissionStatus == .authorized {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.triggerShutter()
                }
            } else {
                // Session warming up; retry shortly
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    self?.triggerShutter()
                }
            }
        } else if host == "skin" {
            if colorways.importCode(url.absoluteString) {
                FeedbackEngine.shared.lockFocus()
                showToast("配色方案已应用！")
            } else {
                showToast("配色代码无效")
            }
        }
    }
}

// Best-effort runtime bridge to suppress system hardware-capture sound when custom shutter sound is used.
// Uses ObjC runtime lookup so it never causes a compile error on SDKs without the selector.
enum AVKitImportBridge {
    static func configureCaptureSoundDisabled(_ disabled: Bool) {
        guard let cls = NSClassFromString("AVCaptureEventInteraction") as? NSObject.Type else { return }
        let sel = NSSelectorFromString("setDefaultCaptureSoundDisabled:")
        if cls.responds(to: sel) {
            _ = cls.perform(sel, with: NSNumber(value: disabled))
        }
    }
}
