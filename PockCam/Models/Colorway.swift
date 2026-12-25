import Foundation
import SwiftUI
import UIKit

// MARK: - RGBA Color
struct RGBAColor: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 6 { s.append("FF") }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let rr = Double((value >> 24) & 0xFF) / 255.0
        let gg = Double((value >> 16) & 0xFF) / 255.0
        let bb = Double((value >> 8) & 0xFF) / 255.0
        let aa = Double(value & 0xFF) / 255.0
        self.init(r: rr, g: gg, b: bb, a: aa)
    }

    init(uiColor: UIColor) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(r: Double(r), g: Double(g), b: Double(b), a: Double(a))
    }

    var uiColor: UIColor {
        UIColor(red: r, green: g, blue: b, alpha: a)
    }

    var color: Color {
        Color(uiColor: uiColor)
    }

    var hexString: String {
        let ri = Int(max(0, min(255, (r * 255).rounded())))
        let gi = Int(max(0, min(255, (g * 255).rounded())))
        let bi = Int(max(0, min(255, (b * 255).rounded())))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    func adjusted(lightness delta: Double) -> RGBAColor {
        if delta >= 0 {
            return RGBAColor(r: r + (1 - r) * delta,
                             g: g + (1 - g) * delta,
                             b: b + (1 - b) * delta,
                             a: a)
        } else {
            let k = 1 + delta
            return RGBAColor(r: r * k, g: g * k, b: b * k, a: a)
        }
    }

    var isDark: Bool {
        (0.299 * r + 0.587 * g + 0.114 * b) < 0.52
    }
}

extension Color {
    init(hex: String) {
        self.init(uiColor: RGBAColor(hex: hex).uiColor)
    }
}

// MARK: - Customizable Parts
enum CameraPart: String, CaseIterable, Codable, Identifiable {
    case body = "Body"
    case top = "Top"
    case lens = "Lens"
    case buttons = "Buttons"
    case dial = "Dial"
    case flash = "Flash"
    case shutter = "Shutter"

    var id: String { rawValue }

    var zhName: String {
        switch self {
        case .body: return "机身外壳"
        case .top: return "顶盖饰板"
        case .lens: return "镜头外圈"
        case .buttons: return "按键组"
        case .dial: return "大拨轮"
        case .flash: return "闪光灯滑块"
        case .shutter: return "快门按钮"
        }
    }
}

// MARK: - Colorway
struct Colorway: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var body: RGBAColor
    var top: RGBAColor
    var lens: RGBAColor
    var buttons: RGBAColor
    var dial: RGBAColor
    var flash: RGBAColor
    var shutter: RGBAColor
    var lastUsed: Double
    var stickerIndex: Int // 0 none, 1 star, 2 bolt, 3 smile, 4 stripe, 5 heart

    init(id: UUID = UUID(),
         name: String,
         body: String,
         top: String,
         lens: String,
         buttons: String,
         dial: String,
         flash: String,
         shutter: String,
         lastUsed: Double = 0,
         stickerIndex: Int = 0) {
        self.id = id
        self.name = name
        self.body = RGBAColor(hex: body)
        self.top = RGBAColor(hex: top)
        self.lens = RGBAColor(hex: lens)
        self.buttons = RGBAColor(hex: buttons)
        self.dial = RGBAColor(hex: dial)
        self.flash = RGBAColor(hex: flash)
        self.shutter = RGBAColor(hex: shutter)
        self.lastUsed = lastUsed
        self.stickerIndex = stickerIndex
    }

    subscript(part: CameraPart) -> RGBAColor {
        get {
            switch part {
            case .body: return body
            case .top: return top
            case .lens: return lens
            case .buttons: return buttons
            case .dial: return dial
            case .flash: return flash
            case .shutter: return shutter
            }
        }
        set {
            switch part {
            case .body: body = newValue
            case .top: top = newValue
            case .lens: lens = newValue
            case .buttons: buttons = newValue
            case .dial: dial = newValue
            case .flash: flash = newValue
            case .shutter: shutter = newValue
            }
        }
    }

    func withPart(_ part: CameraPart, color: RGBAColor) -> Colorway {
        var c = self
        c[part] = color
        return c
    }
}

// MARK: - Palette & Store
final class ColorwayStore: ObservableObject {
    static let swatchPalette: [RGBAColor] = [
        RGBAColor(hex: "#E88EB1"), RGBAColor(hex: "#F1C643"), RGBAColor(hex: "#67D5C3"),
        RGBAColor(hex: "#7CC3E8"), RGBAColor(hex: "#C7B2E8"), RGBAColor(hex: "#EBD8B8"),
        RGBAColor(hex: "#E33B3B"), RGBAColor(hex: "#EF6C35"), RGBAColor(hex: "#556B42"),
        RGBAColor(hex: "#2F6BB3"), RGBAColor(hex: "#6D4BB5"), RGBAColor(hex: "#9A5B2F"),
        RGBAColor(hex: "#232427"), RGBAColor(hex: "#474A50"), RGBAColor(hex: "#C8CCD2"),
        RGBAColor(hex: "#F4F2EC")
    ]

