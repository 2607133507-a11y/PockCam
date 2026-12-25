import Foundation
import Metal
import MetalKit
import CoreVideo
import SwiftUI
import UIKit

struct PreviewParams {
    var styleID: String = "standard"
    var intensity: Float = 1.0
    var naturalColor: Bool = false
    var cropAspect: Float = 0
    var mirrorX: Bool = false
    var peaking: Bool = false
    var peakingColorIndex: Int = 0
    var zebra: Bool = false
    var zebraThreshold: Float = 0.95
}

struct PreviewUniforms {
    var cropAspect: Float
    var mirrorX: Float
    var intensity: Float
    var grain: Float
    var vignette: Float
    var time: Float
    var peaking: Float
    var peakingColorR: Float
    var peakingColorG: Float
    var peakingColorB: Float
    var zebra: Float
    var zebraThreshold: Float
    var texAspect: Float
    var lutDim: Float
}

private let previewShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct PreviewUniforms {
    float cropAspect;
    float mirrorX;
    float intensity;
    float grain;
    float vignette;
    float time;
    float peaking;
    float peakingColorR;
    float peakingColorG;
    float peakingColorB;
    float zebra;
    float zebraThreshold;
    float texAspect;
    float lutDim;
};

struct VSOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VSOut previewVS(uint vid [[vertex_id]]) {
    float2 positions[4] = { float2(-1,1), float2(1,1), float2(-1,-1), float2(1,-1) };
    float2 uvs[4] = { float2(0,0), float2(1,0), float2(0,1), float2(1,1) };
    VSOut out;
    out.pos = float4(positions[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

float lumaOf(float3 c) {
    return dot(c, float3(0.2126, 0.7152, 0.0722));
}

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

fragment float4 previewFS(VSOut in [[stage_in]],
                          texture2d<float> tex [[texture(0)]],
                          texture3d<float> lut [[texture(1)]],
                          constant PreviewUniforms &u [[buffer(0)]]) {
    sampler s(address::clamp_to_edge, filter::linear);
    sampler ls(address::clamp_to_edge, filter::linear);

    float2 uv = in.uv;
    if (u.mirrorX > 0.5) { uv.x = 1.0 - uv.x; }

    float effAspect = u.cropAspect > 0.01 ? u.cropAspect : u.texAspect;
    float2 sizeUV = float2(1.0, 1.0);
    if (effAspect > u.texAspect) {
        sizeUV.y = u.texAspect / effAspect;
    } else {
        sizeUV.x = effAspect / u.texAspect;
    }
    float2 originUV = (1.0 - sizeUV) * 0.5;
    float2 suv = originUV + uv * sizeUV;

    float3 base = tex.sample(s, suv).rgb;
    float3 color = base;

    if (u.intensity > 0.002) {
        float n = max(2.0, u.lutDim);
        float3 tc = clamp(base, 0.0, 1.0) * ((n - 1.0) / n) + (0.5 / n);
        float3 graded = lut.sample(ls, tc).rgb;
        float a = clamp(u.intensity, 0.0, 1.0);
        color = mix(base, graded, a);
    }

    if (u.peaking > 0.5) {
        float2 stepUV = float2(2.5 / 1920.0, 2.5 / 2560.0);
        float l0 = lumaOf(tex.sample(s, suv + float2(stepUV.x, 0)).rgb);
        float l1 = lumaOf(tex.sample(s, suv - float2(stepUV.x, 0)).rgb);
        float l2 = lumaOf(tex.sample(s, suv + float2(0, stepUV.y)).rgb);
        float l3 = lumaOf(tex.sample(s, suv - float2(0, stepUV.y)).rgb);
        float gx = l0 - l1;
        float gy = l2 - l3;
        float edge = sqrt(gx * gx + gy * gy);
        if (edge > 0.11) {
            float3 pc = float3(u.peakingColorR, u.peakingColorG, u.peakingColorB);
            color = mix(color, pc, clamp((edge - 0.08) * 3.4, 0.0, 0.92));
        }
    }

    if (u.zebra > 0.5) {
        float l = lumaOf(color);
        if (l > u.zebraThreshold) {
            float stripe = fract((in.pos.x + in.pos.y) * 0.075 - u.time * 0.6);
            color = stripe < 0.5 ? float3(1.0, 1.0, 1.0) : float3(0.08, 0.08, 0.08);
        }
    }

    if (u.grain > 0.005) {
        float n = hash21(in.pos.xy + float2(fract(u.time * 13.7) * 311.0, fract(u.time * 7.3) * 197.0)) - 0.5;
        color += n * u.grain * 0.075;
    }

    if (u.vignette > 0.005) {
        float2 d = (in.uv - 0.5) * float2(1.15, 1.15);
        float r = length(d);
        color *= 1.0 - u.vignette * clamp(pow(r * 1.45, 2.0), 0.0, 0.75);
    }

    return float4(clamp(color, 0.0, 1.0), 1.0);
}
"""

final class PreviewRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var textureCache: CVMetalTextureCache?

    private let texLock = NSLock()
    private var cvTexture: CVMetalTexture?
    private var mtlTexture: MTLTexture?
    private var texAspect: Float = 0.75
    private var lastAspectPublish: CFAbsoluteTime = 0

    private let paramLock = NSLock()
    private var params = PreviewParams()
    private var currentLUT: MTLTexture?
    private var currentLUTDim: Float = 32
    private var currentLUTStyleID: String = ""

    weak var previewView: MTKView?

    init?(metalDevice device: MTLDevice) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue

        do {
            let lib = try device.makeLibrary(source: previewShaderSource, options: nil)
            guard let vs = lib.makeFunction(name: "previewVS"),
                  let fs = lib.makeFunction(name: "previewFS") else { return nil }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vs
            desc.fragmentFunction = fs
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.pipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            return nil
        }

        super.init()
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        self.textureCache = cache
    }

    func update(params: PreviewParams) {
        paramLock.lock()
        self.params = params
        paramLock.unlock()
    }

    func render(pixelBuffer: CVPixelBuffer) {
        guard let textureCache = textureCache else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width > 0, height > 0 else { return }

        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            width,
            height,
            0,
            &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex = cvTex, let mtlTex = CVMetalTextureGetTexture(cvTex) else { return }

        let newAspect = Float(width) / Float(height)
        texLock.lock()
        self.cvTexture = cvTex
        self.mtlTexture = mtlTex
        self.texAspect = newAspect
        texLock.unlock()

        let now = CFAbsoluteTimeGetCurrent()
        if now - lastAspectPublish > 0.5 {
            lastAspectPublish = now
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if abs(Double(CameraEngine.shared.previewAspect) - Double(newAspect)) > 0.01 {
                    CameraEngine.shared.previewAspect = CGFloat(newAspect)
                }
            }
        }
    }

    private func ensureLUT(styleID: String) {
        if currentLUT != nil && currentLUTStyleID == styleID { return }
        let style = StyleLibrary.shared.style(for: styleID)
        let cube = StyleLibrary.shared.cubeLUT(for: style)
        if let t = cube.metalTexture(device: device) {
            currentLUT = t
            currentLUTDim = Float(cube.dimension)
            currentLUTStyleID = styleID
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        texLock.lock()
        let mtlTex = self.mtlTexture
        let aspect = self.texAspect
        texLock.unlock()

        paramLock.lock()
        let p = params
        paramLock.unlock()

        guard let drawable = view.currentDrawable else { return }
        ensureLUT(styleID: p.styleID)
        guard let lut = currentLUT else { return }

        let style = StyleLibrary.shared.style(for: p.styleID)
        let peakColors: [(Float, Float, Float)] = [
            (0.2, 1.0, 0.35), (1.0, 0.85, 0.1), (1.0, 0.2, 0.2), (0.2, 0.95, 1.0)
        ]
        let pc = peakColors[max(0, min(peakColors.count - 1, p.peakingColorIndex))]

        let lutIntensity: Float = p.naturalColor ? 0.0 : p.intensity
        let grain: Float = p.naturalColor ? 0 : Float(style.grain)
        let vignette: Float = p.naturalColor ? 0 : Float(style.vignette)

        var u = PreviewUniforms(
            cropAspect: p.cropAspect,
            mirrorX: p.mirrorX ? 1 : 0,
            intensity: lutIntensity,
            grain: grain,
            vignette: vignette,
            time: Float(Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)),
            peaking: p.peaking ? 1 : 0,
            peakingColorR: pc.0, peakingColorG: pc.1, peakingColorB: pc.2,
            zebra: p.zebra ? 1 : 0,
            zebraThreshold: p.zebraThreshold,
            texAspect: aspect,
            lutDim: currentLUTDim
        )

        guard let cmd = queue.makeCommandBuffer(),
              let rpd = view.currentRenderPassDescriptor else { return }
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)
        rpd.colorAttachments[0].storeAction = .store

        if let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) {
            enc.setRenderPipelineState(pipeline)
            if let mtlTex = mtlTex {
                enc.setFragmentTexture(mtlTex, index: 0)
            } else {
                // Bind LUT to texture 0 too just in case no frame arrived yet (draw skipped below)
            }
            enc.setFragmentTexture(lut, index: 1)
            enc.setFragmentBytes(&u, length: MemoryLayout<PreviewUniforms>.stride, index: 0)
            if mtlTex != nil {
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
            enc.endEncoding()
        }
        cmd.present(drawable)
        cmd.commit()
    }
}

struct MetalPreviewView: UIViewRepresentable {
    @ObservedObject var engine: CameraEngine
    var params: PreviewParams

    func makeCoordinator() -> PreviewRenderer? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return PreviewRenderer(metalDevice: device)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm
        view.backgroundColor = UIColor.black
        view.isOpaque = true
        view.contentMode = .scaleAspectFill
        view.isUserInteractionEnabled = false
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.preferredFramesPerSecond = 30

        if let renderer = context.coordinator {
            view.delegate = renderer
            renderer.previewView = view
            renderer.update(params: params)
            engine.frameHandler = { [weak renderer] pb in
                renderer?.render(pixelBuffer: pb)
            }
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.preferredFramesPerSecond = 30
        context.coordinator?.update(params: params)
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: PreviewRenderer?) {
        coordinator?.previewView = nil
    }
}

// MARK: - Viewfinder Touch Gesture Layer (tap focus, pinch zoom, long-press AE/AF lock, two-finger tap grid)
struct ViewfinderGestureLayer: UIViewRepresentable {
    var onTap: (CGPoint) -> Void
    var onLongPress: (CGPoint) -> Void
    var onPinch: (CGFloat, Bool) -> Void   // scale, isFinal
    var onTwoFingerTap: () -> Void

    final class GestureView: UIView, UIGestureRecognizerDelegate {
        var onTap: (CGPoint) -> Void = { _ in }
        var onLongPress: (CGPoint) -> Void = { _ in }
        var onPinch: (CGFloat, Bool) -> Void = { _, _ in }
        var onTwoFingerTap: () -> Void = {}

        private var tapGR: UITapGestureRecognizer!
        private var twoFingerGR: UITapGestureRecognizer!
        private var longPressGR: UILongPressGestureRecognizer!
        private var pinchGR: UIPinchGestureRecognizer!
        private var startPinchZoom: Double = 1.0
        private var engine: CameraEngine { CameraEngine.shared }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = true

            tapGR = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tapGR.numberOfTouchesRequired = 1
            tapGR.numberOfTapsRequired = 1

            twoFingerGR = UITapGestureRecognizer(target: self, action: #selector(handleTwoFinger(_:)))
            twoFingerGR.numberOfTouchesRequired = 2
            twoFingerGR.numberOfTapsRequired = 1

            longPressGR = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            longPressGR.minimumPressDuration = 0.55
            longPressGR.numberOfTouchesRequired = 1

            pinchGR = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))

            addGestureRecognizer(tapGR)
            addGestureRecognizer(twoFingerGR)
            addGestureRecognizer(longPressGR)
            addGestureRecognizer(pinchGR)

            tapGR.require(toFail: twoFingerGR)
            tapGR.require(toFail: longPressGR)

            for gr in [tapGR, twoFingerGR, longPressGR, pinchGR] as [UIGestureRecognizer] {
                gr.delegate = self
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            if (gestureRecognizer == pinchGR && other == longPressGR) ||
               (gestureRecognizer == longPressGR && other == pinchGR) {
                return false
            }
            return true
        }

        @objc private func handleTap(_ gr: UITapGestureRecognizer) {
            let p = gr.location(in: self)
            let norm = CGPoint(x: p.x / max(1, bounds.width), y: p.y / max(1, bounds.height))
            onTap(norm)
        }

        @objc private func handleTwoFinger(_ gr: UITapGestureRecognizer) {
            onTwoFingerTap()
        }

        @objc private func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            guard gr.state == .began else { return }
            let p = gr.location(in: self)
            let norm = CGPoint(x: p.x / max(1, bounds.width), y: p.y / max(1, bounds.height))
            onLongPress(norm)
        }

        @objc private func handlePinch(_ gr: UIPinchGestureRecognizer) {
            if gr.state == .began {
                startPinchZoom = engine.currentZoom
            }
            if gr.state == .began || gr.state == .changed {
                let target = startPinchZoom * Double(gr.scale)
                engine.setZoom(target)
            }
        }
    }

    func makeUIView(context: Context) -> GestureView {
        let v = GestureView()
        return v
    }

    func updateUIView(_ uiView: GestureView, context: Context) {
        uiView.onTap = onTap
        uiView.onLongPress = onLongPress
        uiView.onPinch = onPinch
        uiView.onTwoFingerTap = onTwoFingerTap
    }
}
