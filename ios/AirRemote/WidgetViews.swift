import SwiftUI
import UIKit

struct RemoteWidgetCard: View {
    let widget: RemoteWidget
    let size: CGSize
    let isEditing: Bool

    @ObservedObject var ble: BLEManager
    @ObservedObject var motion: MotionController
    @Binding var airLocked: Bool
    @Binding var isHoldingAirPad: Bool
    @Binding var precisionLocked: Bool
    let isPrecisionActive: Bool

    let onUpdateWidget: (RemoteWidget) -> Void
    let onEditTap: () -> Void
    let onDelete: () -> Void
    let onMoveDragChanged: (CGSize) -> Void
    let onMoveDragEnded: (CGSize) -> Void
    let onResizeDragChanged: (CGSize) -> Void
    let onResizeDragEnded: (CGSize) -> Void

    var body: some View {
        ZStack {
            liveContent
                .allowsHitTesting(!isEditing)
                .opacity(isEditing ? 0.80 : 1.0)

            if isEditing {
                editOverlay
            }
        }
        .frame(width: max(20, size.width), height: max(20, size.height))
        .clipped()
    }

    @ViewBuilder
    private var liveContent: some View {
        switch widget.kind {
        case .airMotion:
            AirMotionWidgetView(
                widget: widget,
                size: size,
                ble: ble,
                motion: motion,
                airLocked: $airLocked,
                isHoldingAirPad: $isHoldingAirPad,
                precisionLocked: $precisionLocked,
                isPrecisionActive: isPrecisionActive,
                onUpdateWidget: onUpdateWidget
            )
        case .trackpad:
            TrackpadWidgetView(
                widget: widget,
                size: size,
                ble: ble,
                sensitivity: motion.sensitivity,
                precisionMultiplier: isPrecisionActive ? motion.precisionScale : 1.0
            )
        case .drawingPad:
            DrawingPadWidgetView(
                widget: widget,
                size: size,
                ble: ble
            )
        case .scrollWheel:
            ScrollWheelWidgetView(
                widget: widget,
                size: size,
                ble: ble
            )
        case .mouseButton:
            MouseButtonWidgetView(
                widget: widget,
                size: size,
                ble: ble
            )
        case .dictate:
            DictateWidgetView(
                widget: widget,
                size: size,
                ble: ble,
                onToggleAutoEnter: {
                    var updated = widget
                    updated.autoEnterEnabled.toggle()
                    onUpdateWidget(updated)
                }
            )
        case .shortcut:
            ShortcutWidgetView(
                widget: widget,
                size: size,
                ble: ble
            )
        case .sequence:
            SequenceWidgetView(
                widget: widget,
                size: size,
                ble: ble
            )
        case .media:
            MediaWidgetView(
                widget: widget,
                size: size,
                ble: ble
            )
        case .textMacro:
            TextMacroWidgetView(
                widget: widget,
                size: size,
                ble: ble
            )
        }
    }

    private var cornerRadius: CGFloat {
        min(20, min(size.width, size.height) * 0.25)
    }

    private var editOverlay: some View {
        ZStack {
            // Draggable & tappable body
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.black.opacity(0.24))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            Color.cyan.opacity(0.95),
                            style: StrokeStyle(lineWidth: 1.6, dash: [5, 3])
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .onTapGesture {
                    onEditTap()
                }
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            onMoveDragChanged(value.translation)
                        }
                        .onEnded { value in
                            onMoveDragEnded(value.translation)
                        }
                )

            // Top bar: size badge + delete button
            VStack {
                HStack(spacing: 2) {
                    if size.width >= 58 {
                        Text("\(widget.colSpan)×\(widget.rowSpan)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.cyan, in: Capsule())
                            .foregroundStyle(.black)
                    }

                    Spacer(minLength: 2)

                    Button(action: onDelete) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 20, height: 20)
                            .background(Color.red.opacity(0.92), in: Circle())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                .padding(4)

                Spacer(minLength: 0)

                // Bottom bar: edit button + resize handle
                HStack {
                    if size.width >= 68 && size.height >= 54 {
                        Button(action: onEditTap) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.22), in: Circle())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 0)

                    // Bottom-right drag-to-resize handle
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(Color.cyan.opacity(0.92), in: Circle())
                        .foregroundStyle(.black)
                        .contentShape(Rectangle().inset(by: -8))
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    onResizeDragChanged(value.translation)
                                }
                                .onEnded { value in
                                    onResizeDragEnded(value.translation)
                                }
                        )
                }
                .padding(4)
            }
        }
    }
}

// MARK: - 1. Unified Air Motion Super-Pad (Aim + Multi-Touch Clicks/Drag + Omni-Scroll + Pinch + 4 Corner Pulls)

private struct AirPadTouchHandlers {
    var onSingleBegan: (CGPoint, CGSize, CFTimeInterval) -> Void
    var onSingleMoved: (CGPoint, CGPoint, CFTimeInterval) -> Void
    var onSingleEnded: (CGPoint, CGPoint, CGPoint, CFTimeInterval) -> Void
    var onSingleCancelled: () -> Void
    var onTwoFingerBegan: (CGFloat, CGPoint, CFTimeInterval) -> Void
    var onTwoFingerMoved: (CGFloat, CGPoint, CFTimeInterval) -> Void
    /// Returns true if the 1st finger should smoothly resume active Aiming (e.g. Hold-to-Aim + 2nd-finger tap click).
    var onTwoFingerEnded: (CGPoint, CFTimeInterval, CGFloat, CGFloat, CGFloat, Bool, CFTimeInterval) -> Bool
}

private struct AirPadTouchSurface: UIViewRepresentable {
    let handlers: AirPadTouchHandlers

    func makeUIView(context: Context) -> AirPadTouchUIView {
        let view = AirPadTouchUIView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        view.handlers = handlers
        return view
    }

    func updateUIView(_ uiView: AirPadTouchUIView, context: Context) {
        uiView.handlers = handlers
    }

    final class AirPadTouchUIView: UIView {
        var handlers: AirPadTouchHandlers?

        private var activeTouches: [UITouch] = []
        private var singleStart: CGPoint = .zero
        private var lastPoint: CGPoint = .zero
        private var lastMoveTime: CFTimeInterval = 0
        private var smoothedVel: CGPoint = .zero

        private var isTwoFingerSession = false
        private var twoFingerEndedNotified = false
        private var twoFingerBeganTime: CFTimeInterval = 0
        private var twoFingerStartDist: CGFloat = 0
        private var twoFingerStartMid: CGPoint = .zero
        private var twoFingerMaxDistDelta: CGFloat = 0
        private var twoFingerMaxMidTravel: CGFloat = 0
        private var secondTouchStart: CGPoint = .zero
        private var secondTouchMaxTravel: CGFloat = 0
        private var lastMidpoint: CGPoint = .zero
        private var lastTwoFingerTime: CFTimeInterval = 0
        private var smoothedTwoFingerVel: CGPoint = .zero

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            let now = CACurrentMediaTime()
            for t in touches where !activeTouches.contains(t) {
                activeTouches.append(t)
            }

            if activeTouches.count == 1 && !isTwoFingerSession {
                let pt = activeTouches[0].location(in: self)
                singleStart = pt
                lastPoint = pt
                lastMoveTime = now
                smoothedVel = .zero
                handlers?.onSingleBegan(pt, bounds.size, now)
            } else if activeTouches.count >= 2 && !isTwoFingerSession {
                isTwoFingerSession = true
                twoFingerEndedNotified = false
                twoFingerBeganTime = now

                let p1 = activeTouches[0].location(in: self)
                let p2 = activeTouches[1].location(in: self)
                let dist = hypot(p2.x - p1.x, p2.y - p1.y)
                let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
                twoFingerStartDist = dist
                twoFingerStartMid = mid
                twoFingerMaxDistDelta = 0
                twoFingerMaxMidTravel = 0
                secondTouchStart = p2
                secondTouchMaxTravel = 0
                lastMidpoint = mid
                lastTwoFingerTime = now
                smoothedTwoFingerVel = .zero
                handlers?.onTwoFingerBegan(dist, mid, now)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            let now = CACurrentMediaTime()

            if isTwoFingerSession {
                guard activeTouches.count >= 2, !twoFingerEndedNotified else { return }
                let p1 = activeTouches[0].location(in: self)
                let p2 = activeTouches[1].location(in: self)
                let dist = hypot(p2.x - p1.x, p2.y - p1.y)
                let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)

                twoFingerMaxDistDelta = max(twoFingerMaxDistDelta, abs(dist - twoFingerStartDist))
                twoFingerMaxMidTravel = max(twoFingerMaxMidTravel, hypot(mid.x - twoFingerStartMid.x, mid.y - twoFingerStartMid.y))
                secondTouchMaxTravel = max(secondTouchMaxTravel, hypot(p2.x - secondTouchStart.x, p2.y - secondTouchStart.y))

                let dt = now - lastTwoFingerTime
                if dt > 0.002 && dt < 0.2 {
                    let vx = (mid.x - lastMidpoint.x) / CGFloat(dt)
                    let vy = (mid.y - lastMidpoint.y) / CGFloat(dt)
                    smoothedTwoFingerVel = CGPoint(
                        x: smoothedTwoFingerVel.x * 0.45 + vx * 0.55,
                        y: smoothedTwoFingerVel.y * 0.45 + vy * 0.55
                    )
                }
                lastMidpoint = mid
                lastTwoFingerTime = now
                handlers?.onTwoFingerMoved(dist, mid, now)
            } else if let first = activeTouches.first {
                let pt = first.location(in: self)
                let dt = now - lastMoveTime
                if dt > 0.002 && dt < 0.2 {
                    let vx = (pt.x - lastPoint.x) / CGFloat(dt)
                    let vy = (pt.y - lastPoint.y) / CGFloat(dt)
                    smoothedVel = CGPoint(
                        x: smoothedVel.x * 0.45 + vx * 0.55,
                        y: smoothedVel.y * 0.45 + vy * 0.55
                    )
                }
                lastPoint = pt
                lastMoveTime = now
                handlers?.onSingleMoved(singleStart, pt, now)
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            handleTouchesRemoved(touches, cancelled: false)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            handleTouchesRemoved(touches, cancelled: true)
        }

        private func handleTouchesRemoved(_ touches: Set<UITouch>, cancelled: Bool) {
            let now = CACurrentMediaTime()
            let endedPt = activeTouches.first?.location(in: self) ?? lastPoint
            let primaryTouch = activeTouches.first

            activeTouches.removeAll { touches.contains($0) }

            if isTwoFingerSession {
                if activeTouches.count < 2 && !twoFingerEndedNotified {
                    let duration = now - twoFingerBeganTime
                    let vel = (cancelled || now - lastTwoFingerTime > 0.09) ? .zero : smoothedTwoFingerVel
                    let primaryStillDown = !cancelled && activeTouches.count == 1 && (activeTouches.first === primaryTouch)

                    let resumeAim = handlers?.onTwoFingerEnded(
                        vel,
                        duration,
                        twoFingerMaxDistDelta,
                        twoFingerMaxMidTravel,
                        secondTouchMaxTravel,
                        primaryStillDown,
                        now
                    ) ?? false

                    if resumeAim && primaryStillDown {
                        // Seamlessly resume 1-finger aiming after a 2nd-finger precision tap click!
                        isTwoFingerSession = false
                        twoFingerEndedNotified = false
                        if let remaining = activeTouches.first {
                            let pt = remaining.location(in: self)
                            singleStart = pt
                            lastPoint = pt
                            lastMoveTime = now
                            smoothedVel = .zero
                        }
                        return
                    } else {
                        twoFingerEndedNotified = true
                    }
                }
                if activeTouches.isEmpty {
                    isTwoFingerSession = false
                    twoFingerEndedNotified = false
                }
            } else if activeTouches.isEmpty {
                if cancelled {
                    handlers?.onSingleCancelled()
                } else {
                    let vel = (now - lastMoveTime > 0.09) ? .zero : smoothedVel
                    handlers?.onSingleEnded(singleStart, endedPt, vel, now)
                }
            }
        }
    }
}

private enum CornerGesturePath: Equatable {
    case diagonal
    case horizThenIn // Slide horizontally along top/bottom edge to midpoint, then pull vertically into center
    case vertThenIn  // Slide vertically along left/right edge to midpoint, then pull horizontally into center
}