    static let defaultPresets: [Colorway] = [
        Colorway(name: "Standard", body: "#232427", top: "#1C1D20", lens: "#2B2D32", buttons: "#2A2C30", dial: "#232427", flash: "#F1C643", shutter: "#202125"),
        Colorway(name: "Mint Volt", body: "#67D5C3", top: "#F1C643", lens: "#3A5A54", buttons: "#F1C643", dial: "#F1C643", flash: "#F1C643", shutter: "#F1C643"),
        Colorway(name: "Rose Pop", body: "#E88EB1", top: "#67D5C3", lens: "#4AA99B", buttons: "#E88EB1", dial: "#F1C643", flash: "#F5C93B", shutter: "#E88EB1"),
        Colorway(name: "Moss & Coast", body: "#4D6B48", top: "#A65E2E", lens: "#1F2E3D", buttons: "#3D5638", dial: "#2E5B9E", flash: "#9CC3FF", shutter: "#F1D442"),
        Colorway(name: "Dune Light", body: "#E9D5AE", top: "#C67A3B", lens: "#D96836", buttons: "#3A352F", dial: "#D96836", flash: "#F4C431", shutter: "#2C2A27"),
        Colorway(name: "Glacier", body: "#D9DEE5", top: "#23262B", lens: "#2F6FA8", buttons: "#D9DEE5", dial: "#2F6FA8", flash: "#4DA6FF", shutter: "#1F2937"),
        Colorway(name: "Magma", body: "#E34A3A", top: "#1E1E22", lens: "#FFCC33", buttons: "#E34A3A", dial: "#FFCC33", flash: "#FFCC33", shutter: "#FFCC33"),
        Colorway(name: "Ultraviolet", body: "#6D52B8", top: "#241E38", lens: "#E0B8FF", buttons: "#6D52B8", dial: "#E0B8FF", flash: "#A78BFA", shutter: "#C4B5FD"),
        Colorway(name: "Lemon Buzz", body: "#F2D43D", top: "#232427", lens: "#232427", buttons: "#232427", dial: "#232427", flash: "#FF6A2B", shutter: "#232427"),
        Colorway(name: "Klein", body: "#2454D6", top: "#F3EFE6", lens: "#FF7A2F", buttons: "#F3EFE6", dial: "#FF7A2F", flash: "#FFD84D", shutter: "#FF7A2F"),
        Colorway(name: "Concrete", body: "#8D9199", top: "#2B2D32", lens: "#C6CBD4", buttons: "#2B2D32", dial: "#C6CBD4", flash: "#FFD84D", shutter: "#C6CBD4"),
        Colorway(name: "Sakura Ink", body: "#222428", top: "#F2A7C3", lens: "#F2A7C3", buttons: "#F2A7C3", dial: "#F2A7C3", flash: "#FFD84D", shutter: "#F2A7C3")
    ]

    @Published var current: Colorway
    @Published var presets: [Colorway] = ColorwayStore.defaultPresets
    @Published var savedColorways: [Colorway] = []

    private let currentKey = "pockcam.colorway.current.v1"
    private let savedKey = "pockcam.colorway.saved.v1"

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: currentKey),
           let decoded = try? JSONDecoder().decode(Colorway.self, from: data) {
            self.current = decoded
        } else {
            self.current = ColorwayStore.defaultPresets[0]
        }
        if let data = defaults.data(forKey: savedKey),
           let decoded = try? JSONDecoder().decode([Colorway].self, from: data) {
            self.savedColorways = decoded
        }
    }

    func persist() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(current) {
            defaults.set(data, forKey: currentKey)
        }
        if let data = try? JSONEncoder().encode(savedColorways) {
            defaults.set(data, forKey: savedKey)
        }
    }

    func apply(_ colorway: Colorway) {
        var c = colorway
        c.lastUsed = Date().timeIntervalSince1970
        current = c
        if let idx = presets.firstIndex(where: { $0.name == c.name }) {
            presets[idx].lastUsed = c.lastUsed
        }
        persist()
    }

    func updatePart(_ part: CameraPart, color: RGBAColor) {
        current[part] = color
        current.lastUsed = Date().timeIntervalSince1970
        if let idx = presets.firstIndex(where: { $0.name == current.name }) {
            presets[idx][part] = color
            presets[idx].lastUsed = current.lastUsed
        }
        persist()
    }

    func setSticker(_ index: Int) {
        current.stickerIndex = index
        persist()
    }

    func resetCurrentPart(_ part: CameraPart) {
        if let preset = presets.first(where: { $0.name == current.name }) {
            current[part] = preset[part]
        } else {
            current[part] = ColorwayStore.defaultPresets[0][part]
        }
        persist()
    }

    var sortedPresets: [Colorway] {
        presets.enumerated().sorted { lhs, rhs in
            if lhs.element.lastUsed != rhs.element.lastUsed {
                return lhs.element.lastUsed > rhs.element.lastUsed
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    func saveCurrentAsFavorite() {
        var c = current
        c.id = UUID()
        if let idx = savedColorways.firstIndex(where: { $0.name == c.name }) {
            c.name = "\(c.name) \(savedColorways.count + 1)"
            savedColorways.insert(c, at: max(0, idx))
        } else {
            savedColorways.insert(c, at: 0)
        }
        persist()
    }

    func shareCode(for colorway: Colorway) -> String {
        guard let data = try? JSONEncoder().encode(colorway) else { return "" }
        let base = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "PC1.\(base)"
    }

    func shareLink(for colorway: Colorway) -> URL? {
        let code = shareCode(for: colorway)
        var comps = URLComponents(string: "pockcam://skin")
        comps?.queryItems = [URLQueryItem(name: "code", value: code)]
        return comps?.url
    }

    @discardableResult
    func importCode(_ raw: String) -> Bool {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: s), url.scheme == "pockcam",
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let val = comps.queryItems?.first(where: { $0.name == "code" })?.value {
            s = val
        }
        guard s.hasPrefix("PC1.") else { return false }
        var b64 = String(s.dropFirst(4))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64.append("=") }
        guard let data = Data(base64Encoded: b64),
              var decoded = try? JSONDecoder().decode(Colorway.self, from: data) else { return false }
        decoded.id = UUID()
        decoded.lastUsed = Date().timeIntervalSince1970
        current = decoded
        savedColorways.insert(decoded, at: 0)
        persist()
        return true
    }
}

