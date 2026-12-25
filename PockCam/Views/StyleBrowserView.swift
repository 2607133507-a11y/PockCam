import SwiftUI
import UniformTypeIdentifiers

struct StyleBrowserView: View {
    @ObservedObject var coordinator: CameraCoordinator
    @EnvironmentObject var settings: SettingsStore
    @ObservedObject private var lib = StyleLibrary.shared
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var notice: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        NavigationStack {
            ZStack {
                Color(white: 0.06).ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        currentHero
                        builtInSection
                        customLUTSection
                    }
                    .padding(18)
                }
            }
            .navigationTitle("胶片风格 · Pro Styles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: allowedTypes, allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        let (ok, msg) = lib.importCubeFile(at: url)
                        notice = msg
                        if ok {
                            // Apply newly imported style right away
                            if let last = lib.customStyles.last {
                                coordinator.selectStyle(last)
                            }
                            FeedbackEngine.shared.lockFocus()
                        }
                    }
                case .failure(let err):
                    notice = "导入取消或失败：\(err.localizedDescription)"
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var allowedTypes: [UTType] {
        var list: [UTType] = [.data, .plainText]
        if let cube = UTType(filenameExtension: "cube") { list.insert(cube, at: 0) }
        return list
    }

    private var currentHero: some View {
        let cur = lib.style(for: settings.config.selectedStyleID)
        return VStack(spacing: 14) {
            HStack(spacing: 18) {
                HexBadgeView(style: cur, size: 88)
                VStack(alignment: .leading, spacing: 4) {
                    Text(cur.name).font(.system(size: 24, weight: .heavy, design: .rounded)).foregroundColor(.white)
                    Text(cur.zhName).font(.system(size: 14, weight: .bold)).foregroundColor(Color(hex: "#67D5C3"))
                    Text(settings.config.naturalColor ? "当前为自然原色模式（不套用 LUT）" : "取景与成片使用同一 LUT")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.55))
                }
                Spacer()
            }

            VStack(spacing: 8) {
                HStack {
                    Text("LUT 强度").font(.system(size: 13, weight: .bold)).foregroundColor(.white.opacity(0.85))
                    Spacer()
                    Text("\(Int(settings.config.styleIntensity * 100))%")
                        .font(.system(size: 13, weight: .heavy, design: .monospaced))
                        .foregroundColor(Color(hex: "#FFD64A"))
                }
                Slider(value: Binding(
                    get: { settings.config.styleIntensity },
                    set: { v in
                        var c = settings.config; c.styleIntensity = v; settings.config = c
                    }
                ), in: 0...1.5)
                .tint(Color(hex: "#67D5C3"))

                Toggle(isOn: Binding(
                    get: { settings.config.naturalColor },
                    set: { v in
                        var c = settings.config; c.naturalColor = v; settings.config = c
                    }
                )) {
                    Text("自然原色（实时关闭胶片调色与颗粒）").font(.system(size: 13, weight: .semibold))
                }
                .tint(Color(hex: "#67D5C3"))
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private var builtInSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("12 款原创胶片风格")
                .font(.system(size: 15, weight: .heavy))
                .foregroundColor(.white.opacity(0.8))

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(FilmStyle.builtIn) { style in
                    styleCell(style: style, deletable: false)
                }
            }
        }
    }

    private var customLUTSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("自定义 .cube LUT")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Button {
                    showImporter = true
                } label: {
                    Label("导入 LUT", systemImage: "plus.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(hex: "#67D5C3"))
                }
            }

            if let notice = notice {
                Text(notice)
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: "#FFD64A"))
            }

            if lib.customStyles.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("导入专业调色师制作的 .cube 文件")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                    Text("支持标准 3D LUT（17³ / 33³ / 65³ 等）和 1D LUT。从「文件」App 选择 .cube 文件即可导入，取景器与 Photo Lab 都会实时生效，不消耗任何网络。")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.6))
                        .lineSpacing(4)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.04)))
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(lib.customStyles) { style in
                        styleCell(style: style, deletable: true)
                    }
                }
            }
        }
    }

    private func styleCell(style: FilmStyle, deletable: Bool) -> some View {
        let selected = settings.config.selectedStyleID == style.id && !settings.config.naturalColor
        return ZStack(alignment: .topTrailing) {
            Button {
                var c = settings.config
                c.selectedStyleID = style.id
                c.naturalColor = false
                settings.config = c
                coordinator.selectStyle(style)
                coordinator.showToast("已应用 " + style.name)
            } label: {
                VStack(spacing: 6) {
                    HexBadgeView(style: style, size: 58, isSelected: selected)
                    Text(style.name)
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundColor(selected ? Color(hex: "#FFD64A") : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(style.zhName)
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(selected ? Color(hex: "#67D5C3").opacity(0.13) : Color.white.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(selected ? Color(hex: "#67D5C3") : Color.clear, lineWidth: 1.6)
                )
            }
            .buttonStyle(.plain)

            if deletable {
                Button {
                    lib.removeCustomStyle(style)
                    if settings.config.selectedStyleID == style.id {
                        var c = settings.config
                        c.selectedStyleID = "standard"
                        settings.config = c
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.red.opacity(0.85))
                }
                .padding(4)
            }
        }
    }
}
