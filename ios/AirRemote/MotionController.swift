import Foundation
import CoreMotion
import CoreGraphics
import Combine

/// Adaptive 1€ low-pass filter (Casiez et al., CHI 2012):
/// heavily smooths low-speed hand tremor while staying virtually lag-free during fast sweeps.
private struct OneEuroFilter {
    var minCutoff: Double
    var beta: Double
    var dCutoff: Double = 1.0

    private var xPrev: Double?
    private var dxPrev: Double = 0

    init(minCutoff: Double, beta: Double, dCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    mutating func reset() {
        xPrev = nil
        dxPrev = 0
    }

    mutating func filter(_ x: Double, dt: Double) -> Double {
        let safeDt = max(1.0 / 240.0, min(0.1, dt))
        guard let prev = xPrev else {
            xPrev = x
            dxPrev = 0
            return x
        }

        let dx = (x - prev) / safeDt
        let alphaD = Self.alpha(cutoff: dCutoff, dt: safeDt)
        let dxHat = alphaD * dx + (1.0 - alphaD) * dxPrev

        let cutoff = minCutoff + beta * abs(dxHat)
        let alphaX = Self.alpha(cutoff: cutoff, dt: safeDt)
        let xHat = alphaX * x + (1.0 - alphaX) * prev

        xPrev = xHat
        dxPrev = dxHat
        return xHat
    }

    private static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1.0 / (2.0 * Double.pi * max(0.01, cutoff))
        return 1.0 / (1.0 + tau / dt)
    }
}

final class MotionController: ObservableObject {
    @Published var isActive: Bool = false {
        didSet {
            guard isActive != oldValue else { return }
            if isActive {
                start()
            } else {
                stop()
            }
        }
    }

    /// Precision mode (e.g. Fine pill or Volume Up held): multiplies cursor gain by `precisionScale`.
    @Published var isPrecisionMode: Bool = false {
        didSet {
            precisionModeAtomic = isPrecisionMode
        }
    }

    @Published var sensitivity: Double {
        didSet { UserDefaults.standard.set(sensitivity, forKey: Keys.sensitivity) }
    }
    /// Soft deadzone outer threshold (rad/s); fades smoothly in from 20%..100% of this value.
    @Published var deadzone: Double {
        didSet { UserDefaults.standard.set(deadzone, forKey: Keys.deadzone) }
    }
    /// 1€ filter toggle & strength (0.0 = raw/responsive, 1.0 = ultra-steady anti-tremor).
    @Published var smoothingEnabled: Bool {
        didSet { UserDefaults.standard.set(smoothingEnabled, forKey: Keys.smoothingEnabled) }
    }
    @Published var smoothingStrength: Double {
        didSet { UserDefaults.standard.set(smoothingStrength, forKey: Keys.smoothingStrength) }
    }
    /// Speed-based gain curve strength (0.0 = flat linear, 1.0 = 0.25x slow -> 1.85x fast).
    @Published var accelerationCurve: Double {
        didSet { UserDefaults.standard.set(accelerationCurve, forKey: Keys.accelerationCurve) }
    }
    /// Gain multiplier while Precision Mode is active (default 0.25x).
    @Published var precisionScale: Double {
        didSet { UserDefaults.standard.set(precisionScale, forKey: Keys.precisionScale) }
    }
    @Published var invertX: Bool {
        didSet { UserDefaults.standard.set(invertX, forKey: Keys.invertX) }
    }
    @Published var invertY: Bool {
        didSet { UserDefaults.standard.set(invertY, forKey: Keys.invertY) }
    }

    @Published private(set) var liveDelta: CGSize = .zero

    var onDelta: ((Int, Int) -> Void)?