private enum PadCorner: Equatable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var color: Color {
        switch self {
        case .topLeft: return .red
        case .topRight: return .green
        case .bottomLeft: return .indigo
        case .bottomRight: return .cyan
        }
    }

    func slot(for path: CornerGesturePath) -> CornerActionSlot {
        switch (self, path) {
        case (.topLeft, .diagonal):       return .topLeftDiag
        case (.topLeft, .horizThenIn):    return .topLeftHorizIn
        case (.topLeft, .vertThenIn):     return .topLeftVertIn
        case (.topRight, .diagonal):      return .topRightDiag
        case (.topRight, .horizThenIn):   return .topRightHorizIn
        case (.topRight, .vertThenIn):    return .topRightVertIn
        case (.bottomLeft, .diagonal):    return .bottomLeftDiag
        case (.bottomLeft, .horizThenIn): return .bottomLeftHorizIn
        case (.bottomLeft, .vertThenIn):  return .bottomLeftVertIn
        case (.bottomRight, .diagonal):   return .bottomRightDiag
        case (.bottomRight, .horizThenIn): return .bottomRightHorizIn
        case (.bottomRight, .vertThenIn): return .bottomRightVertIn
        }
    }

    func icon(for path: CornerGesturePath) -> String {
        switch (self, path) {
        case (.topLeft, .diagonal):       return "arrow.down.right.circle.fill"
        case (.topRight, .diagonal):      return "arrow.down.left.circle.fill"
        case (.bottomLeft, .diagonal):    return "arrow.up.right.circle.fill"
        case (.bottomRight, .diagonal):   return "arrow.up.left.circle.fill"
        case (.topLeft, .horizThenIn), (.topRight, .horizThenIn):
            return "arrow.down.circle.fill"
        case (.bottomLeft, .horizThenIn), (.bottomRight, .horizThenIn):
            return "arrow.up.circle.fill"
        case (.topLeft, .vertThenIn), (.bottomLeft, .vertThenIn):
            return "arrow.right.circle.fill"
        case (.topRight, .vertThenIn), (.bottomRight, .vertThenIn):
            return "arrow.left.circle.fill"
        }
    }

    var horizCueArrows: String {
        switch self {
        case .topLeft:     return "→↓"
        case .topRight:    return "←↓"
        case .bottomLeft:  return "→↑"
        case .bottomRight: return "←↑"
        }
    }

    var vertCueArrows: String {
        switch self {
        case .topLeft:     return "↓→"
        case .topRight:    return "↓←"
        case .bottomLeft:  return "↑→"
        case .bottomRight: return "↑←"
        }
    }
}

private enum AirPadMode: Equatable {
    case idle
    case touching
    case aiming
    case dragAiming
    case omniScroll
    case pinchZoom
    case cornerArmed(PadCorner, CornerGesturePath)
}

