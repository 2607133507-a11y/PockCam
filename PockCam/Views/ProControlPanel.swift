import SwiftUI

struct ProControlPanel: View {
    @ObservedObject var coordinator: CameraCoordinator
    var close: () -> Void

    @EnvironmentObject var settings: SettingsStore
    @ObservedObject private var engine = CameraEngine.shared
    @State private var targetWheel: Int = 0
    @State private var sliderParam: Int = 0
    @State private var torchOn: Bool = false
    @State private var localNotice: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(white: 0.07).opacity(0.94))
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1.2)
        }
        .overlay(
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    wheelSegment
                    assignmentGrid
                    parameterSliderBlock
                    Divider().background(Color.white.opacity(0.12))
                    proToolsSection
                    if let notice = localNotice {
                        Text(notice)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color(hex: "#FFD64A"))
                    }
                }
                .padding(16)
            }
        )
        .frame(maxWidth: 440)
        .frame(maxHeight: 440)
        .shadow(color: Color.black.opacity(0.6), radius: 30, y: 12)
        .onAppear {
            targetWheel = 0
            sliderParam = currentTargetAssignment()
        }
        .onChange(of: targetWheel) { _ in
            sliderParam = currentTargetAssignment()
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Pro 控制面板")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text("把任意参数指派给拨轮或快门外圈")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.55))
            }
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
        }
    }

    private var wheelSegment: some View {
        Picker("选择拨轮", selection: $targetWheel) {
            Text("顶部拨轮").tag(0)
            Text("右侧拨轮").tag(1)
            Text("快门环").tag(2)
        }
        .pickerStyle(.segmented)
    }

    private func currentTargetAssignment() -> Int {
        switch targetWheel {
        case 1: return settings.config.rightWheelAssignment
        case 2: return settings.config.shutterRingAssignment
        default: return settings.config.topWheelAssignment
        }
    }

    private func setCurrentTargetAssignment(_ assignment: Int) {
        var c = settings.config
        switch targetWheel {
        case 1: c.rightWheelAssignment = assignment
        case 2: c.shutterRingAssignment = assignment
        default: c.topWheelAssignment = assignment
        }
        settings.config = c
        sliderParam = assignment
        FeedbackEngine.shared.click()
        if assignment == 0 {
            coordinator.showToast("拨盘已设为「滤镜风格」")
        } else {
            coordinator.showToast("已指派：" + SettingsStore.assignmentTitles[assignment])
        }
    }

    private var assignmentGrid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(0..<7, id: \.self) { idx in
                let active = currentTargetAssignment() == idx
                Button {
                    setCurrentTargetAssignment(idx)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: iconName(idx))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(active ? Color(hex: "#1A1B1E") : Color(hex: "#FFD64A"))
                        Text(shortTitle(idx))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(active ? Color(hex: "#1A1B1E") : .white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(active ? Color(hex: "#FFD64A") : Color.white.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(active ? 0 : 0.09), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func iconName(_ i: Int) -> String {
        switch i {
        case 0: return "hexagon.fill"
        case 1: return "sun.max.fill"
        case 2: return "timer"
        case 3: return "circle.grid.3x3.fill"
        case 4: return "thermometer.medium"
        case 5: return "viewfinder"
        default: return "plus.magnifyingglass"
        }
    }

    private func shortTitle(_ i: Int) -> String {
        ["风格", "曝光", "快门", "ISO", "色温", "对焦", "变焦"][max(0, min(6, i))]
    }

    @ViewBuilder
    private var parameterSliderBlock: some View {
        switch sliderParam {
        case 0:
            HStack(spacing: 10) {
                Text("胶片强度").font(.system(size: 12, weight: .bold)).foregroundColor(.white.opacity(0.85))
                Slider(value: Binding(
                    get: { settings.config.styleIntensity },
                    set: { v in
                        var c = settings.config; c.styleIntensity = v; settings.config = c
                    }
                ), in: 0...1.5)
                .tint(Color(hex: "#67D5C3"))
                Text("\(Int(settings.config.styleIntensity * 100))%")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 44, alignment: .trailing)
            }
        case 1:
            sliderRow(title: "曝光补偿 EV", valueText: String(format: "%+.2f", settings.transientEV)) {
                Slider(value: Binding(
                    get: { settings.transientEV },
                    set: { v in engine.setEV(v) }
                ), in: -3...3, step: 1.0/6.0)
                .tint(Color(hex: "#FFD64A"))
            }
        case 2:
            let opts = CameraEngine.shutterOptions.filter { $0 >= engine.minShutter * 0.98 && $0 <= engine.maxShutter * 1.02 }
            let cur = settings.config.manualShutterSeconds
            let nearest = nearestIndex(in: opts, value: cur)
            sliderRow(title: "快门速度", valueText: CameraEngine.formatShutter(opts.isEmpty ? cur : opts[nearest])) {
                Slider(value: Binding(
                    get: { Double(nearestIndex(in: opts, value: settings.config.manualShutterSeconds)) },
                    set: { v in
                        coordinator.ensureManualMode()
                        let idx = Int(v.rounded())
                        if opts.indices.contains(idx) { engine.setManualShutter(opts[idx]) }
                    }
                ), in: 0...Double(max(1, opts.count - 1)), step: 1)
                .tint(Color(hex: "#67D5C3"))
            }
        case 3:
            let opts = CameraEngine.isoOptions.filter { $0 >= engine.minISO * 0.98 && $0 <= engine.maxISO * 1.02 }
            let cur = settings.config.manualISO
            sliderRow(title: "ISO 感光度", valueText: "ISO \(Int(cur))") {
                Slider(value: Binding(
                    get: { Double(nearestIndex(in: opts, value: settings.config.manualISO)) },
                    set: { v in
                        coordinator.ensureManualMode()
                        let idx = Int(v.rounded())
                        if opts.indices.contains(idx) { engine.setManualISO(opts[idx]) }
                    }
                ), in: 0...Double(max(1, opts.count - 1)), step: 1)
                .tint(Color(hex: "#67D5C3"))
            }
        case 4:
            sliderRow(title: "色温白平衡", valueText: "\(Int(settings.config.manualKelvin)) K") {
                Slider(value: Binding(
                    get: { settings.config.manualKelvin },
                    set: { v in
                        var c = settings.config; c.wbManualOverride = true; settings.config = c
                        engine.setKelvin(v)
                    }
                ), in: 2000...10000, step: 100)
                .tint(Color(hex: "#67D5C3"))
            }
        case 5:
            sliderRow(title: "手动对焦 (近 ↔ 远)", valueText: String(format: "%.2f", settings.config.manualFocus)) {
                Slider(value: Binding(
                    get: { settings.config.manualFocus },
                    set: { v in
                        var c = settings.config; c.focusManualOverride = true; settings.config = c
                        engine.setManualFocus(v)
                    }
                ), in: 0...1, step: 0.005)
                .tint(Color(hex: "#67D5C3"))
            }
        case 6:
            sliderRow(title: "镜头变焦", valueText: String(format: "%.2f×", engine.currentZoom)) {
                Slider(value: Binding(
                    get: { engine.currentZoom },
                    set: { v in engine.setZoom(v) }
                ), in: max(0.1, engine.minZoom)...max(1.0, min(engine.maxZoom, 10)), step: 0.01)
                .tint(Color(hex: "#67D5C3"))
            }
        default:
            EmptyView()
        }
    }

    private func sliderRow<Content: View>(title: String, valueText: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12, weight: .bold)).foregroundColor(.white.opacity(0.85))
                Spacer()
                Text(valueText).font(.system(size: 12, weight: .heavy, design: .monospaced)).foregroundColor(Color(hex: "#FFD64A"))
            }
            content()
        }
    }

    private func nearestIndex(in arr: [Double], value: Double) -> Int {
        guard !arr.isEmpty else { return 0 }
        var best = 0
        var bestDiff = Double.greatestFiniteMagnitude
        for (i, v) in arr.enumerated() {
            let d = abs(v - value)
            if d < bestDiff { bestDiff = d; best = i }
        }
        return best
    }

    private var proToolsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("实拍辅助与画质")
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(.white.opacity(0.62))

            LazyVGrid(columns: columns, spacing: 8) {
                ToolToggleChip(title: "峰值", icon: "triangle.fill", isOn: settings.config.peakingEnabled, color: peakColor()) {
                    var c = settings.config; c.peakingEnabled.toggle(); settings.config = c
                    FeedbackEngine.shared.click()
                } secondary: {
                    var c = settings.config; c.peakingColorIndex = (c.peakingColorIndex + 1) % 4; settings.config = c
                }

                ToolToggleChip(title: "斑马", icon: "square.split.diagonal.fill", isOn: settings.config.zebraEnabled, color: .cyan) {
                    var c = settings.config; c.zebraEnabled.toggle(); settings.config = c
                    FeedbackEngine.shared.click()
                }

                ToolToggleChip(title: settings.config.histogramRGB ? "RGB直方" : "亮度直方", icon: "chart.bar.fill", isOn: settings.config.showHistogram, color: .white) {
                    if !settings.config.showHistogram {
                        var c = settings.config; c.showHistogram = true; settings.config = c
                    } else {
                        var c = settings.config
                        if c.histogramRGB { c.showHistogram = false } else { c.histogramRGB = true }
                        settings.config = c
                    }
                    FeedbackEngine.shared.click()
                }

                ToolToggleChip(title: torchOn ? "手电开" : "手电", icon: torchOn ? "flashlight.on.fill" : "flashlight.off.fill", isOn: torchOn, color: .yellow) {
                    torchOn.toggle()
                    engine.setTorch(torchOn)
                    FeedbackEngine.shared.click()
                }

                ToolToggleChip(title: "水平仪", icon: "level.fill", isOn: settings.config.showLevel, color: .green) {
                    var c = settings.config; c.showLevel.toggle(); settings.config = c
                }

                Button {
                    var c = settings.config
                    c.gridMode = (c.gridMode + 1) % 4
                    settings.config = c
                    FeedbackEngine.shared.lightTap()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "grid").font(.system(size: 16, weight: .bold))
                        Text(["网格关", "3×3", "4×4", "6×4"][max(0, min(3, settings.config.gridMode))])
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(settings.config.gridMode > 0 ? .yellow : .white.opacity(0.8))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)

                Button {
                    coordinator.cycleAspect()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "aspectratio.fill").font(.system(size: 16, weight: .bold))
                        Text(aspectLabel).font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(.white.opacity(0.9))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)

                Button {
                    cycleRawMode()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "r.square.fill").font(.system(size: 16, weight: .bold))
                        Text(["JPG", "RAW+", "ProRAW"][max(0, min(2, settings.config.rawMode))])
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(settings.config.rawMode > 0 ? Color(hex: "#FFD64A") : .white.opacity(0.9))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var aspectLabel: String {
        switch settings.config.presetAspect {
        case "auto": return "画幅自动"
        case "native": return "原生画幅"
        default: return settings.config.presetAspect
        }
    }

    private func peakColor() -> Color {
        [Color.green, Color.yellow, Color.red, Color.cyan][max(0, min(3, settings.config.peakingColorIndex))]
    }

    private func cycleRawMode() {
        let cur = settings.config.rawMode
        var next = (cur + 1) % 3
        if next == 1 && !engine.rawSupported {
            localNotice = "当前镜头/档位不支持 RAW 格式（请切回 1× 后置主摄再试）。"
            next = 0
        } else if next == 2 && !engine.proRawSupported {
            localNotice = "这台设备当前镜头不支持 ProRAW，已切回 JPG。"
            next = 0
        } else {
            localNotice = next == 1 ? "RAW 模式：保存 DNG + 胶片 JPG 双文件，主摄 1× 下最稳。" : (next == 2 ? "ProRAW 已开启（含 ProRAW 计算管线 + DNG）" : "已切回纯 JPG 高速拍摄")
        }
        engine.setRawMode(next)
        FeedbackEngine.shared.slide()
    }
}

struct ToolToggleChip: View {
    var title: String
    var icon: String
    var isOn: Bool
    var color: Color
    var action: () -> Void
    var secondary: (() -> Void)? = nil

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon).font(.system(size: 16, weight: .bold))
                    if secondary != nil && isOn {
                        Circle().fill(color).frame(width: 6, height: 6).offset(x: 7, y: -3)
                    }
                }
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(isOn ? color : .white.opacity(0.78))
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(isOn ? color.opacity(0.16) : Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isOn ? color.opacity(0.5) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                secondary?()
            }
        )
    }
}
