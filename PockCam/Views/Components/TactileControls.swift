import SwiftUI
import UIKit

// MARK: - Procedural matte texture (cached)
enum MatteTexture {
    static let shared: UIImage = makeTexture()

    private static func makeTexture() -> UIImage {
        let size = 96
        var bytes = [UInt8](repeating: 128, count: size * size * 4)
        var seed: UInt32 = 1234567
        for i in 0..<(size * size) {
            seed = seed &* 1664525 &+ 1013904223
            let v = UInt8(96 + (seed >> 24) % 64)
            bytes[i * 4] = v
            bytes[i * 4 + 1] = v
            bytes[i * 4 + 2] = v
            bytes[i * 4 + 3] = 255
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                         bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }
}

// MARK: - Camera Body Surface
struct BodySurface: View {
    var color: RGBAColor
    var lightX: Double
    var lightY: Double
    var dynamicLight: Bool
    var cornerRadius: CGFloat = 44

    var body: some View {
        let lx = dynamicLight ? 0.5 + lightX * 0.38 : 0.25
        let ly = dynamicLight ? 0.32 + lightY * 0.30 : 0.18

        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(uiColor: color.uiColor))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(color.isDark ? 0.12 : 0.30), Color.white.opacity(0.0)],
                            center: UnitPoint(x: max(0.05, min(0.95, lx)), y: max(0.05, min(0.95, ly))),
                            startRadius: 20,
                            endRadius: 680
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [Color.clear, Color.black.opacity(0.32)],
                            center: UnitPoint(x: max(0.05, min(0.95, 1 - lx)), y: max(0.05, min(0.95, 1 - ly))),
                            startRadius: 140,
                            endRadius: 760
                        )
                    )
            )
            .overlay(
                Image(uiImage: MatteTexture.shared)
                    .resizable(resizingMode: .tile)
                    .opacity(0.055)
                    .blendMode(.overlay)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(color.isDark ? 0.22 : 0.58),
                                Color.white.opacity(0.05),
                                Color.black.opacity(0.35),
                                Color.black.opacity(0.55)
                            ],
                            startPoint: UnitPoint(x: lx, y: 0),
                            endPoint: UnitPoint(x: 1 - lx, y: 1)
                        ),
                        lineWidth: 2.0
                    )
            )
            .shadow(color: Color.black.opacity(0.6), radius: 28, y: 12)
    }
}

// MARK: - Raised Circular Button (sliders / A-M / settings)
struct RaisedCircleButton: View {
    var diameter: CGFloat = 60
    var fill: RGBAColor
    var systemIcon: String?
    var letter: String?
    var iconColor: Color
    var glowColor: Color = .clear
    var action: () -> Void

    @State private var pressed = false

    var body: some View {
        Button(action: {
            FeedbackEngine.shared.click()
            action()
        }) {
            ZStack {
                // Outer molded collar
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(uiColor: fill.adjusted(lightness: 0.10).uiColor), Color(uiColor: fill.adjusted(lightness: -0.20).uiColor)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                // Inner concave / convex cap
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(uiColor: fill.adjusted(lightness: 0.06).uiColor), Color(uiColor: fill.adjusted(lightness: -0.14).uiColor)],
                            center: UnitPoint(x: 0.35, y: 0.3),
                            startRadius: 2,
                            endRadius: diameter * 0.65
                        )
                    )
                    .padding(3)

                if let icon = systemIcon {
                    Image(systemName: icon)
                        .font(.system(size: diameter * 0.36, weight: .bold))
                        .foregroundStyle(iconColor)
                        .shadow(color: glowColor, radius: glowColor == .clear ? 0 : 5)
                } else if let letter = letter {
                    Text(letter)
                        .font(.system(size: diameter * 0.38, weight: .black, design: .rounded))
                        .foregroundStyle(iconColor)
                }

                // Specular rim highlight
                Circle()
                    .stroke(
                        LinearGradient(colors: [Color.white.opacity(0.42), Color.clear, Color.black.opacity(0.38)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.3
                    )
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: Color.black.opacity(0.45), radius: pressed ? 4 : 10, x: 0, y: pressed ? 2 : 6)
            .scaleEffect(pressed ? 0.92 : 1.0)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true } }
                .onEnded { _ in pressed = false }
        )
    }
}

// MARK: - Square Optical Zoom Window (big focal numeral + tiny neighbor focal hints)
struct ZoomSquareButton: View {
    var size: CGFloat = 64
    var fill: RGBAColor
    var currentZoom: Double
    var steps: [Double]
    var action: () -> Void

    @State private var pressed = false

    private var labelText: String {
        if abs(currentZoom - 0.5) < 0.08 { return "0.5" }
        if abs(currentZoom - 1.0) < 0.06 { return "1" }
        if abs(currentZoom - 2.0) < 0.06 { return "2" }
        if abs(currentZoom - 5.0) < 0.08 { return "5" }
        if abs(currentZoom - currentZoom.rounded()) < 0.04 {
            return String(format: "%.0f", currentZoom)
        }
        return String(format: "%.1f", currentZoom)
    }

