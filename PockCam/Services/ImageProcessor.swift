import Foundation
import CoreImage
import UIKit

final class ImageProcessor {
    static let shared = ImageProcessor()

    private let srgb: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private let context: CIContext
    private let renderQueue = DispatchQueue(label: "app.pockcam.imagerender", qos: .userInitiated)

    private init() {
        context = CIContext(options: [
            CIContextOption.workingColorSpace: srgb,
            CIContextOption.cacheIntermediates: false
        ])
    }

    private func applyFilter(_ name: String, to input: CIImage, params: [String: Any]) -> CIImage {
        guard let f = CIFilter(name: name) else { return input }
        f.setValue(input, forKey: "inputImage")
        for (k, v) in params {
            f.setValue(v, forKey: k)
        }
        return f.outputImage ?? input
    }

    private func originNormalized(_ image: CIImage) -> CIImage {
        let e = image.extent
        if e.origin == .zero { return image }
        return image.transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y))
    }

    private func cropAspect(_ image: CIImage, aspect: String) -> CIImage {
        guard aspect != "native" else { return image }
        let parts = aspect.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return image }
        let target = parts[0] / parts[1]
        let e = image.extent
        let current = e.width / e.height
        var cw = e.width, ch = e.height
        if current > target {
            cw = e.height * target
        } else {
            ch = e.width / target
        }
        let rect = CGRect(x: e.origin.x + (e.width - cw) / 2,
                          y: e.origin.y + (e.height - ch) / 2,
                          width: cw, height: ch).integral
        return image.cropped(to: rect)
    }

    private func applyGeometry(_ input: CIImage, recipe: EditRecipe) -> CIImage {
        var img = originNormalized(input)

        // Quarter-turn rotation (counterclockwise oriented angle)
        let q = ((recipe.rotationQuarter % 4) + 4) % 4
        if q != 0 {
            let angle = CGFloat(q) * (.pi / 2)
            let c = CGPoint(x: img.extent.midX, y: img.extent.midY)
            var t = CGAffineTransform(translationX: c.x, y: c.y)
                .rotated(by: angle)
                .translatedBy(x: -c.x, y: -c.y)
            img = originNormalized(img.transformed(by: t))
        }

        // Flips around center
        if recipe.flipH || recipe.flipV {
            let c = CGPoint(x: img.extent.midX, y: img.extent.midY)
            var t = CGAffineTransform(translationX: c.x, y: c.y)
            t = t.scaledBy(x: recipe.flipH ? -1 : 1, y: recipe.flipV ? -1 : 1)
            t = t.translatedBy(x: -c.x, y: -c.y)
            img = originNormalized(img.transformed(by: t))
        }

        // Straighten with inscribed-crop scaling so no empty corners appear
        if abs(recipe.straighten) > 0.01 {
            let rad = CGFloat(recipe.straighten * .pi / 180.0)
            let w = img.extent.width
            let h = img.extent.height
            let cosA = abs(cos(rad)), sinA = abs(sin(rad))
            let denom = cosA * cosA - sinA * sinA
            var factor: CGFloat = 1.0
            if denom > 0.05 {
                let iw = (w * cosA - h * sinA) / denom
                let ih = (h * cosA - w * sinA) / denom
                if iw > 1 && ih > 1 {
                    factor = max(iw / w, ih / h)
                    factor = max(1.0, factor)
                }
            }
            let c = CGPoint(x: img.extent.midX, y: img.extent.midY)
            var t = CGAffineTransform(translationX: c.x, y: c.y)
            t = t.rotated(by: rad)
            t = t.scaledBy(x: factor, y: factor)
            t = t.translatedBy(x: -c.x, y: -c.y)
            img = originNormalized(img.transformed(by: t))
            img = cropAspect(img, aspect: aspectStringForSize(img.extent.size))
        }

        return cropAspect(img, aspect: recipe.aspect)
    }

    private func aspectStringForSize(_ size: CGSize) -> String {
        // Keep straighten result close to original aspect by leaving native extent untouched
        return "native"
    }

    private func applyColor(_ input: CIImage, recipe: EditRecipe, style: FilmStyle) -> CIImage {
        var img = input
        let extent = input.extent

        if abs(recipe.exposure) > 0.005 {
            img = applyFilter("CIExposureAdjust", to: img, params: [
                "inputEV": NSNumber(value: Float(recipe.exposure))
            ])
        }

        // Temperature & tint via RGB channel gains
        if abs(recipe.warmth) > 0.005 || abs(recipe.tint) > 0.005 {
            let w = CGFloat(recipe.warmth * 0.18)
            let t = CGFloat(recipe.tint * 0.13)
            let rVec = CIVector(x: 1 + w - t * 0.25, y: 0, z: 0, w: 0)
            let gVec = CIVector(x: 0, y: 1 + t, z: 0, w: 0)
            let bVec = CIVector(x: 0, y: 0, z: 1 - w - t * 0.25, w: 0)
            img = applyFilter("CIColorMatrix", to: img, params: [
                "inputRVector": rVec, "inputGVector": gVec, "inputBVector": bVec,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ])
        }

        if abs(recipe.highlights) > 0.005 || abs(recipe.shadows) > 0.005 {
            let hi = max(0.4, min(1.8, 1.0 - recipe.highlights * 0.55))
            let sh = max(0.3, min(2.2, 1.0 + recipe.shadows * 0.85))
            img = applyFilter("CIHighlightShadowAdjust", to: img, params: [
                "inputHighlightAmount": NSNumber(value: Float(hi)),
                "inputShadowAmount": NSNumber(value: Float(sh))
            ])
        }

        if abs(recipe.contrast - 1.0) > 0.005 || abs(recipe.saturation - 1.0) > 0.005 {
            img = applyFilter("CIColorControls", to: img, params: [
                "inputContrast": NSNumber(value: Float(recipe.contrast)),
                "inputSaturation": NSNumber(value: Float(recipe.saturation)),
                "inputBrightness": NSNumber(value: Float(0.0))
            ])
        }

        // LUT 3D cube (exact same transform as live Metal preview)
        let alpha = max(0.0, min(1.0, recipe.intensity))
        if alpha > 0.002 && !style.isNeutral {
            let cube = StyleLibrary.shared.cubeLUT(for: style)
            if let lutFilter = CIFilter(name: "CIColorCubeWithColorSpace") {
                lutFilter.setValue(img, forKey: "inputImage")
                lutFilter.setValue(NSNumber(value: Float(cube.dimension)), forKey: "inputCubeDimension")
                lutFilter.setValue(cube.floatData, forKey: "inputCubeData")
                lutFilter.setValue(srgb, forKey: "inputColorSpace")
                if let graded = lutFilter.outputImage {
                    let gradedFitted = graded.cropped(to: extent)
                    if alpha < 0.998 {
                        let mask = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(alpha))).cropped(to: extent)
                        img = applyFilter("CIBlendWithAlphaMask", to: gradedFitted, params: [
                            "inputBackgroundImage": img,
                            "inputMaskImage": mask
                        ])
                    } else {
                        img = gradedFitted
                    }
                }
            }
        }

        // Film grain: gray-centered noise blended in Overlay mode (neutral = 0.5)
        if recipe.grainAmount > 0.01 {
            let g = CGFloat(min(1.0, recipe.grainAmount) * 0.42)
            if let noise = CIFilter(name: "CIRandomGenerator")?.outputImage?.cropped(to: extent) {
                let rVec = CIVector(x: g, y: 0, z: 0, w: 0)
                let bias = 0.5 - g * 0.5
                let noiseGray = applyFilter("CIColorMatrix", to: noise, params: [
                    "inputRVector": rVec, "inputGVector": rVec, "inputBVector": rVec,
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                    "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
                ]).cropped(to: extent)
                img = applyFilter("CIOverlayBlendMode", to: img, params: [
                    "inputImage": noiseGray,
                    "inputBackgroundImage": img
                ]).cropped(to: extent)
            }
        }

        if recipe.vignetteAmount > 0.01 {
            let v = CGFloat(min(1.0, recipe.vignetteAmount))
            let r = max(extent.width, extent.height) * CGFloat(0.85 - v * 0.22)
            let intensity = 0.4 + v * 2.2
            img = applyFilter("CIVignette", to: img, params: [
                "inputCenter": CIVector(x: extent.midX, y: extent.midY),
                "inputRadius": NSNumber(value: Float(r)),
                "inputIntensity": NSNumber(value: Float(intensity))
            ]).cropped(to: extent)
        }

        if recipe.sharpen > 0.01 {
            img = applyFilter("CIUnsharpMask", to: img, params: [
                "inputRadius": NSNumber(value: 1.5),
                "inputIntensity": NSNumber(value: Float(recipe.sharpen))
            ]).cropped(to: extent)
        }

        return img.cropped(to: extent)
    }

    func renderCGImage(originalURL: URL, recipe: EditRecipe, maxDimension: CGFloat? = nil) -> CGImage? {
        guard let raw = CIImage(contentsOf: originalURL, options: [.applyOrientationProperty: true]) else { return nil }
        return renderCGImage(ciImage: raw, recipe: recipe, maxDimension: maxDimension)
    }

    func renderCGImage(ciImage raw: CIImage, recipe: EditRecipe, maxDimension: CGFloat? = nil) -> CGImage? {
        var img = originNormalized(raw)
        if let maxDim = maxDimension {
            let longSide = max(img.extent.width, img.extent.height)
            if longSide > maxDim, longSide > 0 {
                let s = maxDim / longSide
                img = img.transformed(by: CGAffineTransform(scaleX: s, y: s))
            }
        }
        img = applyGeometry(img, recipe: recipe)
        let style = StyleLibrary.shared.style(for: recipe.styleID)
        let final = applyColor(img, recipe: recipe, style: style)
        return context.createCGImage(final, from: final.extent.integral, format: .RGBA8, colorSpace: srgb)
    }

    func renderJPEGData(originalURL: URL, recipe: EditRecipe, maxDimension: CGFloat? = nil, quality: CGFloat = 0.94) -> Data? {
        guard let cg = renderCGImage(originalURL: originalURL, recipe: recipe, maxDimension: maxDimension) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: quality)
    }

    func renderThumbnail(originalURL: URL, recipe: EditRecipe, maxDimension: CGFloat = 500) -> UIImage? {
        guard let cg = renderCGImage(originalURL: originalURL, recipe: recipe, maxDimension: maxDimension) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Transform preview shader applies before LUT — used by Photo Lab only via full CI pipeline.
    func ciImage(from data: Data) -> CIImage? {
        CIImage(data: data, options: [.applyOrientationProperty: true])
    }
}

private extension FilmStyle {
    var isNeutral: Bool {
        id == "standard" && abs(contrast - 1) < 0.001 && abs(saturation - 1) < 0.001 &&
        abs(warmth) < 0.001 && abs(tint) < 0.001 && lift < 0.001
    }
}
