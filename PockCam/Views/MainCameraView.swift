import SwiftUI
import AVKit
import UIKit

enum AppSheet: Identifiable {    case customize
    case gallery
    case settings
    case styles
    case photoLab(UUID)

    var id: String {
        switch self {
        case .customize: return "customize"
        case .gallery: return "gallery"
        case .settings: return "settings"
        case .styles: return "styles"
        case .photoLab(let id): return "photolab_\(id.uuidString)"
        }
    }
}

private struct HardwareCaptureModifier: ViewModifier {
    var isEnabled: Bool
    var defaultSoundDisabled: Bool
    var onCapture: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.onCameraCaptureEvent(isEnabled: isEnabled, defaultSoundDisabled: defaultSoundDisabled) { event in
                if event.phase == .began { onCapture() }
            }
        } else {
            content.onCameraCaptureEvent(isEnabled: isEnabled) { event in
                if event.phase == .began { onCapture() }
            }
        }
    }
}

struct MainCameraView: View {
    @ObservedObject var coordinator: CameraCoordinator
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var colorways: ColorwayStore
    @ObservedObject private var engine = CameraEngine.shared
    @ObservedObject private var motion = MotionService.shared
    @Environment(\.scenePhase) private var scenePhase

    var openSheet: (AppSheet) -> Void

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Color.black.ignoresSafeArea()

                BodySurface(
                    color: colorways.current.body,
                    lightX: motion.lightX,
                    lightY: motion.lightY,
                    dynamicLight: settings.config.dynamicLighting,
                    cornerRadius: landscape ? 34 : 48
                )
                .ignoresSafeArea()

                if landscape {
                    landscapeBody(geo: geo)
                } else {
                    portraitBody(geo: geo)
                }

