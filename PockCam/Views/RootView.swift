import SwiftUI

struct RootView: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var colorways: ColorwayStore

    var body: some View {
        RootContent(settings: settings, colorways: colorways)
    }
}

private struct RootContent: View {
    private let settings: SettingsStore
    private let colorways: ColorwayStore
    @StateObject private var coordinator: CameraCoordinator

    @AppStorage("pockcam.onboarded.v1") private var onboarded = false
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeSheet: AppSheet?
    @State private var didBootstrap = false

    init(settings: SettingsStore, colorways: ColorwayStore) {
        self.settings = settings
        self.colorways = colorways
        _coordinator = StateObject(wrappedValue: CameraCoordinator(settings: settings, colorways: colorways))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if !onboarded {
                OnboardingView(onFinish: {
                    withAnimation {
                        onboarded = true
                    }
                    ensureBootstrap()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        consumePendingSnapIfNeeded()
                    }
                })
                .transition(.opacity)
                .zIndex(5)
            } else {
                MainCameraView(coordinator: coordinator, openSheet: { sheet in
                    coordinator.showControlPanel = false
                    coordinator.dismissReview()
                    activeSheet = sheet
                })
                .transition(.opacity)
            }

            // Toast banner
            if let toast = coordinator.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                    .padding(.horizontal, 28)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 54)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(80)
                    .allowsHitTesting(false)
            }

            // Non-blocking capture review card (avoid sheet stacking when opening Photo Lab)
            if onboarded, let record = coordinator.reviewRecord {
                CaptureReviewCard(
                    record: record,
                    onOpenLab: {
                        let id = record.id
                        coordinator.dismissReview()
                        activeSheet = .photoLab(id)
                    },
                    onDismiss: {
                        coordinator.dismissReview()
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 16)
                .padding(.bottom, 190)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .zIndex(40)
            }
        }
        .environmentObject(settings)
        .environmentObject(colorways)
        .onAppear {
            ensureBootstrap()
        }
        .onOpenURL { url in
            if !onboarded { onboarded = true }
            activeSheet = nil
            ensureBootstrap()
            coordinator.handleURL(url)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                consumePendingSnapIfNeeded()
                if onboarded { coordinator.refreshFeedback() }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .customize:
                CustomizeView()
                    .environmentObject(settings)
                    .environmentObject(colorways)
            case .gallery:
                GalleryView()
            case .settings:
                SettingsView(coordinator: coordinator)
                    .environmentObject(settings)
            case .styles:
                StyleBrowserView(coordinator: coordinator)
                    .environmentObject(settings)
            case .photoLab(let id):
                NavigationStack {
                    PhotoLabView(recordID: id)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func ensureBootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true
        coordinator.bootstrap()
    }

    private func consumePendingSnapIfNeeded() {
        guard PendingIntentRelay.shared.pendingSnap else { return }
        PendingIntentRelay.shared.pendingSnap = false
        if !onboarded { onboarded = true }
        activeSheet = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            coordinator.triggerShutter()
        }
    }
}

// MARK: - Capture Review Floating Card
struct CaptureReviewCard: View {
    let record: PhotoRecord
    var onOpenLab: () -> Void
    var onDismiss: () -> Void

    @ObservedObject private var lib = PhotoLibraryStore.shared
    @State private var thumb: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    if record.rawFileName != nil {
                        Text("RAW")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundColor(.black)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(Color(hex: "#FFD64A")))
                    }
                    Text(StyleLibrary.shared.style(for: record.recipe.styleID).name)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                }
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.8))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(white: 0.16))
                if let img = thumb {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: 156, height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture {
                FeedbackEngine.shared.click()
                onOpenLab()
            }

            HStack(spacing: 8) {
                Button(action: {
                    FeedbackEngine.shared.click()
                    onOpenLab()
                }) {
                    Text("Photo Lab")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity).frame(height: 30)
                        .background(Capsule().fill(Color(hex: "#67D5C3")))
                }
                .buttonStyle(.plain)

                Button {
                    FeedbackEngine.shared.click()
                    lib.saveEditedToPhotos(record: record) { _, _ in }
                } label: {
                    Image(systemName: "square.and.arrow.down.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 32, height: 30)
                        .background(Capsule().fill(Color.white.opacity(0.15)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .frame(width: 176)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.45))
                RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 1)
            }
        )
        .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
        .onAppear { loadThumb() }
        .onChange(of: lib.libraryRevision) { _ in loadThumb() }
    }

    private func loadThumb() {
        DispatchQueue.global(qos: .userInitiated).async {
            if let img = lib.cachedImage(for: record, maxDimension: 420) {
                DispatchQueue.main.async { thumb = img }
            }
        }
    }
}
