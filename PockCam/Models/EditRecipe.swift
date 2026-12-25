import Foundation

struct EditRecipe: Codable, Equatable {
    var styleID: String = "standard"
    var intensity: Double = 1.0
    var exposure: Double = 0.0        // EV stops -2...+2
    var contrast: Double = 1.0        // 0.5...1.6
    var saturation: Double = 1.0      // 0...2
    var warmth: Double = 0.0          // -1...1
    var tint: Double = 0.0            // -1...1
    var highlights: Double = 0.0      // -1...1
    var shadows: Double = 0.0         // -1...1
    var grainAmount: Double = 0.0     // 0...1
    var vignetteAmount: Double = 0.0  // 0...1
    var sharpen: Double = 0.08        // 0...1
    var aspect: String = "native"     // native, 3:4, 4:3, 1:1, 16:9, 3:2, 2:3
    var straighten: Double = 0.0      // degrees -10...10
    var rotationQuarter: Int = 0      // 0...3 clockwise
    var flipH: Bool = false
    var flipV: Bool = false
}

struct PhotoRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var createdAt: Date
    var baseName: String
    var rawFileName: String?
    var assetLocalIdentifier: String?
    var isFavorite: Bool
    var recipe: EditRecipe
    var width: Int
    var height: Int
}