private struct AirMotionWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager
    @ObservedObject var motion: MotionController
    @Binding var airLocked: Bool
    @Binding var isHoldingAirPad: Bool
    @Binding var precisionLocked: Bool
    let isPrecisionActive: Bool
    let onUpdateWidget: (RemoteWidget) -> Void

    @AppStorage("airremote.scrollSpeed") private var scrollSpeed: Double = 1.4
    @AppStorage("airremote.invertScroll") private var invertScroll: Bool = false

    @State private var padMode: AirPadMode = .idle
    @State private var aimEngageTimer: Timer?
    @State private var aimStartedTime: CFTimeInterval = 0
    @State private var clickFlashKind: MouseButtonMask? = nil
    @State private var startedCorner: PadCorner? = nil
    @State private var cornerProgress: CGFloat = 0
    @State private var activeWaypoint: CornerGesturePath? = nil
    @State private var waypointAnchor: CGPoint = .zero
    @State private var edgeSlideAxis: CornerGesturePath? = nil
    @State private var edgeSlideProgress: CGFloat = 0
    @State private var activeCornerHoldKey: HIDKeyCode? = nil

    // Double-tap-and-hold (click-and-drag) & Aim + 2nd-finger tap click state
    @State private var lastSingleTapTime: CFTimeInterval = 0
    @State private var lastSingleTapPoint: CGPoint = .zero
    @State private var pendingDoubleTapDrag = false
    @State private var twoFingerWasAiming = false

    // 2D Omni-Scroll state (1-thumb or 2-finger)
    @State private var scrollAccX: CGFloat = 0
    @State private var scrollAccY: CGFloat = 0
    @State private var activeScrollDir: CGSize = .zero

    // 2-Finger Pinch / Pan tracking
    @State private var twoFingerStartDist: CGFloat = 0
    @State private var twoFingerStartMid: CGPoint = .zero
    @State private var twoFingerLocked = false
    @State private var pinchAcc: CGFloat = 0
    @State private var pinchSteps: Int = 0
    @State private var pinchLastDir: Int = 0 // +1 = zoom in, -1 = zoom out
    @State private var pinchTempModActive = false

    // 2D Flick inertia after releasing Omni-Scroll
    @State private var inertiaVelX: CGFloat = 0
    @State private var inertiaVelY: CGFloat = 0
    @State private var inertiaAccX: CGFloat = 0
    @State private var inertiaAccY: CGFloat = 0
    @State private var inertiaTimer: Timer?
    @State private var isCoasting = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let heavyHaptic = UIImpactFeedbackGenerator(style: .heavy)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    private var active: Bool { airLocked || isHoldingAirPad }
    private var tint: Color { widget.accent.color }
    private var stepPts: CGFloat { max(5.0, 14.0 / CGFloat(max(0.4, scrollSpeed))) }

    private let cornerPullArmDist: CGFloat = 52
    private let cornerPullAxisMin: CGFloat = 24
    private let cornerPullCancelDist: CGFloat = 34
    private let cornerEdgeWaypointDist: CGFloat = 46
    private let cornerEdgeBandMax: CGFloat = 44
    private let cornerBendInwardArmDist: CGFloat = 36
    private let cornerBendInwardCancelDist: CGFloat = 20
    private let quickScrollThreshold: CGFloat = 11
    private let aimGraceScrollThreshold: CGFloat = 24
    private let aimGraceWindow: CFTimeInterval = 0.35

    private var enableCornerFlicks: Bool { widget.effectiveEnableCornerFlicks }
    private var enableThumbScroll: Bool { widget.effectiveEnableThumbScroll }
    private var enablePinchZoom: Bool { widget.effectiveEnablePinchZoom }
    private var pinchMode: PinchZoomMode { widget.effectivePinchZoomMode }
    private var showVScroll: Bool { widget.effectiveShowVerticalScroll && size.width >= 170 }
    private var showSeparateHScroll: Bool { widget.effectiveShowSeparateHScrollRail && size.height >= 200 }
    private var showBottomClicks: Bool { widget.effectiveShowHorizontalScroll && widget.effectiveShowIntegratedClicks && size.height >= 150 }

    private let vRailWidth: CGFloat = 46
    private let hRailHeight: CGFloat = 40
    private let bottomBarHeight: CGFloat = 48

    private var padAccentColor: Color {
        if clickFlashKind == .right { return .indigo }
        switch padMode {
        case .dragAiming: return .blue
        case .omniScroll: return .orange
        case .pinchZoom: return .purple
        case .cornerArmed(let corner, let path):
            let action = widget.cornerAction(for: corner.slot(for: path))
            return action.effectiveHoldWhileArmed ? .orange : corner.color
        default:
            if let corner = startedCorner, activeWaypoint != nil {
                return corner.color
            }
            return isPrecisionActive ? .yellow : tint
        }
    }

    var body: some View {
        let aimWidth = showVScroll ? max(80, size.width - vRailWidth - 6) : size.width
        let extraBottomH = (showBottomClicks ? (bottomBarHeight + 6) : 0) + (showSeparateHScroll ? (hRailHeight + 6) : 0)
        let aimHeight = max(80, size.height - extraBottomH)
        let reticleDiameter = max(32, min(72, min(aimWidth, aimHeight) * 0.34))
        let isSpecialMode: Bool = {
            switch padMode {
            case .dragAiming, .omniScroll, .pinchZoom, .cornerArmed: return true
            default: return false
            }
        }()

        VStack(spacing: 6) {
            HStack(spacing: 6) {
                // Main Hold-to-Aim / Multi-Touch Click & Drag / Omni-Scroll / Pinch / 4 Corner Pulls
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(
                            clickFlashKind != nil
                                ? padAccentColor.opacity(0.28)
                                : (isSpecialMode
                                    ? padAccentColor.opacity(0.20)
                                    : (active ? padAccentColor.opacity(0.16) : Color.white.opacity(0.06)))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(
                                    (active || clickFlashKind != nil || isSpecialMode)
                                        ? padAccentColor.opacity(0.9)
                                        : Color.white.opacity(0.12),
                                    lineWidth: (active || clickFlashKind != nil || isSpecialMode) ? 2 : 1
                                )
                        )

                    // Native Multi-Touch Layer
                    AirPadTouchSurface(
                        handlers: AirPadTouchHandlers(
                            onSingleBegan: { pt, bounds, t in handleSingleBegan(pt: pt, bounds: bounds, time: t) },
                            onSingleMoved: { start, cur, t in handleSingleMoved(start: start, current: cur, time: t) },
                            onSingleEnded: { start, cur, vel, t in handleSingleEnded(start: start, current: cur, velocity: vel, time: t) },
                            onSingleCancelled: { handleSingleCancelled() },
                            onTwoFingerBegan: { dist, mid, t in handleTwoFingerBegan(dist: dist, mid: mid, time: t) },
                            onTwoFingerMoved: { dist, mid, t in handleTwoFingerMoved(dist: dist, mid: mid, time: t) },
                            onTwoFingerEnded: { vel, dur, distDelta, midTravel, secondTravel, primaryStillDown, t in
                                handleTwoFingerEnded(
                                    velocity: vel,
                                    duration: dur,
                                    maxDistDelta: distDelta,
                                    maxMidTravel: midTravel,
                                    secondFingerTravel: secondTravel,
                                    primaryStillDown: primaryStillDown,
                                    time: t
                                )
                            }
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // Center Visual (Gyro Reticle OR Active Gesture HUD)
                    VStack(spacing: 6) {
                        if case .cornerArmed(let corner, let path) = padMode {
                            let action = widget.cornerAction(for: corner.slot(for: path))
                            let isHold = action.effectiveHoldWhileArmed
                            let hudColor: Color = isHold ? .orange : corner.color
                            Image(systemName: isHold ? "waveform.circle.fill" : corner.icon(for: path))
                                .font(.system(size: 38, weight: .bold))
                                .foregroundStyle(hudColor)
                            Text(isHold ? "\(action.title) • Release to stop" : "Release for \(action.title)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(hudColor)
                            Text(action.shortcutBadge)
                                .font(.caption2.monospaced().weight(.semibold))
                                .foregroundStyle(hudColor.opacity(0.85))
                        } else if padMode == .dragAiming {
                            ZStack {
                                Circle()
                                    .stroke(Color.blue.opacity(0.6), lineWidth: 2)
                                    .frame(width: reticleDiameter, height: reticleDiameter)
                                Image(systemName: "hand.tap.fill")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(.blue)
                                    .offset(
                                        x: motion.liveDelta.width * (reticleDiameter * 0.34),
                                        y: motion.liveDelta.height * (reticleDiameter * 0.34)
                                    )
                            }
                            Text("Dragging (Left Hold) • Release to Drop")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.blue)
                        } else if padMode == .pinchZoom {
                            Image(systemName: pinchLastDir >= 0 ? "plus.magnifyingglass" : "minus.magnifyingglass")
                                .font(.system(size: 34, weight: .bold))
                                .foregroundStyle(.purple)

                            HStack(spacing: 6) {
                                Text(pinchLastDir > 0 ? "Zoom In" : (pinchLastDir < 0 ? "Zoom Out" : "Pinch Zoom"))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.purple)

                                if pinchSteps != 0 {
                                    Text(pinchSteps > 0 ? "+\(pinchSteps)" : "\(pinchSteps)")
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.purple.opacity(0.28), in: Capsule())
                                        .foregroundStyle(.white)
                                }
                            }

                            Text(pinchMode.shortBadge)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.purple.opacity(0.8))
                        } else if padMode == .omniScroll {
                            VStack(spacing: 4) {
                                Image(systemName: "chevron.up")
                                    .foregroundStyle(activeScrollDir.height < -0.5 ? .orange : .orange.opacity(0.32))
                                HStack(spacing: 14) {
                                    Image(systemName: "chevron.left")
                                        .foregroundStyle(activeScrollDir.width < -0.5 ? .orange : .orange.opacity(0.32))
                                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                        .font(.system(size: 24, weight: .bold))
                                        .foregroundStyle(.orange)
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(activeScrollDir.width > 0.5 ? .orange : .orange.opacity(0.32))
                                }
                                Image(systemName: "chevron.down")
                                    .foregroundStyle(activeScrollDir.height > 0.5 ? .orange : .orange.opacity(0.32))
                            }
                            .font(.caption.weight(.bold))

                            Text("Omni-Scroll ↑ ↓ ← →")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.orange)
                        } else {
                            ZStack {
                                Circle()
                                    .stroke(isPrecisionActive ? Color.yellow.opacity(0.45) : Color.white.opacity(0.14), lineWidth: 1.5)
                                    .frame(width: reticleDiameter, height: reticleDiameter)

                                Circle()
                                    .fill(active ? (isPrecisionActive ? Color.yellow : tint) : (isPrecisionActive ? Color.yellow.opacity(0.6) : Color.white.opacity(0.35)))
                                    .frame(width: 12, height: 12)
                                    .shadow(color: active ? (isPrecisionActive ? Color.yellow : tint) : .clear, radius: 8)
                                    .offset(
                                        x: motion.liveDelta.width * (reticleDiameter * 0.38),
                                        y: motion.liveDelta.height * (reticleDiameter * 0.38)
                                    )
                                    .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.75), value: motion.liveDelta)
                            }

                            if aimHeight >= 110 {
                                Text(idleStatusLabel)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle((active || isCoasting) ? (isPrecisionActive ? .yellow : tint) : (isPrecisionActive ? .yellow.opacity(0.85) : .secondary))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .padding(.horizontal, 8)
                            }
                        }
                    }
                    .padding(.top, aimHeight >= 100 ? 12 : 0)
                    .allowsHitTesting(false)

                    // 4 Outer-to-Inner Corner Badges + Contextual Live L-Bend Waypoint Guides
                    if enableCornerFlicks && !isSpecialMode && aimHeight >= 130 && aimWidth >= 150 {
                        ZStack {
                            VStack {
                                HStack {
                                    cornerCueBadge(.topLeft, arrow: "arrow.down.right", arrowFirst: true)
                                    Spacer()
                                    cornerCueBadge(.topRight, arrow: "arrow.down.left", arrowFirst: false)
                                }
                                Spacer()
                                HStack {
                                    cornerCueBadge(.bottomLeft, arrow: "arrow.up.right", arrowFirst: true)
                                    Spacer()
                                    cornerCueBadge(.bottomRight, arrow: "arrow.up.left", arrowFirst: false)
                                }
                            }
                            .padding(9)

                            // Contextual L-bend edge waypoint guides appear dynamically when touching a corner!
                            if let corner = startedCorner {
                                cornerWaypointOverlay(for: corner)
                            }
                        }
                        .allowsHitTesting(false)
                    }

                    // Top-center controls (Fine + Air Lock) leaving all 4 corners unobstructed for inward pulls
                    VStack {
                        if aimHeight >= 72 {
                            HStack(spacing: 5) {
                                Button {
                                    precisionLocked.toggle()
                                    mediumHaptic.impactOccurred(intensity: 0.7)
                                } label: {
                                    Label("Fine", systemImage: "scope")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(isPrecisionActive ? Color.yellow : Color.white.opacity(0.12), in: Capsule())
                                        .foregroundStyle(isPrecisionActive ? .black : .white)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    airLocked.toggle()
                                    mediumHaptic.impactOccurred()
                                } label: {
                                    Label(airLocked ? "Locked" : "Lock", systemImage: airLocked ? "lock.fill" : "lock.open")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(airLocked ? tint : Color.white.opacity(0.12), in: Capsule())
                                        .foregroundStyle(airLocked ? .black : .white)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.top, 7)
                        }

                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Optional Integrated Vertical Flick-Scroll Rail (right edge)
                if showVScroll {
                    ScrollWheelWidgetView(
                        widget: RemoteWidget(
                            kind: .scrollWheel,
                            col: 0, row: 0, colSpan: 2, rowSpan: 8,
                            title: "V-Scr", icon: "arrow.up.arrow.down", accent: .neutral
                        ),
                        size: CGSize(width: vRailWidth, height: aimHeight),
                        ble: ble
                    )
                    .frame(width: vRailWidth)
                }
            }

            // Optional Separate Horizontal Flick-Scroll Rail (OFF by default since Omni-Scroll lives in main pad)
            if showSeparateHScroll {
                ScrollWheelWidgetView(
                    widget: RemoteWidget(
                        kind: .scrollWheel,
                        col: 0, row: 0, colSpan: 12, rowSpan: 2,
                        title: "H-Scroll", icon: "arrow.left.and.right", accent: .neutral
                    ),
                    size: CGSize(width: size.width, height: hRailHeight),
                    ble: ble
                )
                .frame(height: hRailHeight)
            }

            // Dedicated Pure Left | Right Click Bar (zero H-Scroll conflict; Omni-Scroll lives in main pad)
            if showBottomClicks {
                BottomClickBar(
                    tint: tint,
                    ble: ble
                )
                .frame(height: bottomBarHeight)
            }
        }
        .onDisappear {
            cleanupAllGestures()
        }
    }

    private var idleStatusLabel: String {
        let finePct = Int((motion.precisionScale * 100).rounded())
        if clickFlashKind == .right { return "Right Click" }
        if isCoasting { return "Gliding..." }
        if airLocked {
            return isPrecisionActive ? "Air Locked • Fine (\(finePct)%)" : "Air Locked • Wave"
        }
        if active {
            return isPrecisionActive ? "Precision Aim (\(finePct)%)" : "Aiming • 2nd-Finger Tap Clicks"
        }
        if isPrecisionActive {
            return "Fine Mode (\(finePct)%) • Hold to Aim"
        }
        return "Tap Left • 2-Finger Right • 2×Hold Drag"
    }

    // MARK: - 4 Outer-to-Inner Corner & 2-Stage L-Bend Helpers

    @ViewBuilder
    private func cornerCueBadge(_ corner: PadCorner, arrow: String, arrowFirst: Bool) -> some View {
        let action = widget.cornerAction(for: corner.slot(for: .diagonal))
        if action.effectiveEnabled {
            let p = (startedCorner == corner && activeWaypoint == nil) ? cornerProgress : 0
            let c: Color = action.effectiveHoldWhileArmed ? .orange : corner.color
            let title = action.title
            HStack(spacing: 3) {
                if arrowFirst {
                    Image(systemName: arrow)
                }
                if action.effectiveHoldWhileArmed {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 8.5, weight: .bold))
                }
                Text(title)
                if !arrowFirst {
                    Image(systemName: arrow)
                }
            }
            .font(.system(size: 9.5 + p * 2.5, weight: .bold, design: .rounded))
            .foregroundStyle(c.opacity(0.68 + p * 0.32))
            .padding(.horizontal, 6 + p * 3)
            .padding(.vertical, 3 + p * 1.5)
            .background(c.opacity(0.10 + p * 0.25), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(c.opacity(0.22 + p * 0.55), lineWidth: p > 0.1 ? 1.2 : 0.7)
            )
            .scaleEffect(1.0 + p * 0.14)
        }
    }

    @ViewBuilder
    private func cornerWaypointOverlay(for corner: PadCorner) -> some View {
        let horizAction = widget.cornerAction(for: corner.slot(for: .horizThenIn))
        let vertAction = widget.cornerAction(for: corner.slot(for: .vertThenIn))
        let isTop = (corner == .topLeft || corner == .topRight)
        let isLeft = (corner == .topLeft || corner == .bottomLeft)

        let horizLocked = (activeWaypoint == .horizThenIn)
        let vertLocked = (activeWaypoint == .vertThenIn)
        let horizProg = horizLocked ? 1.0 : ((edgeSlideAxis == .horizThenIn) ? edgeSlideProgress : 0.0)
        let vertProg = vertLocked ? 1.0 : ((edgeSlideAxis == .vertThenIn) ? edgeSlideProgress : 0.0)

        ZStack {
            // Horizontal midpoint waypoint (Top-Mid or Bottom-Mid) — only shown if enabled!
            if horizAction.effectiveEnabled {
                VStack {
                    if !isTop { Spacer() }
                    waypointPill(
                        arrows: corner.horizCueArrows,
                        title: horizLocked ? "Pull \(isTop ? "↓" : "↑") \(horizAction.title)" : horizAction.title,
                        color: corner.color,
                        progress: horizProg,
                        locked: horizLocked
                    )
                    .padding(.top, isTop ? 36 : 0)
                    .padding(.bottom, isTop ? 0 : 9)
                    if isTop { Spacer() }
                }
            }

            // Vertical midpoint waypoint (Left-Mid or Right-Mid) — only shown if enabled!
            if vertAction.effectiveEnabled {
                HStack {
                    if !isLeft { Spacer() }
                    waypointPill(
                        arrows: corner.vertCueArrows,
                        title: vertLocked ? "Pull \(isLeft ? "→" : "←") \(vertAction.title)" : vertAction.title,
                        color: corner.color,
                        progress: vertProg,
                        locked: vertLocked
                    )
                    .padding(.leading, isLeft ? 8 : 0)
                    .padding(.trailing, isLeft ? 0 : 8)
                    if isLeft { Spacer() }
                }
            }
        }
        .transition(.opacity)
    }

    private func waypointPill(arrows: String, title: String, color: Color, progress: CGFloat, locked: Bool) -> some View {
        HStack(spacing: 4) {
            Text(arrows)
                .font(.system(size: 9.5, weight: .black, design: .rounded))
            Text(title)
                .font(.system(size: locked ? 10.5 : 9.5, weight: .bold, design: .rounded))
                .lineLimit(1)
        }
        .padding(.horizontal, locked ? 10 : 7)
        .padding(.vertical, locked ? 5 : 3.5)
        .background(
            locked ? color : color.opacity(0.14 + progress * 0.28),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(locked ? 1.0 : (0.35 + progress * 0.55)), lineWidth: locked ? 1.6 : 0.9)
        )
        .foregroundStyle(locked ? .black : color.opacity(0.85 + progress * 0.15))
        .shadow(color: locked ? color.opacity(0.55) : .clear, radius: 6)
        .scaleEffect(locked ? 1.08 : (1.0 + progress * 0.08))
    }

    private func armCornerAction(_ corner: PadCorner, path: CornerGesturePath) {
        guard padMode != .cornerArmed(corner, path) else { return }
        aimEngageTimer?.invalidate()
        aimEngageTimer = nil
        isHoldingAirPad = false
        padMode = .cornerArmed(corner, path)
        heavyHaptic.impactOccurred(intensity: 0.9)

        let action = widget.cornerAction(for: corner.slot(for: path))
        if action.effectiveHoldWhileArmed {
            ble.sendKey(modifiers: action.modifiers, code: action.keyCode, action: .press)
            activeCornerHoldKey = action.keyCode
        }
    }

    private func releaseActiveCornerHold() {
        guard let key = activeCornerHoldKey else { return }
        activeCornerHoldKey = nil
        ble.sendKey(modifiers: [], code: key, action: .releaseAll)
        lightHaptic.impactOccurred(intensity: 0.65)
    }

    private func fireCornerAction(_ corner: PadCorner, path: CornerGesturePath) {
        if activeCornerHoldKey != nil {
            releaseActiveCornerHold()
            return
        }
        let action = widget.cornerAction(for: corner.slot(for: path))
        ble.sendKey(modifiers: action.modifiers, code: action.keyCode, action: .tap)
        notifyHaptic.notificationOccurred(.success)
    }

    private func detectCornerZone(point: CGPoint, bounds: CGSize) -> PadCorner? {
        guard enableCornerFlicks, bounds.width >= 150, bounds.height >= 130 else { return nil }
        let zoneW = min(74, bounds.width * 0.26)
        let zoneH = min(74, bounds.height * 0.26)

        let isLeft = point.x <= zoneW
        let isRight = point.x >= bounds.width - zoneW
        let isTop = point.y <= zoneH
        let isBottom = point.y >= bounds.height - zoneH

        if isTop && isLeft { return .topLeft }
        if isTop && isRight { return .topRight }
        if isBottom && isLeft { return .bottomLeft }
        if isBottom && isRight { return .bottomRight }
        return nil
    }

    private func isInwardDiagonal(corner: PadCorner, tx: CGFloat, ty: CGFloat) -> Bool {
        let deg = atan2(ty, tx) * 180.0 / .pi
        switch corner {
        case .topLeft:     return deg >= 18.0 && deg <= 72.0       // ↘ toward center (+45°)
        case .topRight:    return deg >= 108.0 && deg <= 162.0     // ↙ toward center (+135°)
        case .bottomLeft:  return deg >= -72.0 && deg <= -18.0     // ↗ toward center (-45°)
        case .bottomRight: return deg >= -162.0 && deg <= -108.0   // ↖ toward center (-135°)
        }
    }

    private func edgeHorizDistance(corner: PadCorner, tx: CGFloat) -> CGFloat {
        switch corner {
        case .topLeft, .bottomLeft:   return tx    // slide right →
        case .topRight, .bottomRight: return -tx   // slide left ←
        }
    }

    private func edgeVertDistance(corner: PadCorner, ty: CGFloat) -> CGFloat {
        switch corner {
        case .topLeft, .topRight:       return ty  // slide down ↓
        case .bottomLeft, .bottomRight: return -ty // slide up ↑
        }
    }

    private func resetCornerState() {
        startedCorner = nil
        cornerProgress = 0
        activeWaypoint = nil
        waypointAnchor = .zero
        edgeSlideAxis = nil
        edgeSlideProgress = 0
    }

    private func triggerClickFlash(_ button: MouseButtonMask) {
        withAnimation(.easeOut(duration: 0.10)) { clickFlashKind = button }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.easeOut(duration: 0.14)) {
                if clickFlashKind == button {
                    clickFlashKind = nil
                }
            }
        }
    }

    private func fireLeftClickHaptic() {
        lightHaptic.impactOccurred(intensity: 0.85)
    }

    private func fireRightClickHaptic() {
        // Distinct double-tick haptic so Right Click feels unmistakably different from Left Click
        mediumHaptic.impactOccurred(intensity: 0.9)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.055) {
            lightHaptic.impactOccurred(intensity: 0.7)
        }
    }

    // MARK: - Single-Finger State Machine

    private func handleSingleBegan(pt: CGPoint, bounds: CGSize, time: CFTimeInterval) {
        stopInertia()
        resetCornerState()
        startedCorner = detectCornerZone(point: pt, bounds: bounds)
        padMode = .touching
        aimEngageTimer?.invalidate()

        // Detect quick follow-up touch for Double-Tap & Hold (Left Click-and-Drag while Aiming)
        let isQuickFollowUp = (startedCorner == nil)
            && (time - lastSingleTapTime < 0.26)
            && (hypot(pt.x - lastSingleTapPoint.x, pt.y - lastSingleTapPoint.y) < 34)
        pendingDoubleTapDrag = isQuickFollowUp

        if isQuickFollowUp {
            aimEngageTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { _ in
                if padMode == .touching && pendingDoubleTapDrag {
                    padMode = .dragAiming
                    isHoldingAirPad = true
                    ble.sendMouseButton(.left, action: .press)
                    heavyHaptic.impactOccurred(intensity: 0.9)
                }
            }
        } else {
            // Starting inside a corner delays gyro slightly so pulling inward / bending along edge never jitters cursor.
            // Center touch waits 185ms so relaxed Omni-Scroll drags catch cleanly without getting trapped in Aiming.
            let delay: TimeInterval = (startedCorner != nil) ? 0.30 : 0.185
            aimEngageTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
                if padMode == .touching && cornerProgress < 0.15 && activeWaypoint == nil && edgeSlideProgress < 0.15 {
                    padMode = .aiming
                    aimStartedTime = CACurrentMediaTime()
                    isHoldingAirPad = true
                    resetCornerState()
                    lightHaptic.impactOccurred(intensity: 0.55)
                }
            }
        }
    }

    private func handleSingleMoved(start: CGPoint, current: CGPoint, time: CFTimeInterval) {
        let tx = current.x - start.x
        let ty = current.y - start.y
        let dist = hypot(tx, ty)

        // Click-and-Drag and Push-to-Talk Corner Hold always stay locked until release
        if padMode == .dragAiming || activeCornerHoldKey != nil {
            return
        }

        // Once actively Aiming: stay locked until release!
        // Only exception: within the first 350ms before the phone has actually moved, a deliberate >= 24pt thumb drag
        // hands off cleanly into Omni-Scroll so relaxed scroll starts never feel "stuck in aiming".
        if padMode == .aiming {
            let withinGrace = (time - aimStartedTime) < aimGraceWindow
            let phoneStationary = hypot(motion.liveDelta.width, motion.liveDelta.height) < 0.18
            if enableThumbScroll && withinGrace && phoneStationary && dist >= aimGraceScrollThreshold {
                isHoldingAirPad = false
                pendingDoubleTapDrag = false
                resetCornerState()
                padMode = .omniScroll
                scrollAccX = current.x
                scrollAccY = current.y
                activeScrollDir = CGSize(width: tx, height: ty)
                lightHaptic.impactOccurred(intensity: 0.75)
                let step = stepPts
                let initTicksX = Int(tx / (step * 1.4))
                let initTicksY = Int(ty / (step * 1.4))
                if initTicksX != 0 || initTicksY != 0 {
                    emitOmniScroll(ticksX: initTicksX, ticksY: initTicksY, haptic: false)
                }
            }
            return
        }

        // Already in active 2D Omni-Scroll
        if padMode == .omniScroll {
            processOmniScrollMove(to: current)
            return
        }

        // 1. Outer-to-Inner Corner Pulls & 2-Stage L-Bends (ONLY when touch started in one of the 4 outer corners!)
        if let corner = startedCorner, enableCornerFlicks {
            // Stage 2: Already reached an edge midpoint waypoint (e.g. BL -> Bottom-Mid) -> now pull inward to arm!
            if let wp = activeWaypoint {
                aimEngageTimer?.invalidate()
                aimEngageTimer = nil
                isHoldingAirPad = false

                if wp == .horizThenIn {
                    let isTop = (corner == .topLeft || corner == .topRight)
                    // Keep anchor hugging the outer edge while sliding along edge before bending inward
                    if isTop {
                        waypointAnchor.y = min(waypointAnchor.y, current.y)
                    } else {
                        waypointAnchor.y = max(waypointAnchor.y, current.y)
                    }
                    let inwardY = isTop ? (current.y - waypointAnchor.y) : (waypointAnchor.y - current.y)

                    if inwardY >= cornerBendInwardArmDist {
                        armCornerAction(corner, path: .horizThenIn)
                    } else if padMode == .cornerArmed(corner, .horizThenIn) && inwardY < cornerBendInwardCancelDist {
                        padMode = .touching
                        lightHaptic.impactOccurred(intensity: 0.5)
                    }
                } else if wp == .vertThenIn {
                    let isLeft = (corner == .topLeft || corner == .bottomLeft)
                    if isLeft {
                        waypointAnchor.x = min(waypointAnchor.x, current.x)
                    } else {
                        waypointAnchor.x = max(waypointAnchor.x, current.x)
                    }
                    let inwardX = isLeft ? (current.x - waypointAnchor.x) : (waypointAnchor.x - current.x)

                    if inwardX >= cornerBendInwardArmDist {
                        armCornerAction(corner, path: .vertThenIn)
                    } else if padMode == .cornerArmed(corner, .vertThenIn) && inwardX < cornerBendInwardCancelDist {
                        padMode = .touching
                        lightHaptic.impactOccurred(intensity: 0.5)
                    }
                }
                return
            }

            // Stage 1A: Direct diagonal inward pull (e.g. ↘ Esc, ↙ +Note, ↗ Dictate, ↖ Enter)
            let diagEnabled = widget.cornerAction(for: corner.slot(for: .diagonal)).effectiveEnabled
            let horizEnabled = widget.cornerAction(for: corner.slot(for: .horizThenIn)).effectiveEnabled
            let vertEnabled = widget.cornerAction(for: corner.slot(for: .vertThenIn)).effectiveEnabled

            let inward = isInwardDiagonal(corner: corner, tx: tx, ty: ty)
            let armedDiag = diagEnabled && inward && dist >= cornerPullArmDist && abs(tx) >= cornerPullAxisMin && abs(ty) >= cornerPullAxisMin

            if armedDiag {
                cornerProgress = 1
                edgeSlideAxis = nil
                edgeSlideProgress = 0
                armCornerAction(corner, path: .diagonal)
                return
            } else if padMode == .cornerArmed(corner, .diagonal) {
                if dist < cornerPullCancelDist || !inward {
                    padMode = .touching
                    cornerProgress = inward ? min(0.9, max(0, (dist - 12) / (cornerPullArmDist - 12))) : 0
                    lightHaptic.impactOccurred(intensity: 0.5)
                }
                return
            }

            // Stage 1B: Horizontal edge slide toward Top-Mid / Bottom-Mid waypoint
            let hEdge = edgeHorizDistance(corner: corner, tx: tx)
            let vEdge = edgeVertDistance(corner: corner, ty: ty)

            if horizEnabled && hEdge >= 14 && hEdge > abs(ty) * 1.4 && abs(ty) <= cornerEdgeBandMax {
                aimEngageTimer?.invalidate()
                aimEngageTimer = nil
                isHoldingAirPad = false
                cornerProgress = 0
                edgeSlideAxis = .horizThenIn
                edgeSlideProgress = min(1.0, max(0, (hEdge - 14) / (cornerEdgeWaypointDist - 14)))

                if hEdge >= cornerEdgeWaypointDist {
                    activeWaypoint = .horizThenIn
                    waypointAnchor = current
                    edgeSlideProgress = 1.0
                    mediumHaptic.impactOccurred(intensity: 0.75)
                }
                return
            }

            // Stage 1C: Vertical edge slide toward Left-Mid / Right-Mid waypoint
            if vertEnabled && vEdge >= 14 && vEdge > abs(tx) * 1.4 && abs(tx) <= cornerEdgeBandMax {
                aimEngageTimer?.invalidate()
                aimEngageTimer = nil
                isHoldingAirPad = false
                cornerProgress = 0
                edgeSlideAxis = .vertThenIn
                edgeSlideProgress = min(1.0, max(0, (vEdge - 14) / (cornerEdgeWaypointDist - 14)))

                if vEdge >= cornerEdgeWaypointDist {
                    activeWaypoint = .vertThenIn
                    waypointAnchor = current
                    edgeSlideProgress = 1.0
                    mediumHaptic.impactOccurred(intensity: 0.75)
                }
                return
            }

            // Stage 1D: Diagonal progress preview while pulling inward before hitting full arm radius
            if diagEnabled && inward && dist >= 12 {
                cornerProgress = min(0.95, max(0, (dist - 12) / (cornerPullArmDist - 12)))
                edgeSlideAxis = nil
                edgeSlideProgress = 0
                aimEngageTimer?.invalidate()
                aimEngageTimer = nil
                isHoldingAirPad = false
                return
            }

            // Stay inside corner state without accidentally jumping into Omni-Scroll!
            cornerProgress = 0
            edgeSlideAxis = nil
            edgeSlideProgress = 0
            return
        }

        // 2. 1-Thumb Omni-Scroll (↑ ↓ ← →) — only from center touch before Aim locks!
        if enableThumbScroll && padMode == .touching {
            if dist >= quickScrollThreshold {
                aimEngageTimer?.invalidate()
                aimEngageTimer = nil
                isHoldingAirPad = false
                pendingDoubleTapDrag = false
                resetCornerState()
                padMode = .omniScroll
                scrollAccX = current.x
                scrollAccY = current.y
                activeScrollDir = CGSize(width: tx, height: ty)
                lightHaptic.impactOccurred(intensity: 0.75)

                // Emit immediate initial tick so short flicks feel instant!
                let step = stepPts
                let initTicksX = Int(tx / (step * 1.4))
                let initTicksY = Int(ty / (step * 1.4))
                if initTicksX != 0 || initTicksY != 0 {
                    emitOmniScroll(ticksX: initTicksX, ticksY: initTicksY, haptic: false)
                }
            }
        }
    }

    private func handleSingleEnded(start: CGPoint, current: CGPoint, velocity: CGPoint, time: CFTimeInterval) {
        aimEngageTimer?.invalidate()
        aimEngageTimer = nil

        let endedMode = padMode
        padMode = .idle
        isHoldingAirPad = false
        pendingDoubleTapDrag = false
        activeScrollDir = .zero
        resetCornerState()

        switch endedMode {
        case .touching:
            // Released quickly without sliding -> crisp 1-Finger Tap Left Click!
            if hypot(current.x - start.x, current.y - start.y) < 14 {
                ble.sendMouseButton(.left, action: .click)
                fireLeftClickHaptic()
                triggerClickFlash(.left)
                lastSingleTapTime = time
                lastSingleTapPoint = current
            }

        case .dragAiming:
            ble.sendMouseButton(.left, action: .release)
            lightHaptic.impactOccurred(intensity: 0.6)

        case .omniScroll:
            let vx = max(-3400, min(3400, velocity.x))
            let vy = max(-3400, min(3400, velocity.y))
            if hypot(vx, vy) >= 150 {
                startInertia(vx: vx, vy: vy)
            }

        case .cornerArmed(let corner, let path):
            fireCornerAction(corner, path: path)

        case .aiming, .pinchZoom, .idle:
            break
        }
    }

    private func handleSingleCancelled() {
        aimEngageTimer?.invalidate()
        aimEngageTimer = nil
        if padMode == .dragAiming {
            ble.sendMouseButton(.left, action: .release)
        }
        releaseActiveCornerHold()
        isHoldingAirPad = false
        pendingDoubleTapDrag = false
        resetCornerState()
        if padMode != .pinchZoom {
            padMode = .idle
        }
        activeScrollDir = .zero
    }

    // MARK: - Two-Finger Tap (Right Click), Aim+2nd-Finger Tap (Precision Left Click), Pinch Zoom & 2-Finger Pan

    private func handleTwoFingerBegan(dist: CGFloat, mid: CGPoint, time: CFTimeInterval) {
        stopInertia()
        aimEngageTimer?.invalidate()
        aimEngageTimer = nil
        pendingDoubleTapDrag = false
        releaseActiveCornerHold()
        resetCornerState()

        if padMode == .dragAiming {
            ble.sendMouseButton(.left, action: .release)
            padMode = .idle
            isHoldingAirPad = false
            twoFingerWasAiming = false
        } else if padMode == .aiming {
            // Keep Aim alive momentarily so a quick 2nd-finger tap fires a zero-jitter Precision Left Click!
            twoFingerWasAiming = true
        } else {
            isHoldingAirPad = false
            padMode = .idle
            twoFingerWasAiming = false
        }

        twoFingerStartDist = dist
        twoFingerStartMid = mid
        twoFingerLocked = false
        pinchAcc = dist
        pinchSteps = 0
        pinchLastDir = 0
        scrollAccX = mid.x
        scrollAccY = mid.y
    }

    private func handleTwoFingerMoved(dist: CGFloat, mid: CGPoint, time: CFTimeInterval) {
        if !twoFingerLocked {
            let pinchDelta = dist - twoFingerStartDist
            let panDelta = hypot(mid.x - twoFingerStartMid.x, mid.y - twoFingerStartMid.y)

            if enablePinchZoom && abs(pinchDelta) >= 16 && abs(pinchDelta) >= panDelta * 0.75 {
                twoFingerLocked = true
                twoFingerWasAiming = false
                isHoldingAirPad = false
                padMode = .pinchZoom
                pinchAcc = twoFingerStartDist
                pinchSteps = 0
                pinchLastDir = pinchDelta > 0 ? 1 : -1

                // Engage temporary modifier for scroll-based zoom modes
                if pinchMode == .ctrlScroll {
                    ble.holdTemporaryModifiers(.ctrl)
                    pinchTempModActive = true
                } else if pinchMode == .cmdScroll {
                    ble.holdTemporaryModifiers(.gui)
                    pinchTempModActive = true
                }
                mediumHaptic.impactOccurred(intensity: 0.7)
            } else if panDelta >= 16 && panDelta > abs(pinchDelta) * 1.2 {
                twoFingerLocked = true
                twoFingerWasAiming = false
                isHoldingAirPad = false
                padMode = .omniScroll
                scrollAccX = mid.x
                scrollAccY = mid.y
                lightHaptic.impactOccurred(intensity: 0.65)
            } else {
                return
            }
        }

        if padMode == .pinchZoom {
            let pinchStep: CGFloat = (pinchMode == .cmdPlusMinus) ? 24.0 : 10.0
            let delta = dist - pinchAcc
            if abs(delta) >= pinchStep {
                let steps = Int(delta / pinchStep)
                pinchAcc += CGFloat(steps) * pinchStep
                emitPinchZoom(steps: steps)
            }
        } else if padMode == .omniScroll {
            processOmniScrollMove(to: mid)
        }
    }

    private func handleTwoFingerEnded(
        velocity: CGPoint,
        duration: CFTimeInterval,
        maxDistDelta: CGFloat,
        maxMidTravel: CGFloat,
        secondFingerTravel: CGFloat,
        primaryStillDown: Bool,
        time: CFTimeInterval
    ) -> Bool {
        let wasLocked = twoFingerLocked
        let wasAiming = twoFingerWasAiming
        let endedMode = padMode

        twoFingerLocked = false
        twoFingerWasAiming = false

        if pinchTempModActive {
            ble.holdTemporaryModifiers([])
            pinchTempModActive = false
        }

        // Case 1: Hold-to-Aim + quick 2nd-finger tap -> Zero-jitter Precision Left Click while staying in Aim!
        if !wasLocked && wasAiming && primaryStillDown && duration < 0.24 && secondFingerTravel < 16 && maxDistDelta < 16 {
            ble.sendMouseButton(.left, action: .click)
            fireLeftClickHaptic()
            triggerClickFlash(.left)
            padMode = .aiming
            isHoldingAirPad = true
            return true
        }

        // Case 2: Quick 2-finger tap (neither pinch nor pan) -> MacBook-style Right Click!
        if !wasLocked && !wasAiming && duration < 0.24 && maxDistDelta < 15 && maxMidTravel < 15 {
            ble.sendMouseButton(.right, action: .click)
            fireRightClickHaptic()
            triggerClickFlash(.right)
            padMode = .idle
            isHoldingAirPad = false
            activeScrollDir = .zero
            return false
        }

        padMode = .idle
        isHoldingAirPad = false
        activeScrollDir = .zero

        if endedMode == .omniScroll {
            let vx = max(-3400, min(3400, velocity.x))
            let vy = max(-3400, min(3400, velocity.y))
            if hypot(vx, vy) >= 150 {
                startInertia(vx: vx, vy: vy)
            }
        }
        return false
    }

    private func emitPinchZoom(steps: Int) {
        guard steps != 0 else { return }
        pinchSteps += steps
        pinchLastDir = steps > 0 ? 1 : -1

        switch pinchMode {
        case .cmdPlusMinus:
            let key: HIDKeyCode = steps > 0 ? .equal : .minus
            let count = min(3, abs(steps))
            for _ in 0..<count {
                ble.sendKey(modifiers: [.gui], code: key, action: .tap)
            }
        case .ctrlScroll, .cmdScroll:
            ble.sendMouseMove(dx: 0, dy: 0, wheel: steps)
        }
        lightHaptic.impactOccurred(intensity: 0.55)
    }

    // MARK: - 2D Omni-Scroll & 2D Inertia

    private func processOmniScrollMove(to point: CGPoint) {
        let step = stepPts
        let dx = point.x - scrollAccX
        let dy = point.y - scrollAccY

        var ticksX = 0
        var ticksY = 0

        if abs(dx) >= step {
            ticksX = Int(dx / step)
            scrollAccX += CGFloat(ticksX) * step
        }
        if abs(dy) >= step {
            ticksY = Int(dy / step)
            scrollAccY += CGFloat(ticksY) * step
        }

        if ticksX != 0 || ticksY != 0 {
            activeScrollDir = CGSize(width: CGFloat(ticksX), height: CGFloat(ticksY))
            emitOmniScroll(ticksX: ticksX, ticksY: ticksY, haptic: true)
        }
    }

    private func emitOmniScroll(ticksX: Int, ticksY: Int, haptic: Bool) {
        guard ticksX != 0 || ticksY != 0 else { return }
        let dir = invertScroll ? -1 : 1
        ble.sendMouseMove(dx: 0, dy: 0, wheel: -ticksY * dir, pan: -ticksX * dir)
        if haptic {
            lightHaptic.impactOccurred(intensity: 0.30)
        }
    }

    private func startInertia(vx: CGFloat, vy: CGFloat) {
        stopInertia()
        inertiaVelX = vx
        inertiaVelY = vy
        inertiaAccX = 0
        inertiaAccY = 0
        isCoasting = true

        let dt: CGFloat = 1.0 / 60.0
        inertiaTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(dt), repeats: true) { _ in
            inertiaAccX += inertiaVelX * dt
            inertiaAccY += inertiaVelY * dt

            let step = stepPts
            var ticksX = 0
            var ticksY = 0

            if abs(inertiaAccX) >= step {
                ticksX = Int(inertiaAccX / step)
                inertiaAccX -= CGFloat(ticksX) * step
            }
            if abs(inertiaAccY) >= step {
                ticksY = Int(inertiaAccY / step)
                inertiaAccY -= CGFloat(ticksY) * step
            }

            if ticksX != 0 || ticksY != 0 {
                emitOmniScroll(ticksX: ticksX, ticksY: ticksY, haptic: false)
            }

            inertiaVelX *= 0.935
            inertiaVelY *= 0.935
            if hypot(inertiaVelX, inertiaVelY) < 35 {
                stopInertia()
            }
        }
    }

    private func stopInertia() {
        inertiaTimer?.invalidate()
        inertiaTimer = nil
        inertiaVelX = 0
        inertiaVelY = 0
        inertiaAccX = 0
        inertiaAccY = 0
        isCoasting = false
    }

    private func cleanupAllGestures() {
        aimEngageTimer?.invalidate()
        aimEngageTimer = nil
        stopInertia()
        if padMode == .dragAiming {
            ble.sendMouseButton(.left, action: .release)
        }
        releaseActiveCornerHold()
        if pinchTempModActive {
            ble.holdTemporaryModifiers([])
            pinchTempModActive = false
        }
        padMode = .idle
        isHoldingAirPad = false
        pendingDoubleTapDrag = false
        twoFingerWasAiming = false
        activeScrollDir = .zero
        resetCornerState()
    }
}

