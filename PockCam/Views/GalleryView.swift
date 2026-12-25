import SwiftUI

struct GalleryView: View {
    @ObservedObject private var lib = PhotoLibraryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var filterMode = 0 // 0 all, 1 favorites, 2 RAW

    private let cols = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    private var filtered: [PhotoRecord] {
        switch filterMode {
        case 1: return lib.records.filter { $0.isFavorite }
        case 2: return lib.records.filter { $0.rawFileName != nil }
        default: return lib.records
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(white: 0.06).ignoresSafeArea()

                VStack(spacing: 0) {
                    Picker("筛选", selection: $filterMode) {
                        Text("全部 \(lib.records.count)").tag(0)
                        Text("收藏 \(lib.favoriteCount)").tag(1)
                        Text("RAW \(lib.records.filter { $0.rawFileName != nil }.count)").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    if filtered.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Image(systemName: filterMode == 1 ? "heart" : "camera.fill")
                                .font(.system(size: 40))
                                .foregroundColor(.white.opacity(0.3))
                            Text(filterMode == 1 ? "还没有收藏的照片" : "还没有作品，去按下快门吧")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white.opacity(0.55))
                            Text("所有原图与配方都保存在本机 App 内，支持非破坏性随时重调。")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.35))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 40)
                        }
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: cols, spacing: 3) {
                                ForEach(filtered) { rec in
                                    NavigationLink {
                                        PhotoLabView(recordID: rec.id)
                                    } label: {
                                        GalleryThumb(record: rec)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("作品库 · Photo Lab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct GalleryThumb: View {
    let record: PhotoRecord
    @ObservedObject private var lib = PhotoLibraryStore.shared
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(Color(white: 0.14))
                .aspectRatio(1, contentMode: .fill)
                .overlay(
                    Group {
                        if let img = image {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                        } else {
                            ProgressView().tint(.white.opacity(0.5))
                        }
                    }
                )
                .clipped()

            HStack(spacing: 4) {
                if record.isFavorite {
                    Image(systemName: "heart.fill").font(.system(size: 10)).foregroundColor(Color(hex: "#FF6B81"))
                }
                if record.rawFileName != nil {
                    Text("RAW").font(.system(size: 8, weight: .heavy)).foregroundColor(.black)
                        .padding(.horizontal, 4).padding(.vertical, 2).background(Color(hex: "#FFD64A"))
                }
            }
            .padding(6)
            .shadow(radius: 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
        .task(id: lib.libraryRevision) {
            if image == nil {
                let rec = record
                let key = lib.cachedKey(for: rec, maxDimension: 320)
                DispatchQueue.global(qos: .userInitiated).async {
                    if let rendered = lib.cachedImage(for: rec, maxDimension: 320) {
                        lib.cacheImage(rendered, forKey: key)
                        DispatchQueue.main.async { image = rendered }
                    }
                }
            } else {
                // Refresh on edits
                let rec = record
                DispatchQueue.global(qos: .userInitiated).async {
                    if let rendered = lib.cachedImage(for: rec, maxDimension: 320) {
                        DispatchQueue.main.async { image = rendered }
                    }
                }
            }
        }
    }
}
