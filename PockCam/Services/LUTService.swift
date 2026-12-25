import Foundation
import Metal
import CoreImage
import UIKit

final class CubeLUT {
    let dimension: Int
    let floatData: Data   // RGBA Float32, r fastest then g then b (Core Image)
    let uint8Data: Data   // RGBA UInt8 (Metal rgba8Unorm)
    var mtlTexture: MTLTexture?

    init(dimension: Int, floatData: Data, uint8Data: Data) {
        self.dimension = dimension
        self.floatData = floatData
        self.uint8Data = uint8Data
    }

    func metalTexture(device: MTLDevice) -> MTLTexture? {
        if let t = mtlTexture { return t }
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba8Unorm
        desc.width = dimension
        desc.height = dimension
        desc.depth = dimension
        desc.mipmapLevelCount = 1
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        uint8Data.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            tex.replace(
                region: MTLRegionMake3D(0, 0, 0, dimension, dimension, dimension),
                mipmapLevel: 0,
                slice: 0,
                withBytes: ptr,
                bytesPerRow: dimension * 4,
                bytesPerImage: dimension * dimension * 4
            )
        }
        mtlTexture = tex
        return tex
    }
}

final class StyleLibrary: ObservableObject {
    static let shared = StyleLibrary()

    @Published private(set) var customStyles: [FilmStyle] = []

