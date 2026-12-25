import Foundation

struct FilmStyle: Codable, Equatable, Identifiable {
    var id: String
    var name: String          // English name displayed on dial / badge
    var zhName: String
    var badgeHex: String
    var orbHex: String
    var contrast: Float
    var saturation: Float
    var warmth: Float         // -1...1
    var tint: Float           // -1...1 (+ = green, - = magenta)
    var lift: Float           // black lift 0...0.2
    var shadowTint: [Float]   // [r,g,b] additive
    var highlightTint: [Float]
    var monoMix: Float        // 0...1
    var grain: Float          // 0...1
    var vignette: Float       // 0...1
    var isCustomCube: Bool
    var cubeFileName: String?
    var cubeDimension: Int

    init(id: String, name: String, zhName: String, badgeHex: String, orbHex: String,
         contrast: Float, saturation: Float, warmth: Float, tint: Float, lift: Float,
         shadowTint: [Float] = [0, 0, 0], highlightTint: [Float] = [0, 0, 0],
         monoMix: Float = 0, grain: Float = 0, vignette: Float = 0,
         isCustomCube: Bool = false, cubeFileName: String? = nil, cubeDimension: Int = 32) {
        self.id = id
        self.name = name
        self.zhName = zhName
        self.badgeHex = badgeHex
        self.orbHex = orbHex
        self.contrast = contrast
        self.saturation = saturation
        self.warmth = warmth
        self.tint = tint
        self.lift = lift
        self.shadowTint = shadowTint
        self.highlightTint = highlightTint
        self.monoMix = monoMix
        self.grain = grain
        self.vignette = vignette
        self.isCustomCube = isCustomCube
        self.cubeFileName = cubeFileName
        self.cubeDimension = cubeDimension
    }

    static let standard = FilmStyle(
        id: "standard", name: "Standard", zhName: "原色",
        badgeHex: "#3A3F46", orbHex: "#FFFFFF",
        contrast: 1.0, saturation: 1.0, warmth: 0, tint: 0, lift: 0, grain: 0, vignette: 0
    )

    static let builtIn: [FilmStyle] = [
        standard,
        FilmStyle(id: "cinematic", name: "Cinematic", zhName: "电影青橙",
                  badgeHex: "#2D6A7C", orbHex: "#F29E4C",
                  contrast: 1.12, saturation: 0.88, warmth: -0.02, tint: 0.01, lift: 0.03,
                  shadowTint: [-0.03, 0.025, 0.045], highlightTint: [0.05, 0.02, -0.035],
                  grain: 0.16, vignette: 0.22),
        FilmStyle(id: "portra", name: "Portra 160", zhName: "奶油人像",
                  badgeHex: "#D5A98B", orbHex: "#FFE5C9",
                  contrast: 0.94, saturation: 0.90, warmth: 0.06, tint: 0.02, lift: 0.06,
                  shadowTint: [-0.01, 0.02, 0.01], highlightTint: [0.04, 0.02, 0.0],
                  grain: 0.20, vignette: 0.08),
        FilmStyle(id: "gold200", name: "Gold 200", zhName: "金胶暖阳",
                  badgeHex: "#D9941A", orbHex: "#FFE066",
                  contrast: 1.06, saturation: 1.05, warmth: 0.12, tint: -0.01, lift: 0.02,
                  shadowTint: [0.01, 0.0, -0.02], highlightTint: [0.07, 0.035, -0.04],
                  grain: 0.23, vignette: 0.14),
        FilmStyle(id: "chrome", name: "Chrome", zhName: "反转正片",
                  badgeHex: "#2453A6", orbHex: "#E6F0FF",
                  contrast: 1.24, saturation: 1.22, warmth: -0.01, tint: -0.01, lift: 0.0,
                  shadowTint: [0, 0.005, 0.03], highlightTint: [0.02, 0.02, 0],
                  grain: 0.11, vignette: 0.20),
        FilmStyle(id: "vista", name: "Vista Air", zhName: "日系清透",
                  badgeHex: "#5FA8C9", orbHex: "#DFF6FF",
                  contrast: 0.97, saturation: 0.96, warmth: -0.05, tint: -0.02, lift: 0.05,
                  shadowTint: [-0.015, 0.025, 0.04], highlightTint: [0.02, 0.03, 0.03],
                  grain: 0.16, vignette: 0.06),
        FilmStyle(id: "noir", name: "Silver Noir", zhName: "银盐黑白",
                  badgeHex: "#4A4A4E", orbHex: "#ECECEF",
                  contrast: 1.24, saturation: 0.0, warmth: 0.02, tint: 0, lift: 0.015,
                  shadowTint: [0.0, 0.0, 0.0], highlightTint: [0.01, 0.008, 0],
                  monoMix: 1.0, grain: 0.32, vignette: 0.26),
        FilmStyle(id: "retro74", name: "Retro 74", zhName: "七十年代",
                  badgeHex: "#B45A38", orbHex: "#F4B266",
                  contrast: 0.92, saturation: 0.82, warmth: 0.10, tint: 0.06, lift: 0.08,
                  shadowTint: [0.03, 0.0, 0.025], highlightTint: [0.05, 0.025, -0.04],
                  grain: 0.26, vignette: 0.24),
        FilmStyle(id: "mintsoda", name: "Mint Soda", zhName: "薄荷气泡",
                  badgeHex: "#5CC5AE", orbHex: "#E4FFF7",
                  contrast: 0.98, saturation: 0.86, warmth: -0.03, tint: -0.06, lift: 0.06,
                  shadowTint: [-0.02, 0.04, 0.025], highlightTint: [0.0, 0.025, 0.02],
                  grain: 0.13, vignette: 0.08),
        FilmStyle(id: "midnight", name: "Midnight", zhName: "冷调夜行",
                  badgeHex: "#2A2F6E", orbHex: "#6FE7F5",
                  contrast: 1.10, saturation: 1.05, warmth: -0.07, tint: 0.02, lift: 0.02,
                  shadowTint: [-0.04, 0.0, 0.07], highlightTint: [0.02, 0.015, 0.04],
                  grain: 0.20, vignette: 0.28),
        FilmStyle(id: "sepia", name: "Sepia", zhName: "暖棕旧照",
                  badgeHex: "#8C5B35", orbHex: "#EBCB98",
                  contrast: 1.04, saturation: 0.85, warmth: 0.18, tint: 0.05, lift: 0.07,
                  shadowTint: [0.03, 0.01, -0.02], highlightTint: [0.06, 0.03, -0.05],
                  monoMix: 0.92, grain: 0.24, vignette: 0.22),
        FilmStyle(id: "copper", name: "Copper", zhName: "琥珀戏剧",
                  badgeHex: "#8F3D2B", orbHex: "#FFAA33",
                  contrast: 1.18, saturation: 1.12, warmth: 0.08, tint: -0.03, lift: 0.01,
                  shadowTint: [-0.02, 0.02, 0.01], highlightTint: [0.06, 0.015, -0.03],
                  grain: 0.15, vignette: 0.18)
    ]
}
