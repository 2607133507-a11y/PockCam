import SwiftUI

// MARK: - Large Horizontal Knurled Top Dial with Gear Teeth
struct KnurledTopDial: View {
    var color: RGBAColor
    var lightX: Double
    var lightY: Double
    var dynamicLight: Bool
    var onStep: (Int) -> Void
    var onTapLabel: () -> Void
    var readoutText: String

    @State private var accumulatedDrag: CGFloat = 0
    @State private var phase: CGFloat = 0
    @State private var isTouching = false
    @State private var readoutVisible = false
    @State private var hideWorkItem: DispatchWorkItem?

    var body: some View {
        VStack(spacing: 4) {
            // Floating value readout while dialing
            ZStack {
                if readoutVisible || isTouching {
                    Text(readoutText)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.76)))
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .frame(height: 26)

            // Wheel assembly
            ZStack {
                // Gear teeth bottom row (visible below wheel drum)
                Canvas { ctx, size in
                    let toothCount = 30
                    let toothW = size.width / CGFloat(toothCount)
                    for i in 0..<toothCount {
                        let x = CGFloat(i) * toothW
                        var p = Path()
                        p.move(to: CGPoint(x: x + 1.0, y: size.height - 13))
                        p.addLine(to: CGPoint(x: x + toothW - 1.0, y: size.height - 13))
                        p.addLine(to: CGPoint(x: x + toothW - 0.5, y: size.height))
                        p.addLine(to: CGPoint(x: x + 0.5, y: size.height))
                        p.closeSubpath()
                        ctx.fill(p, with: .color(Color(uiColor: color.darkenForTeeth(lightX: lightX).uiColor)))
                    }
                }

                // Main ribbed drum
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(uiColor: color.uiColor))
                    .overlay(
                        Canvas { ctx, size in
                            let spacing: CGFloat = 6.0
                            let count = Int(size.width / spacing) + 4
                            let shift = phase.truncatingRemainder(dividingBy: spacing)
                            for i in -2..<count {
                                let baseX = CGFloat(i) * spacing - shift
                                let cx = (baseX + spacing * 0.5) / size.width
                                // Cylindrical shading: darker at edges, brighter near light
                                let cyl = sin(max(0, min(1, cx)) * .pi)
                                let lx = dynamicLight ? (0.5 + lightX * 0.35) : 0.36
                                let spec = max(0, 1 - abs(cx - lx) * 2.4)
                                let shade = 0.62 + 0.25 * cyl + 0.22 * spec

                                // Ridge strip
                                let ridgeRect = CGRect(x: baseX, y: 0, width: spacing * 0.66, height: size.height)
                                let ridgeColor = Color(red: color.r * shade + 0.03 * spec,
                                                      green: color.g * shade + 0.03 * spec,
                                                      blue: color.b * shade + 0.03 * spec)
                                ctx.fill(Path(ridgeRect), with: .color(ridgeColor))

                                // Dark groove
                                let grooveRect = CGRect(x: baseX + spacing * 0.66, y: 0, width: spacing * 0.34, height: size.height)
                                ctx.fill(Path(grooveRect), with: .color(Color.black.opacity(color.isDark ? 0.55 : 0.36)))

                                // Thin bright ridge edge
                                let edgeRect = CGRect(x: baseX, y: 2, width: 1, height: size.height - 4)
                                ctx.fill(Path(edgeRect), with: .color(Color.white.opacity(color.isDark ? 0.14 : 0.26)))
                            }

                            // Top face bevel highlight band
                            let topBand = Path(roundedRect: CGRect(x: 2, y: 1, width: size.width - 4, height: size.height * 0.27), cornerRadius: 8)
                            ctx.fill(topBand, with: .color(Color.white.opacity(color.isDark ? 0.12 : 0.20)))

                            // Bottom shadow lip
                            let botBand = Path(CGRect(x: 0, y: size.height - 9, width: size.width, height: 9))
                            ctx.fill(botBand, with: .color(Color.black.opacity(0.28)))
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(LinearGradient(colors: [Color.white.opacity(0.36), Color.white.opacity(0.04), Color.black.opacity(0.4)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.3)
                    )
                    .padding(.bottom, 11)
                    .padding(.horizontal, 2)
            }
            .frame(height: 64)
            .shadow(color: Color.black.opacity(0.42), radius: isTouching ? 6 : 11, x: dynamicLight ? CGFloat(-lightX * 3) : 0, y: isTouching ? 3 : 7)
            .scaleEffect(isTouching ? 0.97 : 1.0, anchor: .center)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isTouching)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        isTouching = true
                        showReadoutTemporarily()
                        let dx = value.translation.width - accumulatedDrag
                        accumulatedDrag = value.translation.width
                        let stepWidth: CGFloat = 13
                        // Smooth visual phase follows finger continuously
                        phase = (phase - dx).truncatingRemainder(dividingBy: 600)
                        if abs(value.translation.width) > 2 {
                            let stepsFloat = value.translation.width / stepWidth
                            // Use discrete trigger based on accumulated unwrapped delta
                        }
                        // Track discrete steps via separate accumulator
                        stepAccumulator += dx
                        while stepAccumulator >= stepWidth {
                            stepAccumulator -= stepWidth
                            onStep(1)
                        }
                        while stepAccumulator <= -stepWidth {
                            stepAccumulator += stepWidth
                            onStep(-1)
                        }
                    }
                    .onEnded { _ in
                        isTouching = false
                        accumulatedDrag = 0
                        stepAccumulator = 0
                        showReadoutTemporarily()
                    }
            )
            .onTapGesture {
                onTapLabel()
            }
        }
        .frame(width: 146)
    }

    @State private var stepAccumulator: CGFloat = 0

    private func showReadoutTemporarily() {
        readoutVisible = true
        hideWorkItem?.cancel()
        let item = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.25)) {
                readoutVisible = false
            }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: item)
    }
}