    private var cache: [String: CubeLUT] = [:]
    private let cacheLock = NSLock()
    private let lutDir: URL
    private let indexURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        lutDir = docs.appendingPathComponent("PockCamData/ImportedLUTs", isDirectory: true)
        indexURL = lutDir.appendingPathComponent("custom_styles.json")
        try? FileManager.default.createDirectory(at: lutDir, withIntermediateDirectories: true)
        loadCustomIndex()
    }

    var allStyles: [FilmStyle] {
        FilmStyle.builtIn + customStyles
    }

    func style(for id: String) -> FilmStyle {
        allStyles.first(where: { $0.id == id }) ?? FilmStyle.standard
    }

    private func loadCustomIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let items = try? JSONDecoder().decode([FilmStyle].self, from: data) else { return }
        customStyles = items
    }

    private func saveCustomIndex() {
        if let data = try? JSONEncoder().encode(customStyles) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    @discardableResult
    func importCubeFile(at sourceURL: URL) -> (Bool, String) {
        let needsScope = sourceURL.startAccessingSecurityScopedResource()
        defer { if needsScope { sourceURL.stopAccessingSecurityScopedResource() } }

        guard let text = try? String(contentsOf: sourceURL, encoding: .utf8) ??
                (try? String(contentsOf: sourceURL, encoding: .ascii)) else {
            return (false, "无法读取 .cube 文件（请确认是文本格式 LUT）")
        }

        let id = "cube_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10)
        let fileName = "\(id).cube"
        let dest = lutDir.appendingPathComponent(fileName)
        do {
            try text.write(to: dest, atomically: true, encoding: .utf8)
        } catch {
            return (false, "保存 LUT 失败：\(error.localizedDescription)")
        }

        guard let parsed = parseCubeFile(text: text) else {
            try? FileManager.default.removeItem(at: dest)
            return (false, "解析失败：文件里没找到有效的 LUT_3D_SIZE 数据")
        }

        let cleanName = sourceURL.deletingPathExtension().lastPathComponent
        let tints = [RGBAColor(hex: "#4EA8DE"), RGBAColor(hex: "#D96C47"), RGBAColor(hex: "#67C58B"), RGBAColor(hex: "#A77BE8")]
        let pick = tints[abs(id.hashValue) % tints.count]
        var style = FilmStyle(
            id: String(id),
            name: cleanName,
            zhName: "自定义 LUT",
            badgeHex: pick.hexString,
            orbHex: "#FFFFFF",
            contrast: 1.0, saturation: 1.0, warmth: 0, tint: 0, lift: 0,
            grain: 0.08, vignette: 0.06,
            isCustomCube: true, cubeFileName: fileName, cubeDimension: parsed.dimension
        )
        style.grain = 0.06
        customStyles.append(style)
        saveCustomIndex()
        cacheLock.lock()
        cache[style.id] = parsed
        cacheLock.unlock()
        return (true, "已导入「\(cleanName)」")
    }

    func removeCustomStyle(_ style: FilmStyle) {
        customStyles.removeAll { $0.id == style.id }
        if let f = style.cubeFileName {
            try? FileManager.default.removeItem(at: lutDir.appendingPathComponent(f))
        }
        cacheLock.lock()
        cache.removeValue(forKey: style.id)
        cacheLock.unlock()
        saveCustomIndex()
    }

    func cubeLUT(for style: FilmStyle) -> CubeLUT {
        cacheLock.lock()
        if let cached = cache[style.id] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        var result: CubeLUT?
        if style.isCustomCube, let file = style.cubeFileName,
           let text = try? String(contentsOf: lutDir.appendingPathComponent(file), encoding: .utf8) {
            result = parseCubeFile(text: text)
        }
        if result == nil {
            result = generateProceduralCube(style: style, dimension: 32)
        }
        let cube = result!
        cacheLock.lock()
        cache[style.id] = cube
        cacheLock.unlock()
        return cube
    }

    // MARK: - Math
    private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    private func clamp01(_ x: Float) -> Float { max(0, min(1, x)) }

    private func sCurve(_ x: Float, contrast: Float) -> Float {
        let k = max(0.2, contrast)
        let denom = tanh(Double(k) * 0.8)
        let v = tanh(Double((x - 0.5) * k) * 1.6) / (denom == 0 ? 1 : denom)
        return Float(0.5 + 0.5 * v)
    }

    private func applyTransform(_ r: Float, _ g: Float, _ b: Float, style: FilmStyle) -> (Float, Float, Float) {
        var rr = clamp01(r), gg = clamp01(g), bb = clamp01(b)
        let l0 = 0.2126 * rr + 0.7152 * gg + 0.0722 * bb
        if style.monoMix > 0 {
            rr = mix(rr, l0, style.monoMix)
            gg = mix(gg, l0, style.monoMix)
            bb = mix(bb, l0, style.monoMix)
        }

        rr = sCurve(rr, contrast: style.contrast)
        gg = sCurve(gg, contrast: style.contrast)
        bb = sCurve(bb, contrast: style.contrast)

        // Warmth / tint
        rr += style.warmth * 0.13
        bb -= style.warmth * 0.13
        gg += style.tint * 0.09
        rr -= style.tint * 0.03
        bb -= style.tint * 0.03

        // Saturation
        let l1 = 0.2126 * rr + 0.7152 * gg + 0.0722 * bb
        rr = l1 + (rr - l1) * style.saturation
        gg = l1 + (gg - l1) * style.saturation
        bb = l1 + (bb - l1) * style.saturation

        // Black lift
        let lift = max(0, min(0.22, style.lift))
        rr = lift + (1 - lift) * rr
        gg = lift + (1 - lift) * gg
        bb = lift + (1 - lift) * bb

        // Split toning
        let lum = clamp01(0.2126 * rr + 0.7152 * gg + 0.0722 * bb)
        let sw = (1 - lum) * (1 - lum)
        let hw = lum * lum
        if style.shadowTint.count == 3 {
            rr += style.shadowTint[0] * sw
            gg += style.shadowTint[1] * sw
            bb += style.shadowTint[2] * sw
        }
        if style.highlightTint.count == 3 {
            rr += style.highlightTint[0] * hw
            gg += style.highlightTint[1] * hw
            bb += style.highlightTint[2] * hw
        }
        return (clamp01(rr), clamp01(gg), clamp01(bb))
    }

    func generateProceduralCube(style: FilmStyle, dimension: Int) -> CubeLUT {
        let n = dimension
        var floats = [Float](repeating: 0, count: n * n * n * 4)
        var bytes = [UInt8](repeating: 0, count: n * n * n * 4)
        let inv = Float(1.0 / Double(n - 1))
        var idx = 0
        for bi in 0..<n {
            let b = Float(bi) * inv
            for gi in 0..<n {
                let g = Float(gi) * inv
                for ri in 0..<n {
                    let r = Float(ri) * inv
                    let (tr, tg, tb) = applyTransform(r, g, b, style: style)
                    floats[idx] = tr
                    floats[idx + 1] = tg
                    floats[idx + 2] = tb
                    floats[idx + 3] = 1.0
                    bytes[idx] = UInt8(max(0, min(255, Int((tr * 255).rounded()))))
                    bytes[idx + 1] = UInt8(max(0, min(255, Int((tg * 255).rounded()))))
                    bytes[idx + 2] = UInt8(max(0, min(255, Int((tb * 255).rounded()))))
                    bytes[idx + 3] = 255
                    idx += 4
                }
            }
        }
        return CubeLUT(
            dimension: n,
            floatData: floats.withUnsafeBytes { Data($0) },
            uint8Data: bytes.withUnsafeBytes { Data($0) }
        )
    }

    private func parseCubeFile(text: String) -> CubeLUT? {
        var size3D = 0
        var size1D = 0
        var domainMin: [Float] = [0, 0, 0]
        var domainMax: [Float] = [1, 1, 1]
        var rgbEntries: [(Float, Float, Float)] = []

        text.enumerateLines { rawLine, _ in
            let line = rawLine.split(separator: "#", maxSplits: 1).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if line.isEmpty { return }
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard !parts.isEmpty else { return }
            let key = parts[0].uppercased()
            if key == "LUT_3D_SIZE", parts.count >= 2, let n = Int(parts[1]) {
                size3D = n
            } else if key == "LUT_1D_SIZE", parts.count >= 2, let n = Int(parts[1]) {
                size1D = n
            } else if key == "DOMAIN_MIN", parts.count >= 4 {
                domainMin = parts[1...3].compactMap { Float($0) }
            } else if key == "DOMAIN_MAX", parts.count >= 4 {
                domainMax = parts[1...3].compactMap { Float($0) }
            } else if let r = Float(parts[0]) {
                if parts.count >= 3, let g = Float(parts[1]), let b = Float(parts[2]) {
                    rgbEntries.append((r, g, b))
                }
            }
        }

        func norm(_ v: Float, axis: Int) -> Float {
            let lo = domainMin.count > axis ? domainMin[axis] : 0
            let hi = domainMax.count > axis ? domainMax[axis] : 1
            if abs(hi - lo) < 1e-6 { return v }
            return max(0, min(1, (v - lo) / (hi - lo)))
        }

        if size3D >= 2 && size3D <= 128 && rgbEntries.count >= size3D * size3D * size3D {
            let n = size3D
            let count = n * n * n * 4
            var floats = [Float](repeating: 0, count: count)
            var bytes = [UInt8](repeating: 0, count: n * n * n * 4)
            for i in 0..<(n * n * n) {
                let e = rgbEntries[i]
                let r = norm(e.0, axis: 0), g = norm(e.1, axis: 1), b = norm(e.2, axis: 2)
                let f = i * 4
                floats[f] = r; floats[f + 1] = g; floats[f + 2] = b; floats[f + 3] = 1
                bytes[f] = UInt8((r * 255).rounded())
                bytes[f + 1] = UInt8((g * 255).rounded())
                bytes[f + 2] = UInt8((b * 255).rounded())
                bytes[f + 3] = 255
            }
            return CubeLUT(dimension: n, floatData: floats.withUnsafeBytes { Data($0) }, uint8Data: bytes.withUnsafeBytes { Data($0) })
        }

        if size1D >= 2 && size1D <= 4096 && rgbEntries.count >= size1D {
            // Convert 1D LUT into 3D cube by channel-independent mapping
            let n1 = size1D
            let n3 = 32
            let inv3 = 1.0 / Float(n3 - 1)
            func sample1D(_ v: Float) -> Float {
                let pos = max(0, min(Float(n1 - 1), v * Float(n1 - 1)))
                let i0 = Int(pos.rounded(.down))
                let i1 = min(n1 - 1, i0 + 1)
                let f = pos - Float(i0)
                return norm(rgbEntries[i0].0, axis: 0) * (1 - f) + norm(rgbEntries[i1].0, axis: 0) * f
            }
            func sample1DG(_ v: Float) -> Float {
                let pos = max(0, min(Float(n1 - 1), v * Float(n1 - 1)))
                let i0 = Int(pos.rounded(.down))
                let i1 = min(n1 - 1, i0 + 1)
                let f = pos - Float(i0)
                return norm(rgbEntries[i0].1, axis: 1) * (1 - f) + norm(rgbEntries[i1].1, axis: 1) * f
            }
            func sample1DB(_ v: Float) -> Float {
                let pos = max(0, min(Float(n1 - 1), v * Float(n1 - 1)))
                let i0 = Int(pos.rounded(.down))
                let i1 = min(n1 - 1, i0 + 1)
                let f = pos - Float(i0)
                return norm(rgbEntries[i0].2, axis: 2) * (1 - f) + norm(rgbEntries[i1].2, axis: 2) * f
            }
            var floats = [Float](repeating: 0, count: n3 * n3 * n3 * 4)
            var bytes = [UInt8](repeating: 0, count: n3 * n3 * n3 * 4)
            var idx = 0
            for bi in 0..<n3 {
                for gi in 0..<n3 {
                    for ri in 0..<n3 {
                        let r = sample1D(Float(ri) * inv3)
                        let g = sample1DG(Float(gi) * inv3)
                        let b = sample1DB(Float(bi) * inv3)
                        floats[idx] = r; floats[idx + 1] = g; floats[idx + 2] = b; floats[idx + 3] = 1
                        bytes[idx] = UInt8((r * 255).rounded())
                        bytes[idx + 1] = UInt8((g * 255).rounded())
                        bytes[idx + 2] = UInt8((b * 255).rounded())
                        bytes[idx + 3] = 255
                        idx += 4
                    }
                }
            }
            return CubeLUT(dimension: n3, floatData: floats.withUnsafeBytes { Data($0) }, uint8Data: bytes.withUnsafeBytes { Data($0) })
        }

        return nil
    }
}
