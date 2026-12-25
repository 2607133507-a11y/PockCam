import Foundation
import AppIntents

struct PockCamSnapIntent: AppIntent {
    static var title: LocalizedStringResource = "PockCam 打开并拍一张"
    static var description = IntentDescription("立即打开 PockCam 玩具相机并触发一次快门。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingIntentRelay.shared.pendingSnap = true
        return .result()
    }
}

struct PockCamOpenIntent: AppIntent {
    static var title: LocalizedStringResource = "打开 PockCam 相机"
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        return .result()
    }
}

final class PendingIntentRelay {
    static let shared = PendingIntentRelay()
    var pendingSnap = false
    private init() {}
}