    private var nearSteps: [Double] {
        let sorted = steps.sorted()
        guard !sorted.isEmpty else { return [0.5, 1, 5] }
        var result = sorted
        if !result.contains(1.0) && result.count < 5 { result.append(1.0) }
        return result.sorted().filter { abs($0 - currentZoom) > 0.05 }
    }

    var body: some View {
        Button(action: {
            action()
        }) {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(uiColor: fill.adjusted(lightness: 0.08).uiColor), Color(uiColor: fill.adjusted(lightness: -0.18).uiColor)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )

                VStack(spacing: 1) {
                    let sortedOther = nearSteps.sorted { abs($0 - currentZoom) < abs($1 - currentZoom) }
                    if let first = sortedOther.first {
                        Text(stepString(first))
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(0.42))
                    } else {
                        Text(" ")
                            .font(.system(size: 9))
                    }

                    Text(labelText)
                        .font(.system(size: labelText.count > 2 ? size * 0.34 : size * 0.46, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)

                    if sortedOther.count > 1 {
                        Text(stepString(sortedOther[1]))
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(0.42))
                    } else {
                        Text("×")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white.opacity(0.42))
                    }
                }
                .padding(.vertical, 4)

                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.35), Color.clear, Color.black.opacity(0.35)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            }
            .frame(width: size, height: size)
            .shadow(color: Color.black.opacity(0.45), radius: pressed ? 4 : 9, y: pressed ? 2 : 5)
            .scaleEffect(pressed ? 0.93 : 1.0)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
    }

    private func stepString(_ v: Double) -> String {
        abs(v - v.rounded()) < 0.04 ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }
}

// MARK: - Sliding Flash Switch (vertical in portrait, horizontal in landscape)
struct FlashSwitchView: View {
    var width: CGFloat = 58
    var height: CGFloat = 128
    var knobColor: RGBAColor = RGBAColor(hex: "#1F2023")
    var accentColor: RGBAColor = RGBAColor(hex: "#F1C643")
    var flashMode: Int  // 0 off, 1 on, 2 auto
    var horizontal: Bool = false
    var onChange: (Int) -> Void

    @State private var dragProgress: CGFloat? = nil // 0..1 knob along on-direction

    private var baseProgress: CGFloat {
        flashMode == 0 ? 0.0 : 1.0
    }

    private var progress: CGFloat {
        dragProgress ?? baseProgress
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let slotSize: CGFloat = min(w, h)
            let knobD: CGFloat = slotSize - 10
            let travel = (horizontal ? (w - knobD) : (h - knobD))
            // progress=0 (off) at bottom (portrait) or left (landscape); progress=1 (on) at top/right
            let knobOffset: CGFloat = (CGFloat(0.5) - progress) * travel

            ZStack {
                // Recessed slot body
                Capsule()
                    .fill(Color(uiColor: RGBAColor(hex: "#16171A").uiColor))
                    .shadow(color: Color.black.opacity(0.55), radius: 6, y: 3)

                // Inner track with lit top/right half
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color(uiColor: accentColor.uiColor), Color(uiColor: accentColor.adjusted(lightness: -0.08).uiColor), Color(white: 0.16)],
                            startPoint: horizontal ? .leading : .top,
                            endPoint: horizontal ? .trailing : .bottom
                        )
                    )
                    .padding(5)
                    .overlay(
                        Group {
                            if horizontal {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(Color.black.opacity(0.65))
                                    .offset(x: -w * 0.26, y: 0)
                            } else {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(Color.black.opacity(0.7))
                                    .offset(x: 0, y: -h * 0.27)
                            }
                        }
                    )

                // OFF mark subtle
                if flashMode == 0 {
                    Image(systemName: "bolt.slash.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.22))
                        .offset(x: horizontal ? w * 0.28 : 0, y: horizontal ? 0 : h * 0.28)
                }

                if flashMode == 2 {
                    Text("A")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundColor(.yellow)
                        .padding(4)
                        .background(Circle().fill(Color.black.opacity(0.75)))
                        .offset(x: horizontal ? 0 : w * 0.38, y: horizontal ? -h * 0.42 : 0)
                }

                // Knob
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(uiColor: knobColor.adjusted(lightness: 0.12).uiColor),
                                Color(uiColor: knobColor.uiColor),
                                Color(uiColor: knobColor.adjusted(lightness: -0.25).uiColor)
                            ],
                            center: UnitPoint(x: 0.35, y: 0.3),
                            startRadius: 2,
                            endRadius: knobD * 0.7
                        )
                    )
                    .overlay(
                        Circle().stroke(LinearGradient(colors: [Color.white.opacity(0.35), Color.black.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4)
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.08), lineWidth: 2)
                            .padding(8)
                    )
                    .frame(width: knobD, height: knobD)
                    .shadow(color: Color.black.opacity(0.6), radius: 8, y: 4)
                    .offset(x: horizontal ? -knobOffset : 0, y: horizontal ? 0 : knobOffset)
            }
        }
        .frame(width: horizontal ? height : width, height: horizontal ? width : height)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    let travel = horizontal ? height : height // compute below with actual geometry via proxy not needed: use constant threshold
                    if horizontal {
                        let t = -value.translation.width / max(1, width - width + (width - 48))
                        // Use relative 0..1 over nominal travel 70pt
                        let p = baseProgress - value.translation.width / 70.0
                        dragProgress = max(0, min(1, p))
                    } else {
                        let p = baseProgress - value.translation.height / 70.0
                        dragProgress = max(0, min(1, p))
                    }
                }
                .onEnded { value in
                    if horizontal {
                        let delta = -value.predictedEndTranslation.width
                        let turnOn = (baseProgress > 0.5 && delta > -22) || (baseProgress <= 0.5 && delta > 22)
                        onChange(turnOn ? 1 : 0)
                    } else {
                        let delta = -value.predictedEndTranslation.height
                        let turnOn = (baseProgress > 0.5 && delta > -22) || (baseProgress <= 0.5 && delta > 22)
                        onChange(turnOn ? 1 : 0)
                    }
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                        dragProgress = nil
                    }
                }
        )
        .onTapGesture {
            onChange(flashMode == 0 ? 1 : 0)
        }
        .onLongPressGesture(minimumDuration: 0.5) {
            onChange(2) // Auto flash
        }
    }
}

