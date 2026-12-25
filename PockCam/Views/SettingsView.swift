import SwiftUI
import Photos
import UIKit

struct SettingsView: View {
    @ObservedObject var coordinator: CameraCoordinator
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var lib = PhotoLibraryStore.shared

    @State private var showResetAlert = false
    @State private var localToast: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color(white: 0.06).ignoresSafeArea()
                Form {
                    shootingSection
                    viewfinderSection
                    quickLaunchSection
                    hardwareSection
                    achievementsSection
                    aboutSection
                    resetSection
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("设置 · PockCam")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var shootingSection: some View {
        Section(header: Text("拍摄与成片").foregroundColor(.white.opacity(0.55))) {
            Picker("默认画幅", selection: bind(\.presetAspect)) {
                Text("自动（竖 3:4 / 横 4:3）").tag("auto")
                Text("3:4 经典竖幅").tag("3:4")
                Text("4:3 传感器原生").tag("native")
                Text("1:1 方形").tag("1:1")
                Text("16:9 电影宽幅").tag("16:9")
            }

            Picker("RAW 模式", selection: Binding(
                get: { settings.config.rawMode },
                set: { newVal in coordinator.engine.setRawMode(newVal) }
            )) {
                Text("关闭（纯 JPG 高速）").tag(0)
                Text("RAW + JPG（DNG 无损原片）").tag(1)
                if coordinator.engine.proRawSupported {
                    Text("ProRAW + JPG").tag(2)
                }
            }

            Toggle("自动保存到系统相册", isOn: bind(\.autoSaveToPhotos))
            Text("关闭后照片只保存在 PockCam 内置作品库中，可随时导出。")
                .font(.system(size: 11)).foregroundColor(.secondary)

            Picker("拍完预览停留", selection: bind(\.reviewDuration)) {
                Text("关闭（连续抓拍）").tag(0.0)
                Text("1.5 秒").tag(1.5)
                Text("3 秒").tag(3.0)
            }

            Toggle("屏幕常亮（取景不熄屏）", isOn: bind(\.keepScreenAwake))
            Toggle("下次启动保留当前拍摄参数", isOn: bind(\.preserveSettings))
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private var viewfinderSection: some View {
        Section(header: Text("取景器与手感").foregroundColor(.white.opacity(0.55))) {
            Picker("构图网格", selection: bind(\.gridMode)) {
                Text("关闭").tag(0)
                Text("3 × 3（经典三分线）").tag(1)
                Text("4 × 4").tag(2)
                Text("6 × 4（精细构图）").tag(3)
            }
            Toggle("双指轻点开关网格", isOn: bind(\.twoFingerTapGrid))
            Toggle("水平仪（横滚角度尺）", isOn: bind(\.showLevel))
            Toggle("实时直方图", isOn: bind(\.showHistogram))
            Toggle("峰值对焦辅助", isOn: bind(\.peakingEnabled))
            Toggle("斑马纹高光警告", isOn: bind(\.zebraEnabled))
            Toggle("陀螺仪动态光影", isOn: bind(\.dynamicLighting))
                .onChange(of: settings.config.dynamicLighting) { _ in coordinator.refreshFeedback() }

            Picker("机械快门声音", selection: bind(\.soundMode)) {
                Text("跟随静音键（静音键开时无声）").tag(0)
                Text("Always On 始终开启机械声").tag(1)
                Text("完全静音（连震动外的声音都关掉）").tag(2)
            }
            .onChange(of: settings.config.soundMode) { _ in coordinator.refreshFeedback() }

            Toggle("Taptic 拟真机械震动", isOn: bind(\.hapticsEnabled))
                .onChange(of: settings.config.hapticsEnabled) { _ in coordinator.refreshFeedback() }
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private var quickLaunchSection: some View {
        Section(header: Text("户外一键直达拍摄").foregroundColor(.white.opacity(0.55))) {
            VStack(alignment: .leading, spacing: 8) {
                Label("方法一：绑定操作按钮 / 控制中心", systemImage: "bolt.circle.fill")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(Color(hex: "#67D5C3"))
                Text("你的 iPhone 16 Pro Max 自带「操作按钮」：\n1. 打开系统「设置」→「操作按钮」\n2. 滑到「快捷指令」\n3. 选择「PockCam 打开并拍一张」\n设置好后，户外长按侧边操作按钮就能秒开取景并自动拍下一张，无需电脑、无需联网。")
                    .font(.system(size: 12)).foregroundColor(.white.opacity(0.75)).lineSpacing(4)
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 8) {
                Label("方法二：主屏幕一键拍小组件", systemImage: "square.grid.2x2.fill")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(Color(hex: "#67D5C3"))
                Text("1. 长按主屏幕空白处，点左上角「+」\n2. 搜索「快捷指令」添加小尺寸小组件\n3. 编辑小组件选「App」或指令「打开并拍一张」\n4. 把指令 URL 设为 pockcam://snap 即可点开即拍")
                    .font(.system(size: 12)).foregroundColor(.white.opacity(0.75)).lineSpacing(4)
            }
            .padding(.vertical, 4)

            HStack {
                Button {
                    UIPasteboard.general.string = "pockcam://snap"
                    localToast = "已复制 pockcam://snap，可在快捷指令的「打开 URL」中使用"
                } label: {
                    Label("复制直达指令 URL", systemImage: "doc.on.doc")
                }
                Spacer()
                Button("测试") {
                    if let u = URL(string: "pockcam://snap") {
                        UIApplication.shared.open(u)
                    }
                }
                .fontWeight(.bold)
            }

            if let msg = localToast {
                Text(msg).font(.system(size: 11)).foregroundColor(Color(hex: "#FFD64A"))
            }

            Text("内置快捷指令已自动注册：在「快捷指令」App 搜索 PockCam 即可找到「打开并拍一张」与「打开 PockCam 相机」。")
                .font(.system(size: 11)).foregroundColor(.secondary)
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private var hardwareSection: some View {
        Section(header: Text("硬件按键与专业手势").foregroundColor(.white.opacity(0.55))) {
            Toggle("响应相机控制键 / 音量快门键", isOn: bind(\.hardwareShutter))
            VStack(alignment: .leading, spacing: 6) {
                Text("取景器手势一览").font(.system(size: 13, weight: .bold))
                Text("· 单击取景器：点哪里对哪里焦，并显示对焦框\n· 长按取景器：锁定 AE-AF 曝光与对焦（再点解除）\n· 双指同时轻点：快速开关网格\n· 双指捏合缩放：平滑连续变焦（1.66 版同款手势）\n· 旋转快门外圈：像拧真实相机拨盘一样调参数\n· 横转手机：机身界面自动变横屏布局")
                    .font(.system(size: 12)).foregroundColor(.white.opacity(0.7)).lineSpacing(4)
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private var achievementsSection: some View {
        Section(header: Text("本地快门档案").foregroundColor(.white.opacity(0.55))) {
            HStack {
                StatBox(title: "累计快门", value: "\(lib.totalShutterCount)")
                StatBox(title: "收藏作品", value: "\(lib.favoriteCount)")
                StatBox(title: "连续拍摄", value: "\(lib.currentStreakDays) 天")
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))

            HStack {
                Text("库内 RAW 底片数")
                Spacer()
                Text("\(lib.records.filter { $0.rawFileName != nil }.count) 张").foregroundColor(.secondary)
            }
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private var aboutSection: some View {
        Section(header: Text("关于与隐私").foregroundColor(.white.opacity(0.55))) {
            VStack(alignment: .leading, spacing: 8) {
                Text("PockCam 1.0")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                Text("独立原创实现的复古玩具相机。灵感来自经典机械玩具相机交互与拟物工业美学，不包含任何第三方商业 App 的代码、图标、3D 模型、专有 LUT 或商标。")
                    .font(.system(size: 11.5)).foregroundColor(.secondary).lineSpacing(3)
                Text("隐私承诺：相机画面、RAW 底片与照片全部在你的 iPhone 本地处理与存储，没有任何服务器上传、没有账号、没有广告追踪。")
                    .font(.system(size: 11.5)).foregroundColor(.secondary).lineSpacing(3)
            }
            .padding(.vertical, 4)

            Text("侧载提示：使用免费 Apple ID 自签的版本每 7 天需刷新一次签名。在有效期内外出拍照完全离线可用；回家连 Wi-Fi 打开 SideStore（配合 LocalDevVPN）点 Refresh 即可续期，作品库不会丢失。")
                .font(.system(size: 11)).foregroundColor(.secondary).lineSpacing(3)
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private var resetSection: some View {
        Section {
            Button("恢复默认设置与拨轮指派", role: .destructive) {
                showResetAlert = true
            }
            .alert("恢复默认设置？", isPresented: $showResetAlert) {
                Button("恢复", role: .destructive) {
                    settings.config = CameraSettings()
                    settings.transientEV = 0
                    coordinator.engine.applySettingsToCamera()
                    coordinator.engine.setRawMode(0)
                    coordinator.refreshFeedback()
                    localToast = "已恢复默认设置"
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("只重置参数，不会删除你的任何照片或配色方案。")
            }
        }
        .listRowBackground(Color.white.opacity(0.06))
    }

    private func bind<T>(_ keyPath: WritableKeyPath<CameraSettings, T>) -> Binding<T> {
        Binding(
            get: { settings.config[keyPath: keyPath] },
            set: { newValue in
                var c = settings.config
                c[keyPath: keyPath] = newValue
                settings.config = c
            }
        )
    }
}

struct StatBox: View {
    var title: String
    var value: String
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundColor(Color(hex: "#67D5C3"))
            Text(title).font(.system(size: 11)).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.25)))
    }
}
