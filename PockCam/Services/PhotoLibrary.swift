import Foundation
import UIKit
import Photos
import UniformTypeIdentifiers

final class PhotoLibraryStore: ObservableObject {
    static let shared = PhotoLibraryStore()

    @Published private(set) var records: [PhotoRecord] = []
    @Published var libraryRevision: Int = 0
    @Published var totalShutterCount: Int = 0
    @Published var favoriteCount: Int = 0
    @Published var lastShotDates: [String] = [] // yyyy-MM-dd strings for streaks

    let dataRoot: URL
    let originalsDir: URL
    let renderedDir: URL
    let rawDir: URL
    private let indexURL: URL

    private let ioQueue = DispatchQueue(label: "app.pockcam.photostore", qos: .userInitiated)
    private let imageCache = NSCache<NSString, UIImage>()
    private let exifFormatter: ISO8601DateFormatter = ISO8601DateFormatter()

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dataRoot = docs.appendingPathComponent("PockCamData", isDirectory: true)
        originalsDir = dataRoot.appendingPathComponent("Originals", isDirectory: true)
        renderedDir = dataRoot.appendingPathComponent("Rendered", isDirectory: true)
        rawDir = dataRoot.appendingPathComponent("RAW", isDirectory: true)
        indexURL = dataRoot.appendingPathComponent("index.json")