// MARK: - Hexagonal Film Style Badge (Pro Styles motif)
struct HexBadgeView: View {
    var style: FilmStyle
    var size: CGFloat = 56
    var isSelected: Bool = false

    var body: some View {
        ZStack {
            HexagonShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: style.badgeHex).opacity(1.0),
                            Color(hex: style.badgeHex).adjustHueColor(amount: -0.32)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    HexagonShape()
                        .stroke(
                            LinearGradient(colors: [Color.white.opacity(0.6), Color.white.opacity(0.08), Color.black.opacity(0.35)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: isSelected ? 2.2 : 1.4
                        )
                )

            // Inner bevel facet lines
            HexagonShape()
                .stroke(Color.white.opacity(0.10), lineWidth: size * 0.04)
                .scaleEffect(0.80)

            // Color orb center
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.95), Color(hex: style.orbHex), Color(hex: style.badgeHex).opacity(0.85)],
                        center: UnitPoint(x: 0.34, y: 0.28),
                        startRadius: size * 0.02,
                        endRadius: size * 0.36
                    )
                )
                .frame(width: size * 0.40, height: size * 0.40)
                .shadow(color: Color.black.opacity(0.35), radius: size * 0.08, y: size * 0.04)

            Circle()
                .fill(Color.white.opacity(0.8))
                .frame(width: size * 0.10, height: size * 0.10)
                .offset(x: -size * 0.065, y: -size * 0.075)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.45), radius: size * 0.12, y: size * 0.06)
    }
}

struct HexagonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cx = rect.midX, cy = rect.midY
        let r = min(rect.width, rect.height) / 2
        for i in 0..<6 {
            let angle = CGFloat(i) * (.pi / 3) - .pi / 2
            let p = CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

extension Color {
    func adjustHueColor(amount: Double) -> Color {
        let ui = UIColor(self)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let nb = max(0.02, min(1.0, b + CGFloat(amount)))
        return Color(uiColor: UIColor(hue: h, saturation: s, brightness: nb, alpha: a))
    }
}

// MARK: - Live Histogram
struct HistogramView: View {
    var luma: [Double]
    var r: [Double]
    var g: [Double]
    var b: [Double]
    var isRGB: Bool

    var body: some View {
        Canvas { ctx, size in
            let n = 64
            let bw = size.width / CGFloat(n)
            if isRGB {
                drawChannel(ctx: ctx, bins: r, bw: bw, h: size.height, color: Color.red.opacity(0.85))
                drawChannel(ctx: ctx, bins: g, bw: bw, h: size.height, color: Color.green.opacity(0.85))
                drawChannel(ctx: ctx, bins: b, bw: bw, h: size.height, color: Color.blue.opacity(0.85))
            } else {
                drawChannel(ctx: ctx, bins: luma, bw: bw, h: size.height, color: Color.white.opacity(0.88))
            }
        }
        .background(Color.black.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.18), lineWidth: 0.7))
    }

    private func drawChannel(ctx: GraphicsContext, bins: [Double], bw: CGFloat, h: CGFloat, color: Color) {
        var p = Path()
        for i in 0..<min(64, bins.count) {
            let x = CGFloat(i) * bw
            let bh = max(1, CGFloat(min(1, bins[i])) * h)
            p.addRect(CGRect(x: x, y: h - bh, width: max(1, bw - 0.6), height: bh))
        }
        ctx.fill(p, with: .color(color))
    }
}