private extension RGBAColor {
    func darkenForTeeth(lightX: Double) -> RGBAColor {
        adjusted(lightness: -0.32)
    }
}

// MARK: - Vertical Knurled Wheel (side pad)
struct VerticalKnurledWheel: View {
    var color: RGBAColor
    var valueText: String
    var onStep: (Int) -> Void
    var onTap: () -> Void

    @State private var phase: CGFloat = 0
    @State private var dragAcc: CGFloat = 0
    @State private var active = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color(uiColor: color.uiColor))
                .overlay(
                    Canvas { ctx, size in
                        let spacing: CGFloat = 7
                        let shift = phase.truncatingRemainder(dividingBy: spacing)
                        var i: CGFloat = -2
                        while i < size.height / spacing + 3 {
                            let y = i * spacing - shift
                            let bar = CGRect(x: 2, y: y, width: size.width - 4, height: spacing * 0.6)
                            let shade = 0.68 + 0.25 * (1 - abs(y / size.height - 0.35))
                            let c = Color(red: color.r * shade, green: color.g * shade, blue: color.b * shade)
                            ctx.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(c))
                            ctx.fill(Path(CGRect(x: 2, y: y + spacing * 0.6, width: size.width - 4, height: spacing * 0.4)),
                                     with: .color(Color.black.opacity(color.isDark ? 0.5 : 0.32)))
                            i += 1
                        }
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(LinearGradient(colors: [Color.white.opacity(0.3), Color.clear, Color.black.opacity(0.35)],
                                               startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
                )
                .shadow(color: Color.black.opacity(0.38), radius: active ? 5 : 10, y: active ? 3 : 6)

            if active {
                Text(valueText)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { v in
                    active = true
                    let dy = v.translation.height - dragAcc
                    dragAcc = v.translation.height
                    phase = (phase + dy).truncatingRemainder(dividingBy: 500)
                    stepAcc += -dy
                    while stepAcc >= 14 {
                        stepAcc -= 14
                        onStep(1)
                    }
                    while stepAcc <= -14 {
                        stepAcc += 14
                        onStep(-1)
                    }
                }
                .onEnded { _ in
                    active = false
                    dragAcc = 0
                    stepAcc = 0
                }
        )
        .onTapGesture(perform: onTap)
    }

    @State private var stepAcc: CGFloat = 0
}

// MARK: - Chrome Sphere Button (front/back flip, just like the metal ball on the body)
struct ChromeSphereButton: View {
    var action: () -> Void
    @State private var pressed = false

    var body: some View {
        Button {
            pressed = true
            FeedbackEngine.shared.click()
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pressed = false }
        } label: {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white, Color(white: 0.88), Color(white: 0.55), Color(white: 0.78), Color(white: 0.22)],
                        center: UnitPoint(x: 0.32, y: 0.26),
                        startRadius: 2,
                        endRadius: 30
                    )
                )
                .overlay(
                    Circle()
                        .fill(
                            LinearGradient(colors: [Color.blue.opacity(0.12), Color.clear, Color.purple.opacity(0.12)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                )
                .overlay(
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color.black.opacity(0.62))
                )
                .overlay(Circle().stroke(Color.white.opacity(0.65), lineWidth: 0.8))
                .shadow(color: Color.black.opacity(0.45), radius: pressed ? 4 : 9, y: pressed ? 2 : 5)
                .scaleEffect(pressed ? 0.9 : 1)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Crosshair Shutter Icon (matches the + cross reticle in original)
struct CrosshairReticle: View {
    var color: Color
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .stroke(color, lineWidth: max(2, s * 0.085))
                    .frame(width: s * 0.62, height: s * 0.62)
                Path { p in
                    let mid = s / 2
                    let rOuter = s * 0.48
                    p.move(to: CGPoint(x: mid, y: mid - rOuter))
                    p.addLine(to: CGPoint(x: mid, y: mid + rOuter))
                    p.move(to: CGPoint(x: mid - rOuter, y: mid))
                    p.addLine(to: CGPoint(x: mid + rOuter, y: mid))
                }
                .stroke(color, style: StrokeStyle(lineWidth: max(2.2, s * 0.085), lineCap: .round))
            }
            .frame(width: s, height: s)
        }
    }
}