// MARK: - Integrated Record (Handy) Trigger Bar Inside Main Air Motion Pad

private struct IntegratedPadRecordBar: View {
    let widget: RemoteWidget
    let width: CGFloat
    @ObservedObject var ble: BLEManager
    @Binding var isRecording: Bool
    let onToggleAutoEnter: () -> Void

    @State private var touching = false
    @State private var isArmed = false
    @State private var armTimer: Timer?
    @State private var remaining: Double?
    @State private var timer: Timer?
    @State private var swipeOffset: CGFloat = 0
    @State private var justSentFlash = false

    private let holdArmDelay: TimeInterval = 0.20
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let heavyHaptic = UIImpactFeedbackGenerator(style: .heavy)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    private var recordBadge: String {
        let mods = widget.effectiveRecordModifiers.symbolString
        let key = widget.effectiveRecordKey.displayName
        return mods.isEmpty ? key : "\(mods) \(key)"
    }

    var body: some View {
        ZStack {
            if let remaining {
                countdownPill(remaining: remaining)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                recordPill
            }
        }
        .animation(.easeInOut(duration: 0.16), value: remaining != nil)
        .onDisappear {
            armTimer?.invalidate()
            armTimer = nil
            touching = false
            if isArmed {
                isArmed = false
                isRecording = false
                ble.sendKey(modifiers: [], code: widget.effectiveRecordKey, action: .releaseAll)
            }
            cancelCountdown(silent: true)
        }
    }

