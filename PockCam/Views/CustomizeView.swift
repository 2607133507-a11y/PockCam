import SwiftUI

struct CustomizeView: View {
    @EnvironmentObject var colorways: ColorwayStore
    @EnvironmentObject var settings: SettingsStore
    @ObservedObject private var motion = MotionService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedPart: CameraPart = .body
    @State private var customColor: Color = Color(hex: "#67D5C3")
    @State private var showImportAlert = false
    @State private var importText = ""
    @State private var notice: String?
    @State private var showShareSheet = false
    @State private var shareItems: [Any] = []

    private var currentPartColor: Binding<Color> {
        Binding(
            get: { colorways.current[selectedPart].color },
            set: { newColor in
                colorways.updatePart(selectedPart, color: RGBAColor(uiColor: UIColor(newColor)))
            }
        )
    }

    var body: some View {
        ZStack {
            WorkbenchBackground()

            VStack(spacing: 0) {
                // Top safe spacing / header hint
                HStack {
                    Text("MAKE IT YOURS")
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .tracking(2)
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                    if let notice = notice {
                        Text(notice)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(hex: "#FFD64A"))
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 10)

                // 3D camera model
                ZStack {
                    CameraModel3DView(colorway: colorways.current, dynamicLight: settings.config.dynamicLighting)

                    VStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "rotate.3d").font(.system(size: 10))
                            Text("拖动旋转 · 双指缩放 · 倾斜手机看光影流动")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundColor(.white.opacity(0.40))
                        .padding(.bottom, 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 215, maxHeight: 330)

                // Presets strip (sorted by recent use)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("配色方案 · 最近使用优先")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white.opacity(0.55))
                        Spacer()
                        Button {
                            colorways.saveCurrentAsFavorite()
                            FeedbackEngine.shared.lockFocus()
                            showNotice("已收藏当前配色")
                        } label: {
                            Label("收藏当前", systemImage: "heart.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: "#67D5C3"))
                        }
                    }
                    .padding(.horizontal, 22)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(colorways.savedColorways) { saved in
                                PresetSwatchChip(colorway: saved, isSavedTag: true) {
                                    colorways.apply(saved)
                                    FeedbackEngine.shared.click()
                                }
                            }
                            ForEach(colorways.sortedPresets) { preset in
                                PresetSwatchChip(colorway: preset, isSavedTag: false) {
                                    colorways.apply(preset)
                                    FeedbackEngine.shared.click()
                                }
                            }
                        }
                        .padding(.horizontal, 22)
                    }
                    .frame(height: 56)
                }