                // Floating panels above the body
                if coordinator.showControlPanel {
                    ProControlPanel(coordinator: coordinator, close: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            coordinator.showControlPanel = false
                        }
                    })
                    .padding(.horizontal, landscape ? 140 : 18)
                    .padding(.top, landscape ? 20 : 210)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .zIndex(30)
                }
            }
            .onAppear {
                coordinator.isLandscapeUI = landscape
            }
            .onChange(of: landscape) { newValue in
                coordinator.isLandscapeUI = newValue
            }
        }
        .statusBarHidden(true)
        .onAppear {
            if coordinator.engine.isReady || coordinator.engine.permissionStatus == .authorized {
                engine.start()
            } else {
                engine.checkPermissionAndConfigure()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                engine.start()
                MotionService.shared.start()
            } else if phase == .background {
                engine.stop()
            }
        }
        .modifier(HardwareCaptureModifier(
            isEnabled: settings.config.hardwareShutter && !coordinator.showControlPanel,
            defaultSoundDisabled: settings.config.soundMode != 0,
            onCapture: { coordinator.triggerShutter() }
        ))
    }

    // MARK: - Portrait layout
    private func portraitBody(geo: GeometryProxy) -> some View {
        let topPad = max(10, geo.safeAreaInsets.top - 8)
        let sidePad: CGFloat = 16

        return VStack(spacing: 8) {
            // Top: left buttons, center knurled style/param dial, right flash switch
            ZStack(alignment: .top) {
                HStack(alignment: .top) {
                    VStack(spacing: 11) {
                        RaisedCircleButton(
                            diameter: 56,
                            fill: colorways.current.buttons,
                            systemIcon: "slider.horizontal.3",
                            letter: nil,
                            iconColor: coordinator.showControlPanel ? Color(hex: "#FFD64A") : Color.white.opacity(0.92),
                            glowColor: coordinator.showControlPanel ? Color.yellow.opacity(0.6) : .clear
                        ) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                coordinator.showControlPanel.toggle()
                                coordinator.showStyleOverlay = false
                            }
                        }

                        RaisedCircleButton(
                            diameter: 56,
                            fill: colorways.current.buttons,
                            systemIcon: nil,
                            letter: modeDisplayLetter,
                            iconColor: settings.config.exposureMode == 0 ? Color.white.opacity(0.95) : Color(hex: "#FFD64A")
                        ) {
                            settings.toggleAutoManual()
                            engine.applySettingsToCamera()
                            coordinator.showToast(settings.config.exposureMode == 0 ? "A 档 · 自动曝光（可设 EV 补偿）" : "M 档 · 手动曝光（拨轮调快门与 ISO）")
                        }
                    }

                    Spacer()

                    VStack(spacing: 8) {
                        FlashSwitchView(
                            width: 58,
                            height: 128,
                            knobColor: RGBAColor(hex: "#1E1F22"),
                            accentColor: colorways.current.flash,
                            flashMode: settings.config.flashMode,
                            horizontal: false
                        ) { newMode in
                            engine.setFlashMode(newMode)
                            if newMode == 1 && !engine.flashSupported { coordinator.showToast("当前镜头不支持闪光灯") }
                        }
                    }
                }
                .padding(.horizontal, sidePad)

                // Top knurled dial centered
                KnurledTopDial(
                    color: colorways.current.dial,
                    lightX: motion.lightX,
                    lightY: motion.lightY,
                    dynamicLight: settings.config.dynamicLighting,
                    onStep: { dir in
                        coordinator.stepWheel(settings.config.topWheelAssignment, direction: dir)
                    },
                    onTapLabel: {
                        // Tapping dial label opens assignment/parameter shortcut
                        if settings.config.topWheelAssignment == 0 {
                            openSheet(.styles)
                        } else {
                            openWheelAssignmentChooser()
                        }
                    },
                    readoutText: coordinator.valueText(for: settings.config.topWheelAssignment)
                )
                .offset(y: 0)
            }
            .frame(height: 164)
            .padding(.top, topPad)

            // Viewfinder area
            GeometryReader { vfGeo in
                let ratio = aspectRatioValue
                let fit = fittedSize(in: vfGeo.size, aspect: ratio)
                ZStack {
                    viewfinderContent(size: fit)
                        .frame(width: fit.width, height: fit.height)
                        .position(x: vfGeo.size.width / 2, y: vfGeo.size.height / 2)
                        .onAppear { engine.updatePreviewFrame(size: fit) }
                        .onChange(of: fit) { newSize in engine.updatePreviewFrame(size: newSize) }
                }
                .frame(width: vfGeo.size.width, height: vfGeo.size.height)
            }
            .padding(.horizontal, sidePad - 4)
            .layoutPriority(1)

            // Bottom control deck
            HStack(alignment: .center, spacing: 0) {
                // Left: square zoom window + chrome flip ball
                VStack(spacing: 11) {
                    ZoomSquareButton(
                        size: 64,
                        fill: colorways.current.buttons,
                        currentZoom: engine.currentZoom,
                        steps: engine.availableZoomSteps
                    ) {
                        engine.cycleZoomStep(direction: 1)
                    }
                    ChromeSphereButton {
                        let wasFront = engine.isFrontCamera
                        engine.switchCamera()
                        coordinator.showToast(wasFront ? "切换至后置镜头" : "切换至前置镜头")
                    }
                    .frame(width: 44, height: 44)
                }
                .frame(width: 78)

                Spacer(minLength: 4)

                // Center: big crosshair shutter with rotatable ring
                VStack(spacing: 4) {
                    ShutterButtonView(
                        size: 118,
                        outerColor: colorways.current.shutter,
                        accentColor: colorways.current.top,
                        onCapture: {
                            coordinator.triggerShutter()
                        },
                        onRingStep: { dir in
                            coordinator.stepWheel(settings.config.shutterRingAssignment, direction: dir)
                        }
                    )

                    Text(coordinator.valueText(for: settings.config.shutterRingAssignment))
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(Color.white.opacity(0.66))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                // Right: vertical knurled wheel + assignment tag
                VStack(spacing: 6) {
                    VerticalKnurledWheel(
                        color: colorways.current.dial,
                        valueText: coordinator.valueText(for: settings.config.rightWheelAssignment),
                        onStep: { dir in
                            coordinator.stepWheel(settings.config.rightWheelAssignment, direction: dir)
                        },
                        onTap: {
                            cycleRightWheelAssignment()
                        }
                    )
                    .frame(width: 50, height: 122)

                    Text(coordinator.shortTag(for: settings.config.rightWheelAssignment))
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundColor(Color.white.opacity(0.62))
                }
                .frame(width: 78)
            }
            .padding(.horizontal, sidePad)
            .frame(height: 150)

            // Bottom discreet utility pills (Gallery / LUT / Customize / Settings)
            utilityBar(landscape: false)
                .padding(.bottom, max(6, geo.safeAreaInsets.bottom - 6))
        }
        .padding(.bottom, max(6, geo.safeAreaInsets.bottom * 0.25))
    }

    // MARK: - Landscape layout
    private func landscapeBody(geo: GeometryProxy) -> some View {
        let sideInset = max(18, geo.safeAreaInsets.leading + 6)
        return VStack(spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                // Left rail: sliders & A/M + square zoom & chrome ball
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        RaisedCircleButton(
                            diameter: 48, fill: colorways.current.buttons,
                            systemIcon: "slider.horizontal.3", letter: nil,
                            iconColor: coordinator.showControlPanel ? Color(hex: "#FFD64A") : .white.opacity(0.92)
                        ) {
                            withAnimation(.spring(response: 0.3)) { coordinator.showControlPanel.toggle() }
                        }
                        RaisedCircleButton(
                            diameter: 48, fill: colorways.current.buttons,
                            systemIcon: nil, letter: modeDisplayLetter,
                            iconColor: settings.config.exposureMode == 0 ? .white.opacity(0.95) : Color(hex: "#FFD64A")
                        ) {
                            settings.toggleAutoManual()
                            engine.applySettingsToCamera()
                            coordinator.showToast(settings.config.exposureMode == 0 ? "A 档 · 自动曝光" : "M 档 · 手动曝光")
                        }
                    }
                    HStack(spacing: 10) {
                        ZoomSquareButton(size: 52, fill: colorways.current.buttons, currentZoom: engine.currentZoom, steps: engine.availableZoomSteps) {
                            engine.cycleZoomStep(direction: 1)
                        }
                        ChromeSphereButton { engine.switchCamera() }
                            .frame(width: 38, height: 38)
                    }
                }
                .frame(width: 112)

                // Center: mini top dial + viewfinder + micro utility pills
                VStack(spacing: 3) {
                    HStack(spacing: 14) {
                        KnurledTopDial(
                            color: colorways.current.dial,
                            lightX: motion.lightX,
                            lightY: motion.lightY,
                            dynamicLight: settings.config.dynamicLighting,
                            onStep: { dir in coordinator.stepWheel(settings.config.topWheelAssignment, direction: dir) },
                            onTapLabel: {
                                if settings.config.topWheelAssignment == 0 { openSheet(.styles) } else { openWheelAssignmentChooser() }
                            },
                            readoutText: coordinator.valueText(for: settings.config.topWheelAssignment)
                        )
                        .scaleEffect(0.82)
                        .frame(width: 136, height: 60)
                        .clipped()

                        CurrentStyleChip {
                            openSheet(.styles)
                        }
                    }
                    .frame(height: 58)

                    GeometryReader { vfGeo in
                        let fit = fittedSize(in: vfGeo.size, aspect: aspectRatioValue)
                        ZStack {
                            viewfinderContent(size: fit)
                                .frame(width: fit.width, height: fit.height)
                                .position(x: vfGeo.size.width / 2, y: vfGeo.size.height / 2)
                                .onAppear { engine.updatePreviewFrame(size: fit) }
                                .onChange(of: fit) { ns in engine.updatePreviewFrame(size: ns) }
                        }
                        .frame(width: vfGeo.size.width, height: vfGeo.size.height)
                    }
                    .layoutPriority(1)

                    HStack(spacing: 12) {
                        MicroPill(icon: "square.stack.3d.up.fill", text: "相簿") { openSheet(.gallery) }
                        MicroPill(icon: "paintpalette.fill", text: "风格") { openSheet(.styles) }
                        MicroPill(icon: "gearshape.fill", text: "设置") { openSheet(.settings) }
                    }
                    .frame(height: 26)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Right rail: wheel & flash & big shutter
                HStack(alignment: .center, spacing: 12) {
                    VStack(spacing: 8) {
                        VerticalKnurledWheel(
                            color: colorways.current.dial,
                            valueText: coordinator.valueText(for: settings.config.rightWheelAssignment),
                            onStep: { dir in coordinator.stepWheel(settings.config.rightWheelAssignment, direction: dir) },
                            onTap: { cycleRightWheelAssignment() }
                        )
                        .frame(width: 38, height: 84)
                        .padding(.top, 4)

                        FlashSwitchView(
                            width: 44, height: 94,
                            accentColor: colorways.current.flash,
                            flashMode: settings.config.flashMode,
                            horizontal: false
                        ) { mode in
                            engine.setFlashMode(mode)
                        }
                    }

                    ShutterButtonView(
                        size: 104,
                        outerColor: colorways.current.shutter,
                        accentColor: colorways.current.top,
                        onCapture: { coordinator.triggerShutter() },
                        onRingStep: { dir in coordinator.stepWheel(settings.config.shutterRingAssignment, direction: dir) }
                    )
                }
                .frame(width: 176)
            }
            .padding(.horizontal, sideInset)
            .padding(.top, max(4, geo.safeAreaInsets.top))
            .padding(.bottom, max(4, geo.safeAreaInsets.bottom - 8))
        }
    }

    // MARK: - Shared subviews
    private var modeDisplayLetter: String {
        settings.config.exposureMode == 0 ? "A" : "M"
    }

    private var aspectRatioValue: CGFloat {
        let eff = coordinator.effectiveAspectString()
        switch eff {
        case "3:4": return 0.75
        case "4:3": return 4.0 / 3.0
        case "1:1": return 1.0
        case "16:9": return 16.0 / 9.0
        case "3:2": return 1.5
        case "2:3": return 2.0 / 3.0
        default: return engine.previewAspect > 0.2 ? engine.previewAspect : 0.75
        }
    }

    private func fittedSize(in box: CGSize, aspect: CGFloat) -> CGSize {
        guard box.width > 0, box.height > 0, aspect > 0 else { return CGSize(width: 300, height: 400) }
        var w = box.width
        var h = w / aspect
        if h > box.height {
            h = box.height
            w = h * aspect
        }
        return CGSize(width: floor(w), height: floor(h))
    }

    private var previewParams: PreviewParams {
        PreviewParams(
            styleID: settings.config.selectedStyleID,
            intensity: Float(settings.config.styleIntensity),
            naturalColor: settings.config.naturalColor,
            cropAspect: settings.config.presetAspect == "native" ? 0 : Float(aspectRatioValue),
            mirrorX: engine.isFrontCamera,
            peaking: settings.config.peakingEnabled,
            peakingColorIndex: settings.config.peakingColorIndex,
            zebra: settings.config.zebraEnabled,
            zebraThreshold: Float(settings.config.zebraThreshold)
        )
    }

    private func viewfinderContent(size: CGSize) -> some View {
        ZStack {
            MetalPreviewView(engine: engine, params: previewParams)
                .frame(width: size.width, height: size.height)

            // Camera not authorized overlay
            if engine.permissionStatus != .authorized {
                permissionCard
            }

            // Grid
            ViewfinderGridOverlay(mode: settings.config.gridMode)
                .frame(width: size.width, height: size.height)

            // Level line
            if settings.config.showLevel {
                let levelAngle = CGFloat(motion.levelAngle)
                ZStack {
                    Capsule()
                        .fill(abs(levelAngle) < 1.4 ? Color.green : Color.white.opacity(0.75))
                        .frame(width: 120, height: 1.6)
                    Rectangle()
                        .fill(Color.yellow.opacity(0.9))
                        .frame(width: 2, height: 10)
                }
                .rotationEffect(.degrees(-Double(levelAngle)))
                .allowsHitTesting(false)
            }

            // Gestures layer
            ViewfinderGestureLayer(
                onTap: { p in coordinator.handleTapOnViewfinder(p) },
                onLongPress: { p in coordinator.handleLongPressOnViewfinder(p) },
                onPinch: { _, _ in },
                onTwoFingerTap: { coordinator.toggleGridViaTwoFingerTap() }
            )
            .frame(width: size.width, height: size.height)

            // Focus reticle (non-interactive)
            if coordinator.showFocusReticle, let pt = coordinator.activeFocusPoint {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(engine.aeAfLocked ? Color.yellow : Color(hex: "#FFE156"), lineWidth: 2)
                    .frame(width: 58, height: 58)
                    .overlay(
                        Circle().fill(Color(hex: "#FFE156")).frame(width: 4, height: 4)
                    )
                    .position(x: min(size.width - 36, max(36, pt.x * size.width)),
                              y: min(size.height - 36, max(36, pt.y * size.height)))
                    .allowsHitTesting(false)
            }

            // Style hex badge overlay (like original big LUT name badge)
            if coordinator.showStyleOverlay {
                let st = StyleLibrary.shared.style(for: settings.config.selectedStyleID)
                VStack(spacing: 6) {
                    HexBadgeView(style: st, size: 92)
                    Text(st.name)
                        .font(.system(size: 23, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.8), radius: 6, y: 2)
                    Text(st.zhName + " · 点下方浏览全部")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.86))
                        .shadow(color: .black.opacity(0.8), radius: 4, y: 1)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 22)
                .allowsHitTesting(false)
            }

            // Top-left badges: AE/AF lock or quick open styles
            VStack {
                HStack(spacing: 6) {
                    if engine.aeAfLocked {
                        Button {
                            engine.toggleAEAFLock(atNormalizedPoint: nil)
                        } label: {
                            Label("AE/AF", systemImage: "lock.fill")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundColor(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.yellow))
                        }
                    }
                    if settings.config.rawMode > 0 {
                        Text(settings.config.rawMode == 2 ? "ProRAW" : "RAW")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundColor(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color(hex: "#FFD64A")))
                    }
                    Spacer()

                    Button {
                        openSheet(.styles)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "hexagon.fill").font(.system(size: 10))
                            Text(StyleLibrary.shared.style(for: settings.config.selectedStyleID).name)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(.white.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.38)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(9)

            // Bottom info bar: histogram left, EV/exposure readout right
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    if settings.config.showHistogram {
                        HistogramView(luma: engine.histLuma, r: engine.histR, g: engine.histG, b: engine.histB, isRGB: settings.config.histogramRGB)
                            .frame(width: 78, height: 44)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        if settings.config.peakingEnabled {
                            Text("PEAK")
                                .font(.system(size: 9, weight: .black, design: .rounded))
                                .foregroundColor(Color(hex: "#5CFF88"))
                        }
                        if settings.config.zebraEnabled {
                            Text("ZEBRA")
                                .font(.system(size: 9, weight: .black, design: .rounded))
                                .foregroundColor(.cyan)
                        }
                        Text(CameraEngine.formatShutter(settings.config.exposureMode == 1 ? settings.config.manualShutterSeconds : engine.liveShutter))
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        Text("ISO \(Int(settings.config.exposureMode == 1 ? settings.config.manualISO : engine.liveISO))")
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        Text(String(format: "%@%.1f EV", settings.transientEV >= 0 ? "+" : "", settings.transientEV))
                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                            .opacity(settings.transientEV == 0 ? 0.6 : 1.0)
                    }
                    .foregroundColor(Color(hex: "#FFE156"))
                    .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                }
                .padding(10)
            }
            .allowsHitTesting(false)

            // Quick parameter stepper pill when Manual or specific control active
            if settings.config.exposureMode == 1 && !coordinator.showStyleOverlay {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Button { stepQuickParameter(-1) } label: {
                            Image(systemName: "chevron.left.circle.fill").font(.system(size: 20))
                        }
                        Text(quickParameterText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .frame(minWidth: 86)
                        Button { stepQuickParameter(1) } label: {
                            Image(systemName: "chevron.right.circle.fill").font(.system(size: 20))
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.58)))
                    .padding(.bottom, 8)
                }
            }

            // Inner inset shadow around viewfinder glass
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.black.opacity(0.55), lineWidth: 5)
                .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    LinearGradient(colors: [Color.white.opacity(0.26), Color.black.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.5
                )
        )
        .shadow(color: Color.black.opacity(0.5), radius: 12, y: 6)
    }

    private var permissionCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill").font(.system(size: 30)).foregroundColor(.white.opacity(0.7))
            Text("PockCam 需要相机权限").font(.headline)
            Button("去系统设置开启") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: "#67D5C3"))
            .foregroundColor(.black)
        }
        .foregroundColor(.white)
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.85)))
    }

    private var quickParameterText: String {
        // Show shutter and ISO compactly
        return CameraEngine.formatShutter(settings.config.manualShutterSeconds) + " · \(Int(settings.config.manualISO))"
    }

    private func stepQuickParameter(_ dir: Int) {
        // Cycle through shutter then ISO via right wheel assignment or direct:
        engine.stepManualShutter(direction: dir)
    }

    private func utilityBar(landscape: Bool) -> some View {
        HStack(spacing: 10) {
            MicroPill(icon: "photo.stack.fill", text: "相簿") { openSheet(.gallery) }
            MicroPill(icon: "hexagon.fill", text: "风格") { openSheet(.styles) }
            MicroPill(icon: "wand.and.stars", text: "换装") { openSheet(.customize) }
            MicroPill(icon: "gearshape.fill", text: "设置") { openSheet(.settings) }
        }
        .frame(height: 34)
    }

    private func cycleRightWheelAssignment() {
        let order = [1, 2, 3, 4, 5, 6, 0]
        let cur = settings.config.rightWheelAssignment
        let next = order[((order.firstIndex(of: cur) ?? 0) + 1) % order.count]
        var c = settings.config
        c.rightWheelAssignment = next
        settings.config = c
        FeedbackEngine.shared.click()
        coordinator.showToast("右侧拨轮 → " + SettingsStore.assignmentTitles[next])
    }

    private func openWheelAssignmentChooser() {
        // Cycle top wheel assignment on tap of non-style tag
        let order = [0, 1, 2, 3, 4, 5, 6]
        let cur = settings.config.topWheelAssignment
        let next = order[((order.firstIndex(of: cur) ?? 0) + 1) % order.count]
        var c = settings.config
        c.topWheelAssignment = next
        settings.config = c
        FeedbackEngine.shared.click()
        coordinator.showToast("顶部拨轮 → " + SettingsStore.assignmentTitles[next])
    }
}