    private var recordPill: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(justSentFlash ? Color.green : (isArmed ? Color.orange : Color.orange.opacity(touching ? 0.45 : 0.24)))
                    .frame(width: 28, height: 28)
                Image(systemName: justSentFlash ? "checkmark" : (isArmed ? "waveform" : "mic.fill"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle((isArmed || justSentFlash) ? .black : .orange)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(justSentFlash ? "Sent Enter ↵" : (isArmed ? "Listening… release to finish" : (touching ? "Keep holding…" : "Hold to Record")))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(justSentFlash ? .green : (isArmed ? .orange : .white))
                    .lineLimit(1)

                if width >= 195 && !isArmed && !justSentFlash {
                    Text(recordBadge)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.orange.opacity(0.75))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if width >= 190 && !isArmed {
                Button {
                    onToggleAutoEnter()
                    lightHaptic.impactOccurred()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "return")
                            .font(.system(size: 9, weight: .bold))
                        Text(widget.effectiveRecordAutoEnter ? String(format: "%.1fs", widget.effectiveRecordAutoEnterDelay) : "Off")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        widget.effectiveRecordAutoEnter ? Color.green.opacity(0.22) : Color.white.opacity(0.08),
                        in: Capsule()
                    )
                    .foregroundStyle(widget.effectiveRecordAutoEnter ? .green : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            justSentFlash
                ? Color.green.opacity(0.20)
                : (isArmed ? Color.orange.opacity(0.32) : (touching ? Color.orange.opacity(0.18) : Color.orange.opacity(0.11))),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    justSentFlash ? Color.green : (isArmed ? Color.orange : Color.orange.opacity(0.45)),
                    lineWidth: (isArmed || justSentFlash) ? 1.8 : 1.0
                )
        )
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !touching {
                        touching = true
                        armTimer?.invalidate()
                        armTimer = Timer.scheduledTimer(withTimeInterval: holdArmDelay, repeats: false) { _ in
                            if touching && !isArmed {
                                isArmed = true
                                isRecording = true
                                ble.sendKey(modifiers: widget.effectiveRecordModifiers, code: widget.effectiveRecordKey, action: .press)
                                heavyHaptic.impactOccurred()
                            }
                        }
                    }
                }
                .onEnded { _ in
                    armTimer?.invalidate()
                    armTimer = nil
                    touching = false
                    if isArmed {
                        isArmed = false
                        isRecording = false
                        ble.sendKey(modifiers: [], code: widget.effectiveRecordKey, action: .releaseAll)
                        lightHaptic.impactOccurred()
                        if widget.effectiveRecordAutoEnter {
                            startCountdown()
                        }
                    }
                }
        )
    }

    private func countdownPill(remaining: Double) -> some View {
        let delay = max(0.1, widget.effectiveRecordAutoEnterDelay)
        let progress = max(0, min(1, remaining / delay))

        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.green.opacity(0.14))

            GeometryReader { geo in
                Capsule()
                    .fill(Color.green.opacity(0.30))
                    .frame(width: geo.size.width * progress)
            }
            .clipShape(Capsule())

            HStack(spacing: 7) {
                Button {
                    cancelCountdown(silent: false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.16), in: Circle())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Text(String(format: "Enter %.1fs", remaining))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if width >= 225 {
                    Text("• Tap Now / Swipe ✕")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Button {
                    fireEnterNow()
                } label: {
                    HStack(spacing: 2) {
                        Text("Now")
                        Image(systemName: "return")
                    }
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.green, in: Capsule())
                    .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            Capsule()
                .strokeBorder(Color.green.opacity(0.88), lineWidth: 1.6)
        )
        .offset(x: swipeOffset)
        .opacity(max(0.25, 1.0 - Double(abs(swipeOffset)) / 160.0))
        .contentShape(Capsule())
        .onTapGesture {
            fireEnterNow()
        }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    swipeOffset = value.translation.width
                    if abs(value.translation.width) > 85 {
                        cancelCountdown(silent: false)
                    }
                }
                .onEnded { value in
                    if abs(value.translation.width) > 45 || abs(value.predictedEndTranslation.width) > 100 {
                        cancelCountdown(silent: false)
                    } else {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            swipeOffset = 0
                        }
                    }
                }
        )
    }

    private func startCountdown() {
        cancelCountdown(silent: true)
        swipeOffset = 0
        remaining = widget.effectiveRecordAutoEnterDelay

        let tick: Double = 0.05
        timer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { _ in
            guard let current = remaining else {
                cancelCountdown(silent: true)
                return
            }
            let next = current - tick
            if next <= 0 {
                fireEnterNow()
            } else {
                remaining = next
            }
        }
    }

    private func fireEnterNow() {
        timer?.invalidate()
        timer = nil
        remaining = nil
        swipeOffset = 0

        ble.sendKey(code: .enter)
        notifyHaptic.notificationOccurred(.success)

        withAnimation(.easeInOut(duration: 0.15)) { justSentFlash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            withAnimation(.easeInOut(duration: 0.2)) { justSentFlash = false }
        }
    }

    private func cancelCountdown(silent: Bool) {
        let wasActive = remaining != nil
        timer?.invalidate()
        timer = nil
        withAnimation(.easeOut(duration: 0.15)) {
            remaining = nil
            swipeOffset = 0
        }
        if wasActive && !silent {
            notifyHaptic.notificationOccurred(.warning)
        }
    }
}