                // Category tabs (English labels matching reference)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 24) {
                        ForEach(CameraPart.allCases) { part in
                            Button {
                                withAnimation(.spring(response: 0.25)) {
                                    selectedPart = part
                                }
                                FeedbackEngine.shared.lightTap()
                            } label: {
                                VStack(spacing: 6) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(colorways.current[part].color)
                                            .frame(width: 9, height: 9)
                                            .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 0.6))
                                        Text(part.rawValue)
                                            .font(.system(size: 16, weight: selectedPart == part ? .heavy : .semibold, design: .rounded))
                                            .foregroundColor(selectedPart == part ? .white : .white.opacity(0.45))
                                    }
                                    Rectangle()
                                        .fill(selectedPart == part ? Color.white : Color.clear)
                                        .frame(width: 38, height: 3)
                                        .clipShape(Capsule())
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .padding(.top, 10)

                // Part name & reset
                HStack {
                    Text(selectedPart.zhName)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.72))
                    Text(colorways.current[selectedPart].hexString)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.42))
                    Spacer()
                    Button("重置此部件") {
                        colorways.resetCurrentPart(selectedPart)
                        FeedbackEngine.shared.click()
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(hex: "#67D5C3"))
                }
                .padding(.horizontal, 24)
                .padding(.top, 10)

                // Swatches grid + rainbow picker
                SwatchGrid(
                    selectedHex: colorways.current[selectedPart].hexString,
                    onSelect: { rgba in
                        colorways.updatePart(selectedPart, color: rgba)
                        FeedbackEngine.shared.lightTap()
                    },
                    customColor: $customColor,
                    onCustomChange: { c in
                        colorways.updatePart(selectedPart, color: RGBAColor(uiColor: UIColor(c)))
                    }
                )
                .padding(.horizontal, 24)
                .padding(.top, 12)

                // Stickers row
                HStack(spacing: 10) {
                    Text("贴纸")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.5))
                    ForEach(0..<6, id: \.self) { idx in
                        Button {
                            colorways.setSticker(idx)
                            FeedbackEngine.shared.click()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(colorways.current.stickerIndex == idx ? Color.white.opacity(0.22) : Color.white.opacity(0.07))
                                    .overlay(Circle().stroke(colorways.current.stickerIndex == idx ? Color.white : Color.clear, lineWidth: 1.5))
                                if idx == 0 {
                                    Image(systemName: "nosign").font(.system(size: 13)).foregroundColor(.white.opacity(0.7))
                                } else {
                                    StickerMiniIcon(index: idx)
                                        .frame(width: 20, height: 20)
                                }
                            }
                            .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                Spacer(minLength: 0)

                // Bottom bar: close (left), Done (center), Share (right) — like original
                ZStack {
                    HStack {
                        CircleActionButton(systemIcon: "xmark") {
                            dismiss()
                        }
                        Spacer()
                        Button {
                            let link = colorways.shareLink(for: colorways.current) ?? URL(string: "https://apps.apple.com")!
                            let code = colorways.shareCode(for: colorways.current)
                            shareItems = [link, "PockCam 配色「\(colorways.current.name)」\n配色代码：\(code)"]
                            showShareSheet = true
                            FeedbackEngine.shared.click()
                        } label: {
                            ZStack {
                                Circle().fill(Color.white.opacity(0.16)).frame(width: 54, height: 54)
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(.white)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        FeedbackEngine.shared.click()
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundColor(Color(hex: "#1A1B1E"))
                            .padding(.horizontal, 34)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(Color(hex: "#F2EFE6")))
                            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 26)
                .padding(.bottom, max(18, 12))
            }
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
                .presentationDetents([.medium])
        }
        .alert("导入配色代码", isPresented: $showImportAlert) {
            TextField("粘贴 PC1. 开头的代码或链接", text: $importText)
            Button("导入") {
                if colorways.importCode(importText) {
                    showNotice("配色已导入！")
                } else {
                    showNotice("代码无法识别")
                }
                importText = ""
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("也可以让朋友直接在 Safari 打开 pockcam:// 分享链接")
        }
        .onAppear {
            MotionService.shared.start()
        }
    }

    private func showNotice(_ text: String) {
        withAnimation { notice = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { notice = nil }
        }
    }
}

// MARK: - Swatch Grid (3 rows like screenshot + rainbow ColorPicker circle)
struct SwatchGrid: View {
    var selectedHex: String
    var onSelect: (RGBAColor) -> Void
    @Binding var customColor: Color
    var onCustomChange: (Color) -> Void

