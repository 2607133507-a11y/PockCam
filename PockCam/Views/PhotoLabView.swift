import SwiftUI

struct PhotoLabView: View {
    let recordID: UUID

    @ObservedObject private var lib = PhotoLibraryStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var draft: EditRecipe = EditRecipe()
    @State private var loadedInitial = false
    @State private var displayImage: UIImage?
    @State private var comparingOriginal = false
    @State private var activeTab = 0
    @State private var statusMessage: String?
    @State private var showDeleteConfirm = false
    @State private var shareURLs: [URL] = []
    @State private var showShareSheet = false

    private let tabs = ["风格", "光影", "色彩", "质感", "裁剪"]

    private var record: PhotoRecord? {
        lib.records.first(where: { $0.id == recordID })
    }

    var body: some View {
        ZStack {
            Color(white: 0.05).ignoresSafeArea()

            if let rec = record {
                VStack(spacing: 0) {
                    previewArea(rec)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    controlPanel(rec)
                        .frame(height: 255)

                    bottomBar(rec)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(white: 0.09))
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 36)).foregroundColor(.gray)
                    Text("该照片已从作品库移除").foregroundColor(.white.opacity(0.8))
                    Button("返回") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Photo Lab")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color(white: 0.09), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("重置") {
                    if let rec = record {
                        draft = rec.recipe
                        // Restore capture-time style/intensity baseline rather than global reset if needed
                        draft = baselineRecipe(for: rec)
                        lib.updateRecipe(draft, for: rec.id, persistRender: true)
                        scheduleRender()
                        status("已恢复拍摄时的原始配方")
                    }
                }
                .foregroundColor(Color(hex: "#FFD64A"))
                .disabled(record == nil)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") {
                    persistNow()
                    dismiss()
                }
                .fontWeight(.bold)
            }
        }
        .onAppear {
            if let rec = record {
                if !loadedInitial {
                    draft = rec.recipe
                    loadedInitial = true
                }
                scheduleRender()
            }
        }
        .onDisappear {
            persistNow()
        }
        .alert("删除这张照片？", isPresented: $showDeleteConfirm) {
            Button("删除（含本地原图与 RAW）", role: .destructive) {
                lib.deleteRecord(recordID, alsoFromSystemPhotos: false) { _ in
                    DispatchQueue.main.async { dismiss() }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作只删除 PockCam 内保存的原图、DNG 和编辑记录；已经存入系统相册的副本不受影响。")
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareURLs.map { $0 as Any })
                .presentationDetents([.medium])
        }
        .preferredColorScheme(.dark)
    }

    private func baselineRecipe(for rec: PhotoRecord) -> EditRecipe {
        var r = rec.recipe
        r.styleID = "standard"
        r.intensity = 1.0
        r.exposure = 0
        r.contrast = 1.0
        r.saturation = 1.0
        r.warmth = 0
        r.tint = 0
        r.highlights = 0
        r.shadows = 0
        r.grainAmount = 0
        r.vignetteAmount = 0
        r.sharpen = 0.08
        r.aspect = "native"
        r.straighten = 0
        r.rotationQuarter = 0
        r.flipH = false
        r.flipV = false
        return r
    }

    // MARK: - Preview
    private func previewArea(_ rec: PhotoRecord) -> some View {
        GeometryReader { geo in
            ZStack {
                Color.black

                if let img = displayImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                        .shadow(color: .black.opacity(0.5), radius: 20)
                        .id("displayed")
                }

                VStack {
                    HStack {
                        if rec.rawFileName != nil {
                            Text("RAW + JPG")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .foregroundColor(.black)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(Color(hex: "#FFD64A")))
                        }
                        if comparingOriginal {
                            Text("原图对比中（松手恢复）")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Capsule().fill(Color.blue.opacity(0.8)))
                        }
                        Spacer()
                    }
                    .padding(12)
                    Spacer()
                    Text(styleName(for: comparingOriginal ? "standard" : draft.styleID) + "  ·  强度 \(Int(draft.intensity * 100))%")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(.bottom, 8)
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !comparingOriginal {
                        comparingOriginal = true
                        scheduleRender()
                    }
                }
                .onEnded { _ in
                    comparingOriginal = false
                    scheduleRender()
                }
        )
    }

    private func styleName(for id: String) -> String {
        StyleLibrary.shared.style(for: id).name
    }

    private func scheduleRender() {
        guard let rec = record else { return }
        let url = lib.originalURL(for: rec)
        let recipe = comparingOriginal ? cleanCompareRecipe() : draft
        DispatchQueue.global(qos: .userInitiated).async {
            let img = ImageProcessor.shared.renderThumbnail(originalURL: url, recipe: recipe, maxDimension: 1400)
            DispatchQueue.main.async {
                self.displayImage = img
            }
        }
    }

    private func cleanCompareRecipe() -> EditRecipe {
        var r = draft
        r.styleID = "standard"
        r.intensity = 0
        r.exposure = 0
        r.contrast = 1
        r.saturation = 1
        r.warmth = 0
        r.tint = 0
        r.highlights = 0
        r.shadows = 0
        r.grainAmount = 0
        r.vignetteAmount = 0
        r.straighten = 0
        r.rotationQuarter = 0
        r.flipH = false
        r.flipV = false
        return r
    }

    private func persistNow() {
        guard loadedInitial, let rec = record else { return }
        lib.updateRecipe(draft, for: rec.id, persistRender: true)
    }

    private func status(_ msg: String) {
        withAnimation { statusMessage = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { statusMessage = nil }
        }
    }

    // MARK: - Controls
    private func controlPanel(_ rec: PhotoRecord) -> some View {
        VStack(spacing: 0) {
            // Tab selector
            HStack(spacing: 0) {
                ForEach(0..<tabs.count, id: \.self) { i in
                    Button {
                        activeTab = i
                        persistNow()
                        FeedbackEngine.shared.lightTap()
                    } label: {
                        VStack(spacing: 5) {
                            Text(tabs[i])
                                .font(.system(size: 14, weight: activeTab == i ? .heavy : .medium))
                                .foregroundColor(activeTab == i ? Color(hex: "#67D5C3") : .white.opacity(0.55))
                            Rectangle()
                                .fill(activeTab == i ? Color(hex: "#67D5C3") : Color.clear)
                                .frame(width: 24, height: 3)
                                .clipShape(Capsule())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Color(white: 0.09))

            if let msg = statusMessage {
                Text(msg).font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: "#FFD64A")).padding(.top, 4)
            }

            ScrollView {
                Group {
                    switch activeTab {
                    case 0: styleTab
                    case 1: lightTab
                    case 2: colorTab
                    case 3: textureTab
                    default: cropTab
                    }
                }
                .padding(14)
            }
        }
        .background(Color(white: 0.11))
    }

    private var styleTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(StyleLibrary.shared.allStyles) { st in
                        Button {
                            draft.styleID = st.id
                            if draft.intensity == 0 { draft.intensity = 1.0 }
                            applyDraftDebounced()
                            FeedbackEngine.shared.tick()
                        } label: {
                            VStack(spacing: 5) {
                                HexBadgeView(style: st, size: 48, isSelected: draft.styleID == st.id)
                                Text(st.name)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(draft.styleID == st.id ? Color(hex: "#67D5C3") : .white.opacity(0.75))
                                    .lineLimit(1)
                            }
                            .frame(width: 72)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            EditSliderRow(title: "LUT 强度", value: $draft.intensity, range: 0...1.5, format: "%", multiplier: 100, onChange: applyDraftDebounced)
        }
    }

    private var lightTab: some View {
        VStack(spacing: 4) {
            EditSliderRow(title: "曝光补偿", value: $draft.exposure, range: -2...2, format: "EV", multiplier: 1, onChange: applyDraftDebounced)
            EditSliderRow(title: "对比度", value: $draft.contrast, range: 0.5...1.6, format: "", multiplier: 100, onChange: applyDraftDebounced)
            EditSliderRow(title: "高光", value: $draft.highlights, range: -1...1, format: "", multiplier: 100, onChange: applyDraftDebounced)
            EditSliderRow(title: "阴影", value: $draft.shadows, range: -1...1, format: "", multiplier: 100, onChange: applyDraftDebounced)
            EditSliderRow(title: "锐化", value: $draft.sharpen, range: 0...1, format: "", multiplier: 100, onChange: applyDraftDebounced)
        }
    }

    private var colorTab: some View {
        VStack(spacing: 4) {
            EditSliderRow(title: "色温（暖 ↔ 冷）", value: $draft.warmth, range: -1...1, format: "", multiplier: 100, onChange: applyDraftDebounced)
            EditSliderRow(title: "色调（绿 ↔ 品红）", value: $draft.tint, range: -1...1, format: "", multiplier: 100, onChange: applyDraftDebounced)
            EditSliderRow(title: "饱和度", value: $draft.saturation, range: 0...2, format: "", multiplier: 100, onChange: applyDraftDebounced)
        }
    }

    private var textureTab: some View {
        VStack(spacing: 4) {
            EditSliderRow(title: "胶片颗粒", value: $draft.grainAmount, range: 0...1, format: "", multiplier: 100, onChange: applyDraftDebounced)
            EditSliderRow(title: "暗角", value: $draft.vignetteAmount, range: 0...1, format: "", multiplier: 100, onChange: applyDraftDebounced)
            Text("提示：风格配方中的基础颗粒/暗角会与此处叠加，数值拉到 0 不会移除胶片本身颗粒。长按画面可随时对照干净原图。")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.45))
                .padding(.top, 8)
        }
    }

    private var cropTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("画幅裁切（不改变原图文件）").font(.system(size: 12, weight: .bold)).foregroundColor(.white.opacity(0.7))
            HStack(spacing: 8) {
                ForEach(["native", "3:4", "1:1", "4:5", "16:9", "9:16"], id: \.self) { a in
                    Button {
                        draft.aspect = a
                        applyDraftDebounced()
                    } label: {
                        Text(a == "native" ? "原生" : a)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(draft.aspect == a ? .black : .white)
                            .padding(.horizontal, 9).padding(.vertical, 7)
                            .background(Capsule().fill(draft.aspect == a ? Color(hex: "#67D5C3") : Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }

            EditSliderRow(title: "水平校正（°）", value: $draft.straighten, range: -10...10, format: "°", multiplier: 1, onChange: applyDraftDebounced)

            HStack(spacing: 12) {
                Button {
                    draft.rotationQuarter = (draft.rotationQuarter + 1) % 4
                    applyDraftDebounced()
                } label: {
                    Label("旋转 90°", systemImage: "rotate.right").font(.system(size: 13, weight: .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)

                Button {
                    draft.flipH.toggle()
                    applyDraftDebounced()
                } label: {
                    Label(draft.flipH ? "已镜像" : "水平镜像", systemImage: "arrow.left.and.right")
                        .font(.system(size: 13, weight: .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(draft.flipH ? Color(hex: "#67D5C3").opacity(0.3) : Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func applyDraftDebounced() {
        scheduleRender()
        guard let rec = record else { return }
        lib.updateRecipe(draft, for: rec.id, persistRender: false)
    }

    // MARK: - Bottom bar
    private func bottomBar(_ rec: PhotoRecord) -> some View {
        HStack(spacing: 10) {
            VStack {
                Image(systemName: comparingOriginal ? "eye.fill" : "eye")
                Text("对比").font(.system(size: 9, weight: .bold))
            }
            .foregroundColor(.white.opacity(0.85))
            .frame(width: 48, height: 44)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !comparingOriginal { comparingOriginal = true; scheduleRender() }
                    }
                    .onEnded { _ in
                        comparingOriginal = false
                        scheduleRender()
                    }
            )

            Button {
                lib.toggleFavorite(rec.id)
                FeedbackEngine.shared.lightTap()
            } label: {
                VStack {
                    Image(systemName: rec.isFavorite ? "heart.fill" : "heart")
                        .foregroundColor(rec.isFavorite ? Color(hex: "#FF6B81") : .white.opacity(0.85))
                    Text("收藏").font(.system(size: 9, weight: .bold)).foregroundColor(.white.opacity(0.85))
                }
                .frame(width: 48, height: 44)
            }
            .buttonStyle(.plain)

            Button {
                persistNow()
                lib.exportData(for: rec) { jpg, raw in
                    var arr: [URL] = []
                    if let j = jpg { arr.append(j) }
                    if let r = raw { arr.append(r) }
                    shareURLs = arr
                    showShareSheet = !arr.isEmpty
                }
            } label: {
                VStack {
                    Image(systemName: "square.and.arrow.up")
                    Text("分享").font(.system(size: 9, weight: .bold))
                }
                .foregroundColor(.white.opacity(0.85))
                .frame(width: 48, height: 44)
            }
            .buttonStyle(.plain)

            Button {
                persistNow()
                lib.saveEditedToPhotos(record: rec) { ok, msg in
                    status(msg)
                    if ok { FeedbackEngine.shared.lockFocus() }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down.fill")
                    Text("存到系统相册").font(.system(size: 13, weight: .heavy))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 14).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 13).fill(Color(hex: "#67D5C3")))
            }
            .buttonStyle(.plain)
            .layoutPriority(1)

            Button {
                showDeleteConfirm = true
            } label: {
                Image(systemName: "trash")
                    .foregroundColor(.red.opacity(0.85))
                    .frame(width: 38, height: 44)
            }
            .buttonStyle(.plain)
        }
    }
}

struct EditSliderRow: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var format: String
    var multiplier: Double
    var onChange: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.82))
                Spacer()
                Text(valueString)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(hex: "#67D5C3"))
            }
            HStack {
                Slider(value: $value, in: range) { editing in
                    if !editing { onChange() }
                }
                .tint(Color(hex: "#67D5C3"))
                .onChange(of: value) { _ in onChange() }
            }
        }
    }

    private var valueString: String {
        let v = value * multiplier
        if format == "EV" { return String(format: "%+.2f EV", v) }
        if format == "°" { return String(format: "%.1f°", v) }
        if format == "%" { return String(format: "%.0f%%", v) }
        if multiplier == 100 { return "\(Int(v.rounded()))" }
        return String(format: "%.2f", v)
    }
}
