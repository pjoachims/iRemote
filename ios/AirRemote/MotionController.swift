import Foundation
import CoreMotion
import CoreGraphics
import Combine

final class MotionController: ObservableObject {
    @Published var isActive: Bool = false {
        didSet {
            if isActive {
                start()
            } else {
                stop()
            }
        }
    }

    @Published var sensitivity: Double = 14.0
    @Published var deadzone: Double = 0.045
    @Published var invertX: Bool = false
    @Published var invertY: Bool = false
    @Published private(set) var liveDelta: CGSize = .zero

    var onDelta: ((Int, Int) -> Void)?

    private let motionManager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.airremote.motion"
        q.qualityOfService = .userInteractive
        return q
    }()

    private var residualX: Double = 0
    private var residualY: Double = 0

    var isAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    private func start() {
        guard motionManager.isDeviceMotionAvailable else { return }
        residualX = 0
        residualY = 0
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.process(motion)
        }
    }

    private func stop() {
        motionManager.stopDeviceMotionUpdates()
        residualX = 0
        residualY = 0
        DispatchQueue.main.async {
            self.liveDelta = .zero
        }
    }

    private func process(_ motion: CMDeviceMotion) {
        let r = motion.rotationRate
        let g = motion.gravity

        // Project angular velocity onto the gravity vector so turning left/right
        // works identically whether the phone is held flat or upright like a remote.
        // World-up is -g; clockwise turn (pointing right) is negative around -g => positive around +g.
        let rawYaw = r.x * g.x + r.y * g.y + r.z * g.z
        // Pitching top edge up is positive r.x => negative screen dy (up).
        let rawPitch = -r.x

        let yaw = applyDeadzoneAndCurve(rawYaw)
        let pitch = applyDeadzoneAndCurve(rawPitch)

        let dirX: Double = invertX ? -1.0 : 1.0
        let dirY: Double = invertY ? -1.0 : 1.0

        let fx = yaw * sensitivity * dirX
        let fy = pitch * sensitivity * dirY

        residualX += fx
        residualY += fy

        let dx = Int(residualX.rounded(.towardZero))
        let dy = Int(residualY.rounded(.towardZero))

        residualX -= Double(dx)
        residualY -= Double(dy)

        DispatchQueue.main.async {
            self.liveDelta = CGSize(width: max(-1, min(1, fx / 25.0)), height: max(-1, min(1, fy / 25.0)))
            if dx != 0 || dy != 0 {
                self.onDelta?(dx, dy)
            }
        }
    }

    private func applyDeadzoneAndCurve(_ value: Double) -> Double {
        let mag = abs(value)
        guard mag > deadzone else { return 0 }
        let shifted = mag - deadzone
        // Mild acceleration curve for both fine control and fast sweeps
        let curved = pow(shifted, 1.18)
        return value >= 0 ? curved : -curved
    }

    deinit {
        motionManager.stopDeviceMotionUpdates()
    }
}
