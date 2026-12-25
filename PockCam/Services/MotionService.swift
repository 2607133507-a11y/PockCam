import Foundation
import CoreMotion
import SwiftUI

final class MotionService: ObservableObject {
    static let shared = MotionService()

    private let manager = CMMotionManager()
    private let queue = OperationQueue()

    @Published var lightX: Double = 0.0      // -1...1 light horizontal offset
    @Published var lightY: Double = -0.4     // -1...1 light vertical offset
    @Published var levelAngle: Double = 0.0  // roll degrees for horizon indicator
    @Published var levelPitch: Double = 0.0
    @Published var tiltX: Double = 0.0       // -1...1 device rotation input for 3D rig
    @Published var tiltY: Double = 0.0

    var dynamicLightingEnabled = true

    private init() {
        queue.name = "app.pockcam.motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
    }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self = self, let motion = motion else { return }
            let roll = motion.attitude.roll
            let pitch = motion.attitude.pitch
            let g = motion.gravity

            // Horizon roll angle (0 = level)
            var horizon = atan2(g.x, g.y)
            // Normalize angle around portrait-up
            if horizon > .pi { horizon -= 2 * .pi }

            DispatchQueue.main.async {
                if self.dynamicLightingEnabled {
                    self.lightX = max(-1, min(1, sin(roll) * 1.2))
                    self.lightY = max(-1, min(1, -cos(pitch) * 0.5 + 0.4))
                }
                self.levelAngle = horizon * 180 / .pi
                self.levelPitch = pitch * 180 / .pi
                self.tiltX = max(-1, min(1, g.x * 1.6))
                self.tiltY = max(-1, min(1, (g.z + 0.85) * 2.5))
            }
        }
    }

    func stop() {
        if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
        }
    }
}