// MARK: - Big Shutter Button with Rotatable Ring
struct ShutterButtonView: View {
    var size: CGFloat
    var outerColor: RGBAColor
    var accentColor: RGBAColor
    var onCapture: () -> Void
    var onRingStep: (Int) -> Void

    @State private var lastAngle: CGFloat? = nil
    @State private var angleAcc: CGFloat = 0
    @State private var isPressed = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let d = min(w, h)

            ZStack {
                // Outer raised shutter collar
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(uiColor: outerColor.adjusted(lightness: 0.12).uiColor),
                                     Color(uiColor: outerColor.uiColor),
                                     Color(uiColor: outerColor.adjusted(lightness: -0.24).uiColor)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle().stroke(
                            LinearGradient(colors: [Color.white.opacity(0.42), Color.clear, Color.black.opacity(0.38)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 1.6
                        )
                    )
                    .shadow(color: Color.black.opacity(0.5), radius: isPressed ? 6 : 14, y: isPressed ? 3 : 8)

                // Accent trim ring
                Circle()
                    .stroke(Color(uiColor: accentColor.adjusted(lightness: -0.05).uiColor), lineWidth: d * 0.035)
                    .frame(width: d * 0.72, height: d * 0.72)
                    .opacity(0.75)

                // Center tactile crosshair button
                Button(action: {
                    onCapture()
                }) {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(colors: [Color(white: 0.24), Color(white: 0.12)],
                                               center: UnitPoint(x: 0.38, y: 0.3), startRadius: 2, endRadius: d * 0.4)
                            )
                            .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 2))
                        CrosshairReticle(color: Color(hex: "#FFD84A"))
                            .frame(width: d * 0.34, height: d * 0.34)
                    }
                    .frame(width: d * 0.60, height: d * 0.60)
                }
                .buttonStyle(.plain)
                .scaleEffect(isPressed ? 0.94 : 1.0)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in isPressed = true }
                        .onEnded { _ in isPressed = false }
                )
            }
            .frame(width: d, height: d)
            .contentShape(Circle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let dx = value.location.x - w / 2
                        let dy = value.location.y - h / 2
                        let angle = atan2(dy, dx)
                        if let prev = lastAngle {
                            var delta = angle - prev
                            if delta > .pi { delta -= 2 * .pi }
                            if delta < -.pi { delta += 2 * .pi }
                            angleAcc += delta
                            while angleAcc >= 0.16 {
                                angleAcc -= 0.16
                                onRingStep(1)
                            }
                            while angleAcc <= -0.16 {
                                angleAcc += 0.16
                                onRingStep(-1)
                            }
                        }
                        lastAngle = angle
                    }
                    .onEnded { _ in
                        lastAngle = nil
                        angleAcc = 0
                    }
            )
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(width: size, height: size)
    }
}