    private let rows: [[RGBAColor]] = [
        Array(ColorwayStore.swatchPalette[0..<6]),
        Array(ColorwayStore.swatchPalette[6..<12]),
        Array(ColorwayStore.swatchPalette[12..<16])
    ]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 16) {
                    ForEach(rows[r], id: \.hexString) { sw in
                        Button {
                            onSelect(sw)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [sw.color.adjustHueColor(amount: 0.12), sw.color, sw.color.adjustHueColor(amount: -0.14)],
                                            center: UnitPoint(x: 0.35, y: 0.3), startRadius: 2, endRadius: 30
                                        )
                                    )
                                    .frame(width: 44, height: 44)
                                    .shadow(color: .black.opacity(0.4), radius: 5, y: 3)
                                    .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 1))

                                if selectedHex.uppercased() == sw.hexString.uppercased() {
                                    Circle()
                                        .stroke(Color.white, lineWidth: 3)
                                        .frame(width: 52, height: 52)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    if r == 2 {
                        // Rainbow custom color picker circle (same spot as reference)
                        ZStack {
                            Circle()
                                .fill(
                                    AngularGradient(
                                        colors: [Color.red, Color.orange, Color.yellow, Color.green, Color.cyan, Color.blue, Color.purple, Color.pink, Color.red],
                                        center: .center
                                    )
                                )
                                .frame(width: 44, height: 44)
                                .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 2))

                            Circle()
                                .fill(customColor)
                                .frame(width: 26, height: 26)
                        }
                        .frame(width: 52, height: 52)
                        .overlay(ColorPicker("", selection: $customColor, supportsOpacity: false)
                            .labelsHidden()
                            .opacity(0.02)
                            .frame(width: 56, height: 56)
                            .onChange(of: customColor) { c in onCustomChange(c) }
                        )
                    } else {
                        Spacer().frame(width: 52)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct PresetSwatchChip: View {
    var colorway: Colorway
    var isSavedTag: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: -6) {
                    Circle().fill(colorway.body.color).frame(width: 18, height: 18).overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 0.5))
                    Circle().fill(colorway.top.color).frame(width: 18, height: 18).overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 0.5))
                    Circle().fill(colorway.lens.color).frame(width: 18, height: 18).overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 0.5))
                }
                Text(isSavedTag ? "★ " + colorway.name : colorway.name)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.09), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct StickerMiniIcon: View {
    var index: Int
    var body: some View {
        Image(uiImage: CameraRig3D.makeStickerImage(index: index))
            .resizable()
            .scaledToFit()
    }
}

struct CircleActionButton: View {
    var systemIcon: String
    var action: () -> Void

    var body: some View {
        Button(action: {
            FeedbackEngine.shared.click()
            action()
        }) {
            ZStack {
                Circle().fill(Color.white.opacity(0.16)).frame(width: 54, height: 54)
                Image(systemName: systemIcon)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Workbench Background (dark cutting mat grid + subtle tool sketches)
struct WorkbenchBackground: View {
    var body: some View {
        ZStack {
            Color(hex: "#15171C").ignoresSafeArea()
            Canvas { ctx, size in
                // Minor grid
                var minor = Path()
                let step: CGFloat = 22
                var x: CGFloat = 0
                while x < size.width {
                    minor.move(to: CGPoint(x: x, y: 0))
                    minor.addLine(to: CGPoint(x: x, y: size.height))
                    x += step
                }
                var y: CGFloat = 0
                while y < size.height {
                    minor.move(to: CGPoint(x: 0, y: y))
                    minor.addLine(to: CGPoint(x: size.width, y: y))
                    y += step
                }
                ctx.stroke(minor, with: .color(Color.white.opacity(0.03)), lineWidth: 0.8)

                // Major grid
                var major = Path()
                var mx: CGFloat = 0
                while mx < size.width {
                    major.move(to: CGPoint(x: mx, y: 0))
                    major.addLine(to: CGPoint(x: mx, y: size.height))
                    mx += step * 5
                }
                var my: CGFloat = 0
                while my < size.height {
                    major.move(to: CGPoint(x: 0, y: my))
                    major.addLine(to: CGPoint(x: size.width, y: my))
                    my += step * 5
                }
                ctx.stroke(major, with: .color(Color.white.opacity(0.05)), lineWidth: 1.0)
            }

            // Radial spotlight behind camera
            RadialGradient(
                colors: [Color.white.opacity(0.08), Color.clear],
                center: .center,
                startRadius: 20,
                endRadius: 280
            )
            .frame(height: 520)
            .offset(y: -120)
            .allowsHitTesting(false)
        }
    }
}