// MARK: - Dedicated Bottom Left | Right Click Split Bar (Zero Scroll Conflict)

private struct BottomClickBar: View {
    let tint: Color
    @ObservedObject var ble: BLEManager

    @State private var leftTouching = false
    @State private var leftHoldingDrag = false
    @State private var leftHoldTimer: Timer?
    @State private var leftFlash = false

    @State private var rightTouching = false
    @State private var rightFlash = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    var body: some View {
        HStack(spacing: 6) {
            // LEFT CLICK (tap = click, hold ≥ 180ms = hold-to-drag)
            HStack(spacing: 6) {
                Image(systemName: leftHoldingDrag ? "hand.tap.fill" : "cursorarrow.click")
                    .font(.system(size: 13, weight: .bold))
                Text(leftHoldingDrag ? "Holding Left (Drag)" : "Left Click")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
            .foregroundStyle((leftHoldingDrag || leftFlash || leftTouching) ? tint : .white.opacity(0.88))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                (leftHoldingDrag || leftFlash)
                    ? tint.opacity(0.28)
                    : (leftTouching ? tint.opacity(0.16) : Color.white.opacity(0.075)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        (leftHoldingDrag || leftFlash) ? tint.opacity(0.9) : Color.white.opacity(0.12),
                        lineWidth: leftHoldingDrag ? 1.8 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !leftTouching {
                            leftTouching = true
                            leftHoldTimer?.invalidate()
                            leftHoldTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { _ in
                                if leftTouching && !leftHoldingDrag {
                                    leftHoldingDrag = true
                                    ble.sendMouseButton(.left, action: .press)
                                    mediumHaptic.impactOccurred(intensity: 0.85)
                                }
                            }
                        }
                    }
                    .onEnded { _ in
                        leftHoldTimer?.invalidate()
                        leftHoldTimer = nil
                        leftTouching = false
                        if leftHoldingDrag {
                            leftHoldingDrag = false
                            ble.sendMouseButton(.left, action: .release)
                            lightHaptic.impactOccurred(intensity: 0.5)
                        } else {
                            ble.sendMouseButton(.left, action: .click)
                            lightHaptic.impactOccurred(intensity: 0.85)
                            withAnimation(.easeOut(duration: 0.08)) { leftFlash = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                withAnimation(.easeOut(duration: 0.12)) { leftFlash = false }
                            }
                        }
                    }
            )

            // RIGHT CLICK (crisp tap with distinct double-tick haptic)
            HStack(spacing: 6) {
                Image(systemName: "cursorarrow.click.2")
                    .font(.system(size: 13, weight: .bold))
                Text("Right Click")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
            .foregroundStyle((rightFlash || rightTouching) ? .indigo : .white.opacity(0.88))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                rightFlash
                    ? Color.indigo.opacity(0.32)
                    : (rightTouching ? Color.indigo.opacity(0.18) : Color.white.opacity(0.075)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        rightFlash ? Color.indigo.opacity(0.9) : Color.white.opacity(0.12),
                        lineWidth: rightFlash ? 1.6 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !rightTouching {
                            rightTouching = true
                        }
                    }
                    .onEnded { _ in
                        rightTouching = false
                        ble.sendMouseButton(.right, action: .click)
                        mediumHaptic.impactOccurred(intensity: 0.9)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.055) {
                            lightHaptic.impactOccurred(intensity: 0.7)
                        }
                        withAnimation(.easeOut(duration: 0.08)) { rightFlash = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                            withAnimation(.easeOut(duration: 0.12)) { rightFlash = false }
                        }
                    }
            )
        }
        .onDisappear {
            leftHoldTimer?.invalidate()
            leftHoldTimer = nil
            if leftHoldingDrag {
                ble.sendMouseButton(.left, action: .release)
                leftHoldingDrag = false
            }
        }
    }
}

// MARK: - 2. Trackpad

private struct TrackpadWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager
    let sensitivity: Double
    let precisionMultiplier: Double

    @State private var lastLoc: CGPoint?
    @State private var residualX: CGFloat = 0
    @State private var residualY: CGFloat = 0
    @State private var dragging = false
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private var tint: Color { widget.accent.color }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(dragging ? tint.opacity(0.16) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(dragging ? tint.opacity(0.8) : Color.white.opacity(0.12), lineWidth: dragging ? 2 : 1)
                )

            VStack(spacing: 4) {
                Image(systemName: widget.icon)
                    .font(.system(size: min(26, size.height * 0.25), weight: .semibold))
                    .foregroundStyle(dragging ? tint : .secondary)
                if size.height >= 64 {
                    Text(widget.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if size.height >= 110 {
                    Text("Drag to Move • Tap Click")
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .padding(6)
            .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    dragging = true
                    if let prev = lastLoc {
                        let gain = (CGFloat(sensitivity) / 9.0) * CGFloat(precisionMultiplier)
                        residualX += (value.location.x - prev.x) * gain
                        residualY += (value.location.y - prev.y) * gain

                        let dx = Int(residualX.rounded(.towardZero))
                        let dy = Int(residualY.rounded(.towardZero))

                        residualX -= CGFloat(dx)
                        residualY -= CGFloat(dy)

                        if dx != 0 || dy != 0 {
                            ble.sendMouseMove(dx: dx, dy: dy)
                        }
                    }
                    lastLoc = value.location
                }
                .onEnded { _ in
                    dragging = false
                    lastLoc = nil
                    residualX = 0
                    residualY = 0
                }
        )
        .simultaneousGesture(
            TapGesture().onEnded {
                ble.sendMouseButton(.left, action: .click)
                lightHaptic.impactOccurred()
            }
        )
    }
}

// MARK: - 3. Scroll Rail (Trackpad-Style Flick Inertia)