// MARK: - Grid overlay
struct ViewfinderGridOverlay: View {
    var mode: Int

    var body: some View {
        Canvas { ctx, size in
            guard mode > 0 else { return }
            let cols = mode == 3 ? 6 : (mode == 2 ? 4 : 3)
            let rows = mode == 3 ? 4 : (mode == 2 ? 4 : 3)
            var p = Path()
            for i in 1..<cols {
                let x = size.width * CGFloat(i) / CGFloat(cols)
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: size.height))
            }
            for j in 1..<rows {
                let y = size.height * CGFloat(j) / CGFloat(rows)
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(p, with: .color(Color.white.opacity(0.30)), lineWidth: 0.9)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Micro utility pill
struct MicroPill: View {
    var icon: String
    var text: String
    var action: () -> Void

    var body: some View {
        Button(action: {
            FeedbackEngine.shared.lightTap()
            action()
        }) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold))
                Text(text).font(.system(size: 11, weight: .bold, design: .rounded))
            }
            .foregroundColor(Color.white.opacity(0.84))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.black.opacity(0.28)))
            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Current style chip
struct CurrentStyleChip: View {
    @EnvironmentObject var settings: SettingsStore
    var action: () -> Void

    var body: some View {
        let st = StyleLibrary.shared.style(for: settings.config.selectedStyleID)
        Button(action: action) {
            HStack(spacing: 8) {
                HexBadgeView(style: st, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(st.name).font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundColor(.white)
                    Text(st.zhName).font(.system(size: 9)).foregroundColor(.white.opacity(0.65))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.28)))
        }
        .buttonStyle(.plain)
    }
}
