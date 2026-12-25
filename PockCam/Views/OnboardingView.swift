import SwiftUI
import AVFoundation
import Photos

struct OnboardingView: View {
    var onFinish: () -> Void
    @EnvironmentObject var colorways: ColorwayStore
    @State private var page = 0
    @State private var selectedPreset: Colorway = ColorwayStore.defaultPresets[2]
    @State private var cameraGranted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized

    var body: some View {
        ZStack {
            Color(white: 0.06).ignoresSafeArea()

            VStack {
                TabView(selection: $page) {
                    pageOne.tag(0)
                    pageTwo.tag(1)
                    pageThree.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule()
                            .fill(i == page ? Color(hex: "#67D5C3") : Color.white.opacity(0.2))
                            .frame(width: i == page ? 26 : 8, height: 8)
                    }
                }
                .padding(.bottom, 14)
            }
        }
    }

    private var pageOne: some View {
        VStack(spacing: 14) {
            Spacer().frame(height: 12)
            Text("POCKCAM")
                .font(.system(size: 13, weight: .heavy, design: .monospaced))
                .tracking(4)
                .foregroundColor(Color(hex: "#67D5C3"))
            Text("玩具相机的灵魂\n旗舰相机的硬核")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundColor(.white)
                .lineSpacing(2)

            CameraModel3DView(colorway: selectedPreset, dynamicLight: true)
                .frame(height: 255)
                .allowsHitTesting(false)

            Text("挑一款你一见钟情的出厂配色")
                .font(.system(size: 14, weight: .bold)).foregroundColor(.white.opacity(0.8))

            HStack(spacing: 14) {
                ForEach([0, 1, 2, 3], id: \.self) { idx in
                    let p = ColorwayStore.defaultPresets[idx]
                    Button {
                        selectedPreset = p
                        colorways.apply(p)
                        FeedbackEngine.shared.click()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [p.body.color, p.top.color], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 50, height: 50)
                                .overlay(Circle().stroke(Color.white, lineWidth: selectedPreset.name == p.name ? 3 : 0))
                            Circle().fill(p.shutter.color).frame(width: 18, height: 18).offset(x: 16, y: 16)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)

            Button {
                colorways.apply(selectedPreset)
                withAnimation { page = 1 }
            } label: {
                Text("下一步 · 看看手感")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: "#67D5C3")))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 18)
        }
    }

    private var pageTwo: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 28)
            Text("把真实的机械手感装进口袋")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            VStack(spacing: 12) {
                GuideCard(icon: "rotate.right.fill", color: "#F1C643", title: "大拨轮 & 快门外圈", desc: "手指来回拨动滚花拨轮切胶片风格；快门外圈也能当旋转拨盘，去控制面板可把任意参数指派给它们。")
                GuideCard(icon: "hand.tap.fill", color: "#67D5C3", title: "点哪对焦 · 长按锁光", desc: "点取景器对焦，长按锁定 AE/AF；双指捏合平滑变焦，双击或双指轻点开关构图网格。")
                GuideCard(icon: "paintpalette.fill", color: "#E88EB1", title: "像素级还原你的相机", desc: "左滑左上角滑块键进入 3D 换装台，7 个部件随意配色、加手绘贴纸、分享配色代码给朋友。")
                GuideCard(icon: "photo.on.rectangle.angled", color: "#7CC3E8", title: "RAW 底片 + Photo Lab", desc: "开启 RAW 后同时保留 DNG 原片与胶片成片，取景器和成片共用同一 LUT，所见即所得。")
            }
            .padding(.horizontal, 24)

            Spacer()

            Button {
                withAnimation { page = 2 }
            } label: {
                Text("下一步 · 授权开拍")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: "#67D5C3")))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 18)
        }
    }

    private var pageThree: some View {
        VStack(spacing: 18) {
            Spacer().frame(height: 34)
            Image(systemName: "camera.aperture")
                .font(.system(size: 56))
                .foregroundColor(Color(hex: "#FFD64A"))

            Text("最后一步：交给相机权限")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundColor(.white)

            Text("PockCam 的画面、胶片 LUT、颗粒与 RAW 全部在你的 iPhone 本地实时计算，不上传任何照片，户外没有网络也能放心拍。")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 34)

            VStack(spacing: 12) {
                Button {
                    AVCaptureDevice.requestAccess(for: .video) { ok in
                        DispatchQueue.main.async {
                            cameraGranted = ok
                            if ok {
                                CameraEngine.shared.checkPermissionAndConfigure()
                            }
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: cameraGranted ? "checkmark.circle.fill" : "camera.fill")
                        Text(cameraGranted ? "相机权限已开启" : "允许使用相机（必点）")
                            .fontWeight(.bold)
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 20).frame(height: 54)
                    .background(RoundedRectangle(cornerRadius: 16).fill(cameraGranted ? Color(hex: "#67D5C3") : Color(hex: "#FFD64A")))
                }

                Text("户外使用小贴士：安装完成后，出门拍照完全不需要电脑、Wi-Fi 或 VPN。只需每隔约 6 天回家连 Wi-Fi 打开 SideStore 点一下刷新续签即可。")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            .padding(.horizontal, 30)

            Spacer()

            Button {
                colorways.apply(selectedPreset)
                CameraEngine.shared.checkPermissionAndConfigure()
                onFinish()
            } label: {
                Text("开始创作  →")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity).frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color(hex: "#67D5C3")))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 22)
        }
    }
}

struct GuideCard: View {
    var icon: String
    var color: String
    var title: String
    var desc: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Color(hex: color).opacity(0.2)).frame(width: 44, height: 44)
                Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundColor(Color(hex: color))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                Text(desc).font(.system(size: 11.5)).foregroundColor(.white.opacity(0.62)).lineSpacing(3)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.05)))
    }
}