private struct ScrollWheelWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager

    @AppStorage("airremote.scrollSpeed") private var scrollSpeed: Double = 1.4
    @AppStorage("airremote.invertScroll") private var invertScroll: Bool = false

    @State private var scrollAcc: CGFloat = 0
    @State private var dragging = false
    @State private var lastDragPos: CGFloat?
    @State private var lastDragTime: CFTimeInterval = 0
    @State private var smoothedVelocity: CGFloat = 0 // pts / sec

    @State private var inertiaVelocity: CGFloat = 0
    @State private var inertiaAcc: CGFloat = 0
    @State private var inertiaTimer: Timer?
    @State private var isCoasting = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)

    private var isHorizontal: Bool { size.width > size.height * 1.6 }
    private var stepPts: CGFloat { max(5.0, 14.0 / CGFloat(max(0.4, scrollSpeed))) }
    private var isActive: Bool { dragging || isCoasting }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isActive ? widget.accent.color.opacity(dragging ? 0.19 : 0.12) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isActive ? widget.accent.color.opacity(dragging ? 0.85 : 0.55) : Color.white.opacity(0.12),
                            lineWidth: dragging ? 1.8 : 1
                        )
                )

            Group {
                if isHorizontal {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.left")
                            .opacity(isCoasting && inertiaVelocity < 0 ? 1.0 : 0.65)
                        Text(isCoasting ? "GLIDE" : widget.title.uppercased())
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .opacity(isCoasting && inertiaVelocity > 0 ? 1.0 : 0.65)
                    }
                } else {
                    VStack(spacing: 5) {
                        Image(systemName: "chevron.up")
                            .opacity(isCoasting && inertiaVelocity < 0 ? 1.0 : 0.65)
                        if size.height >= 72 {
                            Text(isCoasting ? "GLIDE" : widget.title.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        Image(systemName: "chevron.down")
                            .opacity(isCoasting && inertiaVelocity > 0 ? 1.0 : 0.65)
                    }
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(isActive ? widget.accent.color : .secondary)
            .padding(4)
            .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let now = CACurrentMediaTime()
                    let primary = isHorizontal ? value.translation.width : value.translation.height

                    if !dragging {
                        // Touching down immediately stops any active coasting (just like iOS!)
                        stopInertia()
                        dragging = true
                        scrollAcc = primary
                        lastDragPos = primary
                        lastDragTime = now
                        smoothedVelocity = 0
                        return
                    }

                    // Measure instantaneous finger velocity (EMA-smoothed)
                    if let prev = lastDragPos {
                        let dt = now - lastDragTime
                        if dt > 0.002 && dt < 0.2 {
                            let instVel = (primary - prev) / CGFloat(dt)
                            smoothedVelocity = smoothedVelocity * 0.45 + instVel * 0.55
                        }
                    }
                    lastDragPos = primary
                    lastDragTime = now

                    let step = stepPts
                    let delta = primary - scrollAcc
                    if abs(delta) >= step {
                        let ticks = Int(delta / step)
                        scrollAcc += CGFloat(ticks) * step
                        emitScroll(ticks: ticks, haptic: true)
                    }
                }
                .onEnded { value in
                    let now = CACurrentMediaTime()
                    let dtSinceMove = now - lastDragTime
                    dragging = false
                    scrollAcc = 0
                    lastDragPos = nil

                    // Only launch inertia if the finger was still moving right before lift
                    guard dtSinceMove < 0.09 else {
                        smoothedVelocity = 0
                        return
                    }

                    // Blend measured velocity with SwiftUI's predicted fling velocity, clamped safely
                    let predDelta = isHorizontal
                        ? (value.predictedEndTranslation.width - value.translation.width)
                        : (value.predictedEndTranslation.height - value.translation.height)
                    let predVel = predDelta * 4.2
                    let combined = (smoothedVelocity * 0.65 + predVel * 0.35)
                    let clampedVel = max(-3600, min(3600, combined))
                    smoothedVelocity = 0

                    if abs(clampedVel) >= 140 {
                        startInertia(initialVelocity: clampedVel)
                    }
                }
        )
        .onDisappear {
            stopInertia()
        }
    }

    private func emitScroll(ticks: Int, haptic: Bool) {
        guard ticks != 0 else { return }
        let dir = invertScroll ? -1 : 1
        if isHorizontal {
            ble.sendMouseMove(dx: 0, dy: 0, wheel: 0, pan: -ticks * dir)
        } else {
            ble.sendMouseMove(dx: 0, dy: 0, wheel: -ticks * dir)
        }
        if haptic {
            lightHaptic.impactOccurred(intensity: 0.35)
        }
    }

    private func startInertia(initialVelocity: CGFloat) {
        stopInertia()
        inertiaVelocity = initialVelocity
        inertiaAcc = 0
        isCoasting = true

        let dt: CGFloat = 1.0 / 60.0
        inertiaTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(dt), repeats: true) { _ in
            inertiaAcc += inertiaVelocity * dt
            let step = stepPts
            if abs(inertiaAcc) >= step {
                let ticks = Int(inertiaAcc / step)
                inertiaAcc -= CGFloat(ticks) * step
                emitScroll(ticks: ticks, haptic: false)
            }

            // Smooth UIScrollView-like exponential deceleration
            inertiaVelocity *= 0.935
            if abs(inertiaVelocity) < 35 {
                stopInertia()
            }
        }
    }

    private func stopInertia() {
        inertiaTimer?.invalidate()
        inertiaTimer = nil
        inertiaVelocity = 0
        inertiaAcc = 0
        isCoasting = false
    }
}

// MARK: - 4. Mouse Click Button (Holdable)