        for d in [dataRoot, originalsDir, renderedDir, rawDir] {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            excludeFromBackup(d)
        }
        loadIndex()
        loadStats()
    }

    private func excludeFromBackup(_ url: URL) {
        var u = url
        var vals = URLResourceValues()
        vals.isExcludedFromBackup = true
        try? u.setResourceValues(vals)
    }

    func originalURL(for record: PhotoRecord) -> URL {
        originalsDir.appendingPathComponent("\(record.baseName).jpg")
    }

    func rawURL(for record: PhotoRecord) -> URL? {
        guard let name = record.rawFileName else { return nil }
        return rawDir.appendingPathComponent(name)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let items = try? JSONDecoder().decode([PhotoRecord].self, from: data) else {
            records = []
            return
        }
        records = items.sorted { $0.createdAt > $1.createdAt }
    }

    private func persistIndex() {
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func loadStats() {
        let d = UserDefaults.standard
        totalShutterCount = d.integer(forKey: "pockcam.stat.shutter")
        favoriteCount = d.integer(forKey: "pockcam.stat.fav")
        lastShotDates = d.stringArray(forKey: "pockcam.stat.days") ?? []
    }

    private func recordShutterStats(on date: Date) {
        let d = UserDefaults.standard
        totalShutterCount += 1
        let day = dayString(date)
        if !lastShotDates.contains(day) {
            lastShotDates.append(day)
            if lastShotDates.count > 400 { lastShotDates.removeFirst(lastShotDates.count - 400) }
        }
        d.set(totalShutterCount, forKey: "pockcam.stat.shutter")
        d.set(lastShotDates, forKey: "pockcam.stat.days")
    }

    var currentStreakDays: Int {
        let set = Set(lastShotDates)
        let cal = Calendar.current
        var cursor = Date()
        var streak = 0
        if !set.contains(dayString(cursor)) {
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        while set.contains(dayString(cursor)) {
            streak += 1
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        return streak
    }

    // MARK: - Capture ingest
    func ingest(jpegData: Data,
                rawData: Data?,
                recipe: EditRecipe,
                autoSavePhotos: Bool,
                completion: ((PhotoRecord?) -> Void)? = nil) {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let now = Date()
            let base = "PC_" + self.fileStamp(now) + "_" + String(UUID().uuidString.prefix(5))
            let origURL = self.originalsDir.appendingPathComponent("\(base).jpg")

            // Save full-resolution oriented master (normalized orientation for non-destructive editing)
            if let cg = ImageProcessor.shared.renderCGImage(
                ciImage: CIImage(data: jpegData, options: [.applyOrientationProperty: true]) ?? CIImage(data: jpegData)!,
                recipe: EditRecipe(),
                maxDimension: nil
            ), let cleanJPG = UIImage(cgImage: cg).jpegData(compressionQuality: 0.97) {
                try? cleanJPG.write(to: origURL, options: .atomic)
            } else {
                try? jpegData.write(to: origURL, options: .atomic)
            }

            var rawName: String?
            if let rawData = rawData {
                let rn = "\(base).dng"
                try? rawData.write(to: self.rawDir.appendingPathComponent(rn), options: .atomic)
                rawName = rn
            }

            var w = 0, h = 0
            if let ci = CIImage(contentsOf: origURL, options: [.applyOrientationProperty: true]) {
                w = Int(ci.extent.width); h = Int(ci.extent.height)
            }

            let record = PhotoRecord(
                id: UUID(),
                createdAt: now,
                baseName: base,
                rawFileName: rawName,
                assetLocalIdentifier: nil,
                isFavorite: false,
                recipe: recipe,
                width: w,
                height: h
            )

            let finalJPG = ImageProcessor.shared.renderJPEGData(originalURL: origURL, recipe: recipe) ?? jpegData
            try? finalJPG.write(to: self.renderedDir.appendingPathComponent("\(base).jpg"), options: .atomic)

            self.imageCache.setObject(UIImage(data: finalJPG) ?? UIImage(), forKey: "\(record.id.uuidString)_full" as NSString)

            DispatchQueue.main.async {
                self.records.insert(record, at: 0)
                self.persistIndex()
                self.recordShutterStats(on: now)
                self.libraryRevision &+= 1
                self.objectWillChange.send()

                if autoSavePhotos {
                    self.saveToSystemPhotos(jpegData: finalJPG, rawData: rawData, recordID: record.id)
                }
                completion?(record)
            }
        }
    }

    private func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f.string(from: date)
    }

    private func saveToSystemPhotos(jpegData: Data, rawData: Data?, recordID: UUID) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else { return }
            var createdLocalID: String?
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                createdLocalID = req.placeholderForCreatedAsset?.localIdentifier
                if let rawData = rawData {
                    let opts = PHAssetResourceCreationOptions()
                    opts.uniformTypeIdentifier = UTType(filenameExtension: "dng")?.identifier ?? "com.adobe.raw-image"
                    opts.originalFilename = "\(recordID.uuidString.prefix(8)).dng"
                    req.addResource(with: .photo, data: rawData, options: opts)
                    let altOpts = PHAssetResourceCreationOptions()
                    altOpts.originalFilename = "rendered.jpg"
                    req.addResource(with: .alternatePhoto, data: jpegData, options: altOpts)
                } else {
                    let opts = PHAssetResourceCreationOptions()
                    opts.originalFilename = "PockCam_\(Int(Date().timeIntervalSince1970)).jpg"
                    req.addResource(with: .photo, data: jpegData, options: opts)
                }
            }) { success, _ in
                guard success, let self = self else { return }
                // Try to remember local identifier if read access exists; otherwise leave nil.
                DispatchQueue.main.async {
                    if let idx = self.records.firstIndex(where: { $0.id == recordID }) {
                        self.records[idx].assetLocalIdentifier = createdLocalID
                        self.persistIndex()
                        self.objectWillChange.send()
                    }
                }
            }
        }
    }

    // MARK: - Images
    func cachedImage(for record: PhotoRecord, maxDimension: CGFloat = 1600) -> UIImage? {
        let key = "\(record.id.uuidString)_\(Int(maxDimension))_\(self.recipeSignature(record.recipe))" as NSString
        if let img = imageCache.object(forKey: key) { return img }
        let url = originalURL(for: record)
        return ImageProcessor.shared.renderThumbnail(originalURL: url, recipe: record.recipe, maxDimension: maxDimension)
    }

    func cachedKey(for record: PhotoRecord, maxDimension: CGFloat) -> String {
        "\(record.id.uuidString)_\(Int(maxDimension))_\(recipeSignature(record.recipe))"
    }

    func cacheImage(_ image: UIImage, forKey key: String) {
        imageCache.setObject(image, forKey: key as NSString)
    }

    func fullImage(for record: PhotoRecord) -> UIImage? {
        let url = originalURL(for: record)
        return ImageProcessor.shared.renderThumbnail(originalURL: url, recipe: record.recipe, maxDimension: 4000)
    }

    func recipeSignature(_ r: EditRecipe) -> String {
        "\(r.styleID)|\(Int(r.intensity*100))|\(Int(r.exposure*100))|\(Int(r.contrast*100))|\(Int(r.saturation*100))|\(Int(r.warmth*100))|\(Int(r.tint*100))|\(Int(r.highlights*100))|\(Int(r.shadows*100))|\(Int(r.grainAmount*100))|\(Int(r.vignetteAmount*100))|\(r.aspect)|\(Int(r.straighten*10))|\(r.rotationQuarter)|\(r.flipH)|\(r.flipV)"
    }

    // MARK: - Editing
    func updateRecipe(_ recipe: EditRecipe, for id: UUID, persistRender: Bool = true) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        records[idx].recipe = recipe
        persistIndex()
        libraryRevision &+= 1
        objectWillChange.send()

        if persistRender {
            let rec = records[idx]
            let orig = originalURL(for: rec)
            ioQueue.async { [weak self] in
                guard let self = self else { return }
                if let data = ImageProcessor.shared.renderJPEGData(originalURL: orig, recipe: recipe) {
                    try? data.write(to: self.renderedDir.appendingPathComponent("\(rec.baseName).jpg"), options: .atomic)
                }
            }
        }
    }

    func toggleFavorite(_ id: UUID) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        records[idx].isFavorite.toggle()
        if records[idx].isFavorite { favoriteCount += 1 }
        UserDefaults.standard.set(favoriteCount, forKey: "pockcam.stat.fav")
        persistIndex()
        objectWillChange.send()
    }

    func deleteRecord(_ id: UUID, alsoFromSystemPhotos: Bool = false, completion: ((Bool) -> Void)? = nil) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else {
            completion?(false)
            return
        }
        let rec = records[idx]
        records.remove(at: idx)
        persistIndex()
        libraryRevision &+= 1
        objectWillChange.send()

        try? FileManager.default.removeItem(at: originalURL(for: rec))
        try? FileManager.default.removeItem(at: renderedDir.appendingPathComponent("\(rec.baseName).jpg"))
        if let rawURL = rawURL(for: rec) { try? FileManager.default.removeItem(at: rawURL) }

        if alsoFromSystemPhotos, let localID = rec.assetLocalIdentifier {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil)
            if fetched.count > 0 {
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.deleteAssets(fetched)
                }) { ok, _ in
                    DispatchQueue.main.async { completion?(ok) }
                }
                return
            }
        }
        completion?(true)
    }

    // MARK: - Export
    func exportData(for record: PhotoRecord, completion: @escaping (URL?, URL?) -> Void) {
        let orig = originalURL(for: record)
        let recipe = record.recipe
        let rawU = rawURL(for: record)
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let tmpDir = FileManager.default.temporaryDirectory
            let jpgURL = tmpDir.appendingPathComponent("\(record.baseName)_edited.jpg")
            if let data = ImageProcessor.shared.renderJPEGData(originalURL: orig, recipe: recipe, quality: 0.96) {
                try? data.write(to: jpgURL, options: .atomic)
            }
            DispatchQueue.main.async {
                completion(FileManager.default.fileExists(atPath: jpgURL.path) ? jpgURL : nil, rawU)
            }
        }
    }

    func saveEditedToPhotos(record: PhotoRecord, completion: @escaping (Bool, String) -> Void) {
        let orig = originalURL(for: record)
        let recipe = record.recipe
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let data = ImageProcessor.shared.renderJPEGData(originalURL: orig, recipe: recipe, quality: 0.96)
            DispatchQueue.main.async {
                guard let data = data else {
                    completion(false, "图像渲染失败")
                    return
                }
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    guard status == .authorized || status == .limited else {
                        DispatchQueue.main.async { completion(false, "未获得相册写入权限，请在系统设置中允许") }
                        return
                    }
                    PHPhotoLibrary.shared().performChanges({
                        let req = PHAssetCreationRequest.forAsset()
                        req.addResource(with: .photo, data: data, options: nil)
                    }) { ok, err in
                        DispatchQueue.main.async {
                            if ok {
                                completion(true, "已导出修好的成片到系统相册")
                            } else {
                                completion(false, err?.localizedDescription ?? "保存失败")
                            }
                        }
                    }
                }
            }
        }
    }

    func loadRenderedOrOriginal(for record: PhotoRecord) -> UIImage? {
        let rendered = renderedDir.appendingPathComponent("\(record.baseName).jpg")
        if let data = try? Data(contentsOf: rendered), let img = UIImage(data: data) {
            return img
        }
        return fullImage(for: record)
    }
}