    private let motionManager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.airremote.motion"
        q.qualityOfService = .userInteractive
        return q
    }()

    private var filterX = OneEuroFilter(minCutoff: 2.2, beta: 0.45)
    private var filterY = OneEuroFilter(minCutoff: 2.2, beta: 0.45)
    private var lastTimestamp: TimeInterval?
    private var residualX: Double = 0
    private var residualY: Double = 0
    private var precisionModeAtomic: Bool = false

    private enum Keys {
        static let sensitivity = "airremote.motion.sensitivity.v2"
        static let deadzone = "airremote.motion.deadzone.v2"
        static let smoothingEnabled = "airremote.motion.smoothingEnabled"
        static let smoothingStrength = "airremote.motion.smoothingStrength"
        static let accelerationCurve = "airremote.motion.accelerationCurve"
        static let precisionScale = "airremote.motion.precisionScale"
        static let invertX = "airremote.motion.invertX"
        static let invertY = "airremote.motion.invertY"
    }

    init() {
        let ud = UserDefaults.standard
        self.sensitivity = ud.object(forKey: Keys.sensitivity) as? Double ?? 16.0
        self.deadzone = ud.object(forKey: Keys.deadzone) as? Double ?? 0.045
        self.smoothingEnabled = ud.object(forKey: Keys.smoothingEnabled) as? Bool ?? true
        self.smoothingStrength = ud.object(forKey: Keys.smoothingStrength) as? Double ?? 0.55
        self.accelerationCurve = ud.object(forKey: Keys.accelerationCurve) as? Double ?? 0.80
        self.precisionScale = ud.object(forKey: Keys.precisionScale) as? Double ?? 0.25
        self.invertX = ud.bool(forKey: Keys.invertX)
        self.invertY = ud.bool(forKey: Keys.invertY)
    }

    var isAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    func resetDefaults() {
        sensitivity = 16.0
        deadzone = 0.045
        smoothingEnabled = true
        smoothingStrength = 0.55
        accelerationCurve = 0.80
        precisionScale = 0.25
        invertX = false
        invertY = false
    }

    private func start() {
        guard motionManager.isDeviceMotionAvailable else { return }
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.residualX = 0
            self.residualY = 0
            self.lastTimestamp = nil
            self.filterX.reset()
            self.filterY.reset()
        }
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.process(motion)
        }
    }

    private func stop() {
        motionManager.stopDeviceMotionUpdates()
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.residualX = 0
            self.residualY = 0
            self.lastTimestamp = nil
            self.filterX.reset()
            self.filterY.reset()
        }
        DispatchQueue.main.async {
            self.liveDelta = .zero
        }
    }

    private func process(_ motion: CMDeviceMotion) {
        let r = motion.rotationRate
        let g = motion.gravity

        // Project angular velocity onto gravity so yaw works identically whether flat or upright.
        let rawYaw = r.x * g.x + r.y * g.y + r.z * g.z
        let rawPitch = -r.x

        let dt: Double
        if let prevTs = lastTimestamp {
            dt = max(1.0 / 240.0, min(0.1, motion.timestamp - prevTs))
        } else {
            dt = 1.0 / 60.0
        }
        lastTimestamp = motion.timestamp

        let inPrecision = precisionModeAtomic

        // 1. Adaptive 1€ Filter (kills 8-12Hz hand tremor at slow speeds, zero lag on fast sweeps)
        let smoothYaw: Double
        let smoothPitch: Double
        if smoothingEnabled {
            let s = max(0.0, min(1.0, smoothingStrength))
            // Precision mode adds gentle extra tremor damping without sluggishness
            let effectiveS = inPrecision ? min(1.0, s + 0.15) : s
            let minCutoff = 0.9 + (1.0 - effectiveS) * 5.1   // 0.9 Hz (very steady) .. 6.0 Hz (crisp)
            let beta = 0.30 + (1.0 - effectiveS) * 0.55      // fast speed-up cutoff slope

            filterX.minCutoff = minCutoff
            filterX.beta = beta
            filterY.minCutoff = minCutoff
            filterY.beta = beta

            smoothYaw = filterX.filter(rawYaw, dt: dt)
            smoothPitch = filterY.filter(rawPitch, dt: dt)
        } else {
            smoothYaw = rawYaw
            smoothPitch = rawPitch
        }

        // 2. Radial Soft Deadzone + Speed-Based Dynamic Gain Curve
        let speed = hypot(smoothYaw, smoothPitch)
        let scaled = applySoftDeadzoneAndCurve(speed: speed, inPrecision: inPrecision)
        let ratio = (speed > 1e-6) ? (scaled / speed) : 0.0

        let dirX: Double = invertX ? -1.0 : 1.0
        let dirY: Double = invertY ? -1.0 : 1.0

        let fx = smoothYaw * ratio * sensitivity * dirX
        let fy = smoothPitch * ratio * sensitivity * dirY

        // 3. Fractional sub-pixel accumulator (never drops slow corrections!)
        residualX += fx
        residualY += fy

        let dx = Int(residualX.rounded(.towardZero))
        let dy = Int(residualY.rounded(.towardZero))

        residualX -= Double(dx)
        residualY -= Double(dy)

        DispatchQueue.main.async {
            self.liveDelta = CGSize(width: max(-1, min(1, fx / 22.0)), height: max(-1, min(1, fy / 22.0)))
            if dx != 0 || dy != 0 {
                self.onDelta?(dx, dy)
            }
        }
    }

    private func applySoftDeadzoneAndCurve(speed: Double, inPrecision: Bool) -> Double {
        guard speed > 0 else { return 0 }

        // Soft deadzone: smoothstep fade-in from inner (20%) to outer (100%) of deadzone.
        // In precision mode, tighten the deadzone even further so tiny micro-nudges pass through.
        let outer = inPrecision ? deadzone * 0.55 : deadzone
        let inner = outer * 0.22

        let fadeWeight: Double
        if outer <= 0.0005 {
            fadeWeight = 1.0
        } else if speed <= inner {
            return 0
        } else if speed < outer {
            let t = (speed - inner) / max(1e-6, outer - inner)
            fadeWeight = t * t * (3.0 - 2.0 * t) // smoothstep C1 ramp
        } else {
            fadeWeight = 1.0
        }

        // Dynamic speed-based gain curve:
        // Low gain at slow speeds (~0.30x) for pixel-fine control, ramping up to ~1.75x on fast sweeps.
        let accel = max(0.0, min(1.0, accelerationCurve))
        let slowGain = 1.0 - 0.72 * accel   // 1.0 at accel=0 -> 0.28x at accel=1
        let fastGain = 1.0 + 0.85 * accel   // 1.0 at accel=0 -> 1.85x at accel=1

        let rampT = max(0.0, min(1.0, (speed - 0.10) / 1.70))
        let smoothRamp = rampT * rampT * (3.0 - 2.0 * rampT)
        let dynamicGain = slowGain + (fastGain - slowGain) * pow(smoothRamp, 0.85)

        let precisionMult = inPrecision ? max(0.10, min(0.80, precisionScale)) : 1.0
        return speed * fadeWeight * dynamicGain * precisionMult
    }

    deinit {
        motionManager.stopDeviceMotionUpdates()
    }
}