private struct MouseButtonWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager

    @State private var pressed = false
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private var tint: Color { widget.accent.color }

    var body: some View {
        Group {
            if size.height < 64 && size.width > 100 {
                HStack(spacing: 6) {
                    Image(systemName: widget.icon)
                        .font(.system(size: 15, weight: .semibold))
                    Text(widget.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: widget.icon)
                        .font(.system(size: size.height >= 100 ? 26 : 18, weight: .semibold))
                    if size.height >= 48 {
                        Text(widget.title)
                            .font(size.height >= 100 ? .headline.weight(.semibold) : .caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
        }
        .padding(6)
        .foregroundStyle(pressed ? tint : .white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            pressed ? tint.opacity(0.30) : Color.white.opacity(0.09),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(pressed ? tint : Color.white.opacity(0.14), lineWidth: pressed ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed {
                        pressed = true
                        ble.sendMouseButton(widget.mouseButton, action: .press)
                        mediumHaptic.impactOccurred()
                    }
                }
                .onEnded { _ in
                    if pressed {
                        pressed = false
                        ble.sendMouseButton(widget.mouseButton, action: .release)
                        lightHaptic.impactOccurred(intensity: 0.6)
                    }
                }
        )
    }
}

// MARK: - 5. Dictate (Handy) + Swipe-to-Cancel Auto-Enter

private struct DictateWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager
    let onToggleAutoEnter: () -> Void

    @State private var touching = false
    @State private var isArmed = false
    @State private var armTimer: Timer?
    @State private var remaining: Double?
    @State private var timer: Timer?
    @State private var swipeOffset: CGFloat = 0
    @State private var justSentFlash = false

    private let holdArmDelay: TimeInterval = 0.25
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let heavyHaptic = UIImpactFeedbackGenerator(style: .heavy)
    private let notifyHaptic = UINotificationFeedbackGenerator()
    private var tint: Color { widget.accent.color }

    var body: some View {
        Group {
            if let rem = remaining {
                countdownView(remaining: rem)
            } else {
                triggerView
            }
        }
        .onDisappear {
            armTimer?.invalidate()
            armTimer = nil
            if isArmed {
                ble.sendKey(modifiers: [], code: widget.keyCode, action: .releaseAll)
                isArmed = false
            }
            touching = false
            cancelCountdown(silent: true)
        }
    }

    private var triggerView: some View {
        let isWide = size.width >= 200
        return Group {
            if isWide {
                HStack(spacing: 12) {
                    micBadge
                    VStack(alignment: .leading, spacing: 2) {
                        Text(justSentFlash ? "Sent Enter ↵" : (isArmed ? "Listening..." : widget.title))
                            .font(size.height >= 120 ? .title3.weight(.bold) : .subheadline.weight(.bold))
                            .foregroundStyle(justSentFlash ? .green : (isArmed ? tint : .white))
                            .lineLimit(1)
                        if size.height >= 56 {
                            Text(subtitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle((isArmed || touching) ? tint : .secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if size.width >= 205 {
                        autoEnterPill
                    }
                }
                .padding(.horizontal, 16)
            } else {
                VStack(spacing: 6) {
                    micBadge
                    if size.height >= 64 {
                        Text(justSentFlash ? "Sent ↵" : widget.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(justSentFlash ? .green : .white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .padding(6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            justSentFlash
                ? Color.green.opacity(0.18)
                : (isArmed ? tint.opacity(0.28) : (touching ? tint.opacity(0.17) : tint.opacity(0.11))),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    justSentFlash ? Color.green : (isArmed ? tint : (touching ? tint.opacity(0.75) : tint.opacity(0.45))),
                    lineWidth: (isArmed || justSentFlash) ? 2.2 : 1.2
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !touching {
                        touching = true
                        armTimer?.invalidate()
                        // Require holding 250ms before triggering Handy so accidental brushes are ignored!
                        armTimer = Timer.scheduledTimer(withTimeInterval: holdArmDelay, repeats: false) { _ in
                            if touching && !isArmed {
                                isArmed = true
                                ble.sendKey(modifiers: widget.modifiers, code: widget.keyCode, action: .press)
                                heavyHaptic.impactOccurred()
                            }
                        }
                    }
                }
                .onEnded { _ in
                    armTimer?.invalidate()
                    armTimer = nil
                    touching = false
                    if isArmed {
                        isArmed = false
                        ble.sendKey(modifiers: [], code: widget.keyCode, action: .releaseAll)
                        lightHaptic.impactOccurred()
                        if widget.autoEnterEnabled {
                            startCountdown()
                        }
                    }
                }
        )
    }

    private var micBadge: some View {
        let d: CGFloat = size.height < 56 ? 30 : 40
        return ZStack {
            Circle()
                .fill(justSentFlash ? Color.green : (isArmed ? tint : tint.opacity(touching ? 0.42 : 0.22)))
                .frame(width: d, height: d)
            Image(systemName: justSentFlash ? "checkmark" : (isArmed ? "waveform" : widget.icon))
                .font(.system(size: d * 0.45, weight: .bold))
                .foregroundStyle((isArmed || justSentFlash) ? .black : tint)
        }
    }

    private var autoEnterPill: some View {
        Button {
            onToggleAutoEnter()
            lightHaptic.impactOccurred()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "return")
                    .font(.caption2.weight(.bold))
                Text(widget.autoEnterEnabled ? String(format: "%.1fs", widget.autoEnterDelay) : "Off")
                    .font(.caption2.monospacedDigit().weight(.semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                widget.autoEnterEnabled ? Color.green.opacity(0.22) : Color.white.opacity(0.08),
                in: Capsule()
            )
            .foregroundStyle(widget.autoEnterEnabled ? .green : .secondary)
        }
        .buttonStyle(.plain)
    }

    private var subtitle: String {
        if justSentFlash { return "Dictation submitted" }
        if isArmed { return "\(widget.shortcutBadge) active — release to finish" }
        if touching { return "Keep holding..." }
        if widget.autoEnterEnabled {
            return String(format: "Hold 0.25s (%@) • Auto-Enter %.1fs", widget.shortcutBadge, widget.autoEnterDelay)
        }
        return "Hold 0.25s • \(widget.shortcutBadge)"
    }

    private func countdownView(remaining: Double) -> some View {
        let progress = max(0, min(1, remaining / max(0.1, widget.autoEnterDelay)))

        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.green.opacity(0.12))

            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.green.opacity(0.26))
                    .frame(width: geo.size.width * progress)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            HStack(spacing: 8) {
                Button {
                    cancelCountdown(silent: false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.14), in: Circle())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 1) {
                    Text(String(format: "Enter %.1fs", remaining))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if size.width >= 180 {
                        Text("Tap to send now • Swipe to cancel")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.green)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 2)

                if size.width >= 160 {
                    Button {
                        fireEnterNow()
                    } label: {
                        HStack(spacing: 3) {
                            Text("Now")
                            Image(systemName: "return")
                        }
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.green, in: Capsule())
                        .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.green.opacity(0.85), lineWidth: 1.8)
        )
        .offset(x: swipeOffset)
        .opacity(max(0.25, 1.0 - Double(abs(swipeOffset)) / 180.0))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {
            fireEnterNow()
        }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    swipeOffset = value.translation.width
                    if abs(value.translation.width) > 90 {
                        cancelCountdown(silent: false)
                    }
                }
                .onEnded { value in
                    if abs(value.translation.width) > 50 || abs(value.predictedEndTranslation.width) > 110 {
                        cancelCountdown(silent: false)
                    } else {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            swipeOffset = 0
                        }
                    }
                }
        )
    }

    private func startCountdown() {
        cancelCountdown(silent: true)
        swipeOffset = 0
        remaining = widget.autoEnterDelay

        let tick: Double = 0.05
        timer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { _ in
            guard let current = remaining else {
                cancelCountdown(silent: true)
                return
            }
            let next = current - tick
            if next <= 0 {
                fireEnterNow()
            } else {
                remaining = next
            }
        }
    }

    private func fireEnterNow() {
        timer?.invalidate()
        timer = nil
        remaining = nil
        swipeOffset = 0

        ble.sendKey(code: .enter)
        notifyHaptic.notificationOccurred(.success)

        withAnimation(.easeInOut(duration: 0.15)) { justSentFlash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            withAnimation(.easeInOut(duration: 0.2)) { justSentFlash = false }
        }
    }

    private func cancelCountdown(silent: Bool) {
        let wasActive = remaining != nil
        timer?.invalidate()
        timer = nil
        withAnimation(.easeOut(duration: 0.15)) {
            remaining = nil
            swipeOffset = 0
        }
        if wasActive && !silent {
            notifyHaptic.notificationOccurred(.warning)
        }
    }
}

// MARK: - 6. Keyboard Shortcut Widget

private struct ShortcutWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager

    @State private var pressed = false
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    private var tint: Color { widget.accent.color }
    private var isNeutral: Bool { widget.accent == .neutral }

    var body: some View {
        let content = VStack(spacing: 3) {
            Image(systemName: widget.icon)
                .font(.system(size: size.height >= 75 ? 20 : 14, weight: .semibold))
                .foregroundStyle(isNeutral ? .white : tint)

            if size.height >= 44 && size.width >= 48 {
                Text(widget.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            if size.height >= 72 {
                Text(widget.shortcutBadge)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            pressed
                ? tint.opacity(0.28)
                : (isNeutral ? Color.white.opacity(0.08) : tint.opacity(0.12)),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    pressed ? tint : (isNeutral ? Color.white.opacity(0.12) : tint.opacity(0.35)),
                    lineWidth: pressed ? 1.8 : 1
                )
        )

        if widget.holdMode {
            content
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !pressed {
                                pressed = true
                                ble.sendKey(modifiers: widget.modifiers, code: widget.keyCode, action: .press)
                                mediumHaptic.impactOccurred()
                            }
                        }
                        .onEnded { _ in
                            if pressed {
                                pressed = false
                                ble.sendKey(modifiers: [], code: widget.keyCode, action: .releaseAll)
                                lightHaptic.impactOccurred(intensity: 0.6)
                            }
                        }
                )
        } else {
            Button {
                ble.sendKey(modifiers: widget.modifiers, code: widget.keyCode, action: .tap)
                lightHaptic.impactOccurred()
            } label: {
                content
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - 7. Media Key Widget

private struct MediaWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)

    private var tint: Color { widget.accent.color }
    private var isNeutral: Bool { widget.accent == .neutral }

    var body: some View {
        Button {
            ble.sendConsumer(widget.consumerUsage)
            lightHaptic.impactOccurred()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: widget.icon)
                    .font(.system(size: size.height >= 70 ? 20 : 15, weight: .semibold))
                if size.height >= 54 && size.width >= 56 {
                    Text(widget.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(isNeutral ? .white : tint)
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                isNeutral ? Color.white.opacity(0.08) : tint.opacity(0.15),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isNeutral ? Color.white.opacity(0.12) : tint.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 8. Text Macro Widget

private struct TextMacroWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private var tint: Color { widget.accent.color }

    var body: some View {
        Button {
            guard !widget.macroText.isEmpty else { return }
            ble.sendText(widget.macroText)
            if widget.macroPressEnter {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    ble.sendKey(code: .enter)
                }
            }
            mediumHaptic.impactOccurred()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: widget.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                if size.height >= 46 {
                    Text(widget.title)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                if size.height >= 72 && size.width >= 90 {
                    Text(widget.macroText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(tint.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}


// MARK: - 9. Delayed Drawing Pad (Sketch on iPhone -> Replay on Mac)

private struct DrawingPadWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager

    @State private var strokes: [[CGPoint]] = []
    @State private var currentStroke: [CGPoint] = []
    @State private var countdownRemaining: Double?
    @State private var countdownTimer: Timer?
    @State private var isReplaying = false
    @State private var replayTask: Task<Void, Never>?

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    private var tint: Color { widget.accent.color }
    private var hasInk: Bool { !strokes.isEmpty || !currentStroke.isEmpty }

    var body: some View {
        ZStack {
            // Card background
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(isReplaying ? tint.opacity(0.16) : Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            isReplaying ? tint : (hasInk ? tint.opacity(0.65) : Color.white.opacity(0.12)),
                            lineWidth: (isReplaying || hasInk) ? 1.8 : 1
                        )
                )

            // Sketchbook dot background + live ink strokes
            Canvas { context, canvasSize in
                // Subtle dot grid
                let spacing: CGFloat = 18
                var y: CGFloat = spacing
                while y < canvasSize.height {
                    var x: CGFloat = spacing
                    while x < canvasSize.width {
                        let dot = CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)
                        context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.09)))
                        x += spacing
                    }
                    y += spacing
                }

                // Completed + active strokes
                let strokeStyle = StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                for stroke in strokes {
                    drawStroke(stroke, in: &context, style: strokeStyle, color: isReplaying ? .green : tint)
                }
                if !currentStroke.isEmpty {
                    drawStroke(currentStroke, in: &context, style: strokeStyle, color: .white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .allowsHitTesting(false)

            // Empty hint
            if !hasInk && !isReplaying {
                VStack(spacing: 5) {
                    Image(systemName: widget.icon)
                        .font(.system(size: min(26, size.height * 0.22), weight: .semibold))
                        .foregroundStyle(tint.opacity(0.85))
                    if size.height >= 84 {
                        Text(String(format: "Draw here • Sends in %.1fs", widget.effectiveDrawDelay))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 8)
                    }
                }
                .allowsHitTesting(false)
            }

            // Drawing gesture layer (disabled during replay)
            Color.clear
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !isReplaying else { return }
                            cancelCountdown()
                            let pt = value.location
                            if currentStroke.isEmpty {
                                currentStroke.append(pt)
                                lightHaptic.impactOccurred(intensity: 0.45)
                            } else if let last = currentStroke.last {
                                let dist = hypot(pt.x - last.x, pt.y - last.y)
                                if dist >= 2.5 {
                                    currentStroke.append(pt)
                                }
                            }
                        }
                        .onEnded { _ in
                            guard !isReplaying else { return }
                            if currentStroke.count >= 2 {
                                strokes.append(currentStroke)
                            } else if let single = currentStroke.first {
                                // Tiny dot / tap-dot
                                strokes.append([single, CGPoint(x: single.x + 1, y: single.y + 1)])
                            }
                            currentStroke = []
                            if !strokes.isEmpty {
                                startCountdown()
                            }
                        }
                )

            // Top overlay bar (status / countdown / cancel / send now)
            VStack {
                topBar
                Spacer()
            }
        }
        .onDisappear {
            cancelCountdown()
            replayTask?.cancel()
            replayTask = nil
        }
    }

    @ViewBuilder
    private var topBar: some View {
        if isReplaying {
            HStack(spacing: 6) {
                ProgressView()
                    .scaleEffect(0.7)
                    .tint(.green)
                Text("Drawing on Mac...")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.green)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.55), in: Capsule())
            .padding(8)
        } else if let rem = countdownRemaining {
            let progress = max(0, min(1, rem / max(0.1, widget.effectiveDrawDelay)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.62))
                GeometryReader { geo in
                    Capsule()
                        .fill(tint.opacity(0.32))
                        .frame(width: geo.size.width * progress)
                }
                .clipShape(Capsule())

                HStack(spacing: 6) {
                    Button {
                        clearDrawing(notify: true)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(Color.red.opacity(0.85), in: Circle())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Text(String(format: "Send %.1fs", rem))
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Button {
                        triggerReplay()
                    } label: {
                        Text("Now")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(tint, in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
            }
            .frame(height: 32)
            .padding(8)
        } else {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: widget.icon)
                        .font(.caption2.weight(.bold))
                    Text(widget.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: Capsule())
                .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(8)
            .allowsHitTesting(false)
        }
    }

    private func drawStroke(_ points: [CGPoint], in context: inout GraphicsContext, style: StrokeStyle, color: Color) {
        guard points.count >= 2 else { return }
        var path = Path()
        path.move(to: points[0])
        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        context.stroke(path, with: .color(color), style: style)
    }

    private func startCountdown() {
        cancelCountdown()
        countdownRemaining = widget.effectiveDrawDelay
        let tick = 0.05
        countdownTimer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { _ in
            guard let cur = countdownRemaining else {
                cancelCountdown()
                return
            }
            let next = cur - tick
            if next <= 0 {
                triggerReplay()
            } else {
                countdownRemaining = next
            }
        }
    }

    private func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownRemaining = nil
    }

    private func clearDrawing(notify: Bool) {
        cancelCountdown()
        strokes = []
        currentStroke = []
        if notify {
            notifyHaptic.notificationOccurred(.warning)
        }
    }

    private func triggerReplay() {
        cancelCountdown()
        let captured = strokes.filter { !$0.isEmpty }
        guard !captured.isEmpty, !isReplaying else { return }

        isReplaying = true
        mediumHaptic.impactOccurred()

        let scale = widget.effectiveDrawScale
        replayTask = Task { @MainActor in
            var virtualPos = captured[0][0]
            var residualX: Double = 0
            var residualY: Double = 0

            @MainActor func moveSmoothly(to target: CGPoint) async {
                let rawDx = Double(target.x - virtualPos.x) * scale + residualX
                let rawDy = Double(target.y - virtualPos.y) * scale + residualY
                let dist = hypot(rawDx, rawDy)
                let maxStep = 8.0
                let steps = max(1, Int(ceil(dist / maxStep)))

                let incX = rawDx / Double(steps)
                let incY = rawDy / Double(steps)

                var accX: Double = 0
                var accY: Double = 0

                for _ in 0..<steps {
                    if Task.isCancelled { return }
                    accX += incX
                    accY += incY
                    let sx = Int(accX.rounded(.towardZero))
                    let sy = Int(accY.rounded(.towardZero))
                    accX -= Double(sx)
                    accY -= Double(sy)
                    if sx != 0 || sy != 0 {
                        ble.sendMouseMove(dx: sx, dy: sy)
                    }
                    try? await Task.sleep(nanoseconds: 11_000_000) // ~90Hz smooth steady steps
                }

                residualX = accX
                residualY = accY
                virtualPos = target
            }

            for (idx, stroke) in captured.enumerated() {
                if Task.isCancelled { break }
                if idx > 0 {
                    await moveSmoothly(to: stroke[0])
                    try? await Task.sleep(nanoseconds: 18_000_000)
                }

                ble.sendMouseButton(.left, action: .press)
                try? await Task.sleep(nanoseconds: 24_000_000)

                for pt in stroke.dropFirst() {
                    if Task.isCancelled { break }
                    await moveSmoothly(to: pt)
                }

                try? await Task.sleep(nanoseconds: 20_000_000)
                ble.sendMouseButton(.left, action: .release)
                try? await Task.sleep(nanoseconds: 18_000_000)
            }

            if Task.isCancelled {
                ble.sendMouseButton(.left, action: .release)
            } else {
                notifyHaptic.notificationOccurred(.success)
            }

            withAnimation(.easeOut(duration: 0.25)) {
                strokes = []
                currentStroke = []
                isReplaying = false
            }
            replayTask = nil
        }
    }
}




// MARK: - 10. Multi-Step Sequence Widget

private struct SequenceWidgetView: View {
    let widget: RemoteWidget
    let size: CGSize
    @ObservedObject var ble: BLEManager

    @State private var activeStepIndex: Int?
    @State private var runTask: Task<Void, Never>?

    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    private var tint: Color { widget.accent.color }
    private var isNeutral: Bool { widget.accent == .neutral }
    private var steps: [MacroStep] { widget.effectiveSequenceSteps }

    var body: some View {
        let isRunning = activeStepIndex != nil
        Button {
            runSequence()
        } label: {
            VStack(spacing: 3) {
                if let idx = activeStepIndex {
                    Text("\(idx + 1)/\(steps.count)")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(isNeutral ? .white : tint)
                } else {
                    Image(systemName: widget.icon)
                        .font(.system(size: size.height >= 75 ? 20 : 15, weight: .semibold))
                        .foregroundStyle(isNeutral ? .white : tint)
                }

                if size.height >= 44 && size.width >= 48 {
                    Text(widget.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                if size.height >= 72 {
                    Text(steps.isEmpty ? "No steps" : "\(steps.count) steps")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                isRunning
                    ? tint.opacity(0.28)
                    : (isNeutral ? Color.white.opacity(0.08) : tint.opacity(0.13)),
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        isRunning ? tint : (isNeutral ? Color.white.opacity(0.12) : tint.opacity(0.38)),
                        lineWidth: isRunning ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onDisappear {
            runTask?.cancel()
            runTask = nil
            activeStepIndex = nil
        }
    }

    private func runSequence() {
        guard !steps.isEmpty else { return }
        runTask?.cancel()
        mediumHaptic.impactOccurred()

        let captured = steps
        runTask = Task { @MainActor in
            await MacroRunner.run(steps: captured, ble: ble) { idx in
                activeStepIndex = idx
            }
            activeStepIndex = nil
            runTask = nil
            notifyHaptic.notificationOccurred(.success)
        }
    }
}
