import Foundation
import SwiftUI
import UIKit
@preconcurrency import AVFoundation
import AVKit

private final class CaptureSessionWorker: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.airremote.volume.capture")
    private var configured = false

    func start(completion: @escaping @Sendable (Bool, String) -> Void) {
        queue.async { [self] in
            if !configured {
                session.beginConfiguration()
                if session.canSetSessionPreset(.vga640x480) {
                    session.sessionPreset = .vga640x480
                } else if session.canSetSessionPreset(.photo) {
                    session.sessionPreset = .photo
                }

                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(for: .video)

                if let device,
                   let input = try? AVCaptureDeviceInput(device: device),
                   session.canAddInput(input) {
                    session.addInput(input)
                } else {
                    session.commitConfiguration()
                    completion(false, "No camera device available")
                    return
                }

                let photoOutput = AVCapturePhotoOutput()
                if session.canAddOutput(photoOutput) {
                    session.addOutput(photoOutput)
                }

                session.commitConfiguration()
                configured = true
            }

            if !session.isRunning {
                session.startRunning()
            }

            let running = session.isRunning
            completion(running, running ? "Active (camera dot visible)" : "Failed to start session")
        }
    }

    func stop(completion: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            if session.isRunning {
                session.stopRunning()
            }
            completion()
        }
    }
}

@MainActor
final class VolumeTriggerController: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            syncSessionState()
        }
    }

    /// Default (false): Volume Down (secondary) = Hold to Aim, Volume Up (primary) = Hold for Precision Aim (0.25x).
    /// When true: Volume Up = Aim, Volume Down = Precision Aim.
    @Published var swapButtons: Bool {
        didSet {
            UserDefaults.standard.set(swapButtons, forKey: Keys.swapButtons)
            recomputeStates()
        }
    }

    @Published private(set) var isVolumeAimHeld = false
    @Published private(set) var isVolumePrecisionHeld = false
    @Published private(set) var sessionRunning = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var statusText = "Off"
    @Published private(set) var lastEventDebug = "None yet"

    var isAppActive: Bool = true {
        didSet {
            guard isAppActive != oldValue else { return }
            if !isAppActive {
                clearHeldButtons()
            }
            syncSessionState()
        }
    }

    var captureSession: AVCaptureSession { worker.session }
    private let worker = CaptureSessionWorker()

    private var primaryHeld = false
    private var secondaryHeld = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    private enum Keys {
        static let enabled = "airremote.volumeTrigger.enabled"
        static let swapButtons = "airremote.volumeTrigger.swap"
    }

    static var isSupportedOnDevice: Bool {
        if #available(iOS 17.2, *) {
            return true
        }
        return false
    }

    init() {
        self.isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled)
        self.swapButtons = UserDefaults.standard.bool(forKey: Keys.swapButtons)
        if isEnabled {
            statusText = "Starting..."
        }
    }

    func syncSessionState() {
        guard Self.isSupportedOnDevice else {
            statusText = "Requires iOS 17.2+"
            stopCaptureSession()
            return
        }

        guard isEnabled else {
            clearHeldButtons()
            stopCaptureSession()
            permissionDenied = false
            statusText = "Off"
            return
        }

        guard isAppActive else {
            clearHeldButtons()
            stopCaptureSession()
            statusText = "Paused in background"
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            permissionDenied = false
            startCaptureSession()

        case .notDetermined:
            statusText = "Requesting camera access..."
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted {
                        self.permissionDenied = false
                        self.syncSessionState()
                    } else {
                        self.permissionDenied = true
                        self.isEnabled = false
                        self.statusText = "Camera permission denied"
                    }
                }
            }

        case .denied, .restricted:
            permissionDenied = true
            isEnabled = false
            statusText = "Camera access denied in Settings"

        @unknown default:
            statusText = "Unavailable"
        }
    }

    func handlePrimaryEvent(phase: CaptureButtonPhase) {
        guard isEnabled, isAppActive else { return }
        lastEventDebug = "Primary (\(phase.label))"
        switch phase {
        case .began:
            if !primaryHeld {
                primaryHeld = true
                mediumHaptic.impactOccurred(intensity: 0.75)
                recomputeStates()
            }
        case .ended, .cancelled:
            if primaryHeld {
                primaryHeld = false
                lightHaptic.impactOccurred(intensity: 0.5)
                recomputeStates()
            }
        }
    }

    func handleSecondaryEvent(phase: CaptureButtonPhase) {
        guard isEnabled, isAppActive else { return }
        lastEventDebug = "Secondary (\(phase.label))"
        switch phase {
        case .began:
            if !secondaryHeld {
                secondaryHeld = true
                mediumHaptic.impactOccurred(intensity: 0.75)
                recomputeStates()
            }
        case .ended, .cancelled:
            if secondaryHeld {
                secondaryHeld = false
                lightHaptic.impactOccurred(intensity: 0.5)
                recomputeStates()
            }
        }
    }

    func clearHeldButtons() {
        primaryHeld = false
        secondaryHeld = false
        recomputeStates()
    }

    private func recomputeStates() {
        if swapButtons {
            isVolumeAimHeld = secondaryHeld
            isVolumePrecisionHeld = primaryHeld
        } else {
            isVolumeAimHeld = primaryHeld
            isVolumePrecisionHeld = secondaryHeld
        }
    }

    private func startCaptureSession() {
        worker.start { [weak self] running, message in
            Task { @MainActor in
                self?.sessionRunning = running
                self?.statusText = message
            }
        }
    }

    private func stopCaptureSession() {
        worker.stop { [weak self] in
            Task { @MainActor in
                self?.sessionRunning = false
            }
        }
    }
}

enum CaptureButtonPhase {
    case began
    case ended
    case cancelled

    var label: String {
        switch self {
        case .began: return "Down"
        case .ended: return "Up"
        case .cancelled: return "Cancelled"
        }
    }

    @available(iOS 17.2, *)
    static func from(_ phase: AVCaptureEventPhase) -> CaptureButtonPhase {
        switch phase {
        case .began: return .began
        case .ended: return .ended
        case .cancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }
}

/// Hosts a real full-opacity AVCaptureVideoPreviewLayer placed BEHIND the app's opaque background
/// so iOS treats AirRemote as an active capture app and routes hardware volume button holds cleanly.
struct VolumeCapturePreviewLayerView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewHostView {
        let view = PreviewHostView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewHostView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }

    final class PreviewHostView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}

/// Official SwiftUI `.onCameraCaptureEvent` modifier (iOS 17.2+) wired to VolumeTriggerController.
struct CameraCaptureVolumeModifier: ViewModifier {
    @ObservedObject var controller: VolumeTriggerController

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onCameraCaptureEvent(
                isEnabled: controller.isEnabled && controller.isAppActive,
                primaryAction: { event in
                    controller.handlePrimaryEvent(phase: CaptureButtonPhase.from(event.phase))
                },
                secondaryAction: { event in
                    controller.handleSecondaryEvent(phase: CaptureButtonPhase.from(event.phase))
                }
            )
        } else {
            content
        }
    }
}

extension View {
    func volumeButtonCaptureTrigger(controller: VolumeTriggerController) -> some View {
        modifier(CameraCaptureVolumeModifier(controller: controller))
    }
}
