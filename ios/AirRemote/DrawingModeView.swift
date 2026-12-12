import SwiftUI
import UIKit

enum DrawSendMode: Equatable, CaseIterable {
    case live        // 0s real-time streaming as you draw
    case delay1_0    // 1.0s after lifting finger
    case delay1_5    // 1.5s after lifting finger
    case delay2_5    // 2.5s after lifting finger
    case manual      // only sends when you tap Send

    var label: String {
        switch self {
        case .live: return "Live 0s"
        case .delay1_0: return "1.0s"
        case .delay1_5: return "1.5s"
        case .delay2_5: return "2.5s"
        case .manual: return "Manual"
        }
    }

    var delaySeconds: Double? {
        switch self {
        case .live: return nil
        case .delay1_0: return 1.0
        case .delay1_5: return 1.5
        case .delay2_5: return 2.5
        case .manual: return nil
        }
    }

    var next: DrawSendMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

enum DrawTool {
    case draw
    case pan
}

struct FullScreenDrawingView: View {
    @ObservedObject var ble: BLEManager
    @Environment(\.dismiss) private var dismiss

    // World coordinates directly represent the Mac screen:
    //   x in [0, macAspect]  (0 = left edge, macAspect = right edge)
    //   y in [0, 1]          (0 = top edge,  1 = bottom edge)
    // This keeps 1:1 physical aspect ratio so circles stay round & strokes connect pixel-perfectly!
    private let macAspect: CGFloat = 1.54

    @State private var sentStrokes: [[CGPoint]] = []
    @State private var pendingStrokes: [[CGPoint]] = []
    @State private var currentStroke: [CGPoint] = []
    @State private var lastWorldCursor: CGPoint?

    // Viewport pan (in world units, centered on Mac screen center by default) & zoom
    @State private var tool: DrawTool = .draw
    @State private var viewportCenter: CGPoint = CGPoint(x: 1.54 / 2.0, y: 0.5)
    @State private var panStartCenter: CGPoint?
    @State private var zoomLevel: CGFloat = 1.6

    // Mode & settings
    @State private var sendMode: DrawSendMode = .live
    @State private var autoClear: Bool = false

    // Delayed replay state
    @State private var countdownRemaining: Double?
    @State private var countdownTimer: Timer?
    @State private var isReplaying = false
    @State private var replayTask: Task<Void, Never>?

    // Live drawing active state
    @State private var liveFingerActive = false
    @State private var lastLiveSendTime: CFTimeInterval = 0

    private let zoomPresets: [CGFloat] = [1.0, 1.6, 2.4, 3.2]

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    private var hasAnyInk: Bool {
        !sentStrokes.isEmpty || !pendingStrokes.isEmpty || !currentStroke.isEmpty
    }

    private var hasPendingInk: Bool {
        !pendingStrokes.isEmpty
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.06, blue: 0.10), Color(red: 0.02, green: 0.03, blue: 0.05)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 8) {
                topBar
                canvasArea
                bottomBar
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            // Immediately show on the Mac screen where the center crosshair of the Draw Pad points!
            sendAbsolute(buttons: 0x02, world: viewportCenter, mustSend: true)
        }
        .onDisappear {
            cancelCountdown()
            replayTask?.cancel()
            if let last = lastWorldCursor {
                sendAbsolute(buttons: 0x00, world: last, mustSend: true)
            }
            liveFingerActive = false
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                cancelCountdown()
                replayTask?.cancel()
                if liveFingerActive, let last = lastWorldCursor {
                    sendAbsolute(buttons: 0x00, world: last, mustSend: true)
                    liveFingerActive = false
                }
                dismiss()
            } label: {
                Label("Remote", systemImage: "chevron.left")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.1), in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Spacer()

            statusPill

            Spacer()

            if isPanned {
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        viewportCenter = CGPoint(x: macAspect / 2.0, y: 0.5)
                    }
                    sendAbsolute(buttons: 0x02, world: CGPoint(x: macAspect / 2.0, y: 0.5), mustSend: true)
                    lightHaptic.impactOccurred()
                } label: {
                    Image(systemName: "scope")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(Color.cyan.opacity(0.18), in: Circle())
                        .foregroundStyle(.cyan)
                }
                .buttonStyle(.plain)
            }

            Button {
                undoLastStroke()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity((sentStrokes.isEmpty && pendingStrokes.isEmpty) ? 0.04 : 0.1), in: Circle())
                    .foregroundStyle((sentStrokes.isEmpty && pendingStrokes.isEmpty) ? Color.secondary : Color.white)
            }
            .disabled((sentStrokes.isEmpty && pendingStrokes.isEmpty) || isReplaying)
            .buttonStyle(.plain)

            Button {
                clearAll(notify: true)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(hasAnyInk ? Color.red.opacity(0.22) : Color.white.opacity(0.04), in: Circle())
                    .foregroundStyle(hasAnyInk ? Color.red : Color.secondary)
            }
            .disabled(!hasAnyInk || isReplaying)
            .buttonStyle(.plain)
        }
    }

    private var isPanned: Bool {
        abs(viewportCenter.x - macAspect / 2.0) > 0.01 || abs(viewportCenter.y - 0.5) > 0.01
    }

    @ViewBuilder
    private var statusPill: some View {
        if isReplaying {
            HStack(spacing: 6) {
                ProgressView()
                    .scaleEffect(0.7)
                    .tint(.green)
                Text("Drawing...")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.green)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.green.opacity(0.18), in: Capsule())
        } else if tool == .pan {
            HStack(spacing: 5) {
                Image(systemName: "hand.draw.fill")
                    .foregroundStyle(.cyan)
                Text("Pan Mac View")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.cyan)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.cyan.opacity(0.18), in: Capsule())
        } else if let rem = countdownRemaining {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.pink)
                    .frame(width: 7, height: 7)
                Text(String(format: "Send %.1fs", rem))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.pink.opacity(0.28), in: Capsule())
        } else if sendMode == .live {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                Text("1:1 Live Tablet")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.green)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.green.opacity(0.16), in: Capsule())
        } else {
            HStack(spacing: 5) {
                Image(systemName: "scribble.variable")
                    .foregroundStyle(.pink)
                Text("1:1 Mini Canvas")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())
        }
    }

    // MARK: - 1:1 Absolute Mac Screen Miniature Canvas

    private var canvasArea: some View {
        GeometryReader { geo in
            let canvasSize = geo.size
            let ppu = pixelsPerWorldUnit(in: canvasSize)

            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.black.opacity(0.35))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(
                                tool == .pan
                                    ? Color.cyan.opacity(0.75)
                                    : (sendMode == .live ? Color.green.opacity(0.55) : (hasPendingInk ? Color.pink.opacity(0.7) : Color.white.opacity(0.12))),
                                lineWidth: 1.5
                            )
                    )

                // Top countdown progress bar (delayed mode)
                if let rem = countdownRemaining, let total = sendMode.delaySeconds, total > 0 {
                    let progress = max(0, min(1, rem / total))
                    VStack {
                        GeometryReader { barGeo in
                            Capsule()
                                .fill(Color.pink)
                                .frame(width: barGeo.size.width * progress, height: 4)
                        }
                        .frame(height: 4)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }

                // Miniature Mac Screen surface + dots + all strokes + cursor crosshair
                Canvas { context, size in
                    let topLeft = screenPoint(from: CGPoint(x: 0, y: 0), canvasSize: size, ppu: ppu)
                    let bottomRight = screenPoint(from: CGPoint(x: macAspect, y: 1.0), canvasSize: size, ppu: ppu)
                    let macRect = CGRect(
                        x: topLeft.x,
                        y: topLeft.y,
                        width: bottomRight.x - topLeft.x,
                        height: bottomRight.y - topLeft.y
                    )

                    // Subtle Mac display surface & border
                    let macPath = Path(roundedRect: macRect, cornerRadius: 8)
                    context.fill(macPath, with: .color(.white.opacity(0.045)))
                    context.stroke(macPath, with: .color(.white.opacity(0.22)), lineWidth: 1.2)

                    // Dot grid locked to Mac world coordinates
                    let dotStepWorld: CGFloat = 0.08
                    var wy: CGFloat = dotStepWorld
                    while wy < 1.0 {
                        var wx: CGFloat = dotStepWorld
                        while wx < macAspect {
                            let sp = screenPoint(from: CGPoint(x: wx, y: wy), canvasSize: size, ppu: ppu)
                            if sp.x >= -4 && sp.x <= size.width + 4 && sp.y >= -4 && sp.y <= size.height + 4 {
                                let dot = CGRect(x: sp.x - 1, y: sp.y - 1, width: 2, height: 2)
                                context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.11)))
                            }
                            wx += dotStepWorld
                        }
                        wy += dotStepWorld
                    }

                    let sentStyle = StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                    let pendingStyle = StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round)

                    // Sent strokes (cyan miniature map of your Mac screen!)
                    for stroke in sentStrokes {
                        drawWorldStroke(stroke, in: &context, canvasSize: size, ppu: ppu, style: sentStyle, color: .cyan.opacity(0.88))
                    }

                    // Pending delayed strokes (pink)
                    for stroke in pendingStrokes {
                        drawWorldStroke(stroke, in: &context, canvasSize: size, ppu: ppu, style: pendingStyle, color: isReplaying ? .green : .pink)
                    }

                    // Active finger stroke
                    if !currentStroke.isEmpty {
                        drawWorldStroke(
                            currentStroke,
                            in: &context,
                            canvasSize: size,
                            ppu: ppu,
                            style: pendingStyle,
                            color: sendMode == .live ? .green : .white
                        )
                    }

                    // Center target crosshair (shows exact Mac cursor spot when panning/opening)
                    let centerPt = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
                    let crossColor: Color = (tool == .pan) ? .cyan.opacity(0.9) : .white.opacity(0.22)
                    var cross = Path()
                    let arm: CGFloat = (tool == .pan) ? 12 : 7
                    cross.move(to: CGPoint(x: centerPt.x - arm, y: centerPt.y))
                    cross.addLine(to: CGPoint(x: centerPt.x + arm, y: centerPt.y))
                    cross.move(to: CGPoint(x: centerPt.x, y: centerPt.y - arm))
                    cross.addLine(to: CGPoint(x: centerPt.x, y: centerPt.y + arm))
                    context.stroke(cross, with: .color(crossColor), lineWidth: tool == .pan ? 1.8 : 1.0)

                    // Last pen position marker
                    if let cursorWorld = lastWorldCursor {
                        let pt = screenPoint(from: cursorWorld, canvasSize: size, ppu: ppu)
                        let outer = CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)
                        let inner = CGRect(x: pt.x - 2.2, y: pt.y - 2.2, width: 4.4, height: 4.4)
                        context.stroke(Path(ellipseIn: outer), with: .color(.green.opacity(0.8)), lineWidth: 1.4)
                        context.fill(Path(ellipseIn: inner), with: .color(.green))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .allowsHitTesting(false)

                if !hasAnyInk && !isReplaying {
                    VStack(spacing: 6) {
                        Image(systemName: sendMode == .live ? "bolt.horizontal.fill" : "scribble.variable")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(sendMode == .live ? Color.green.opacity(0.8) : Color.pink.opacity(0.8))
                        Text("1:1 Mac Screen Map")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Text("Zero-drift absolute tablet • Zoom & Pan to draw anywhere on screen")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    .allowsHitTesting(false)
                }

                // Primary touch layer
                Color.clear
                    .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if tool == .pan {
                                    handlePanChanged(value, ppu: ppu)
                                } else {
                                    handleDrawChanged(value, canvasSize: canvasSize, ppu: ppu)
                                }
                            }
                            .onEnded { _ in
                                if tool == .pan {
                                    panStartCenter = nil
                                    sendAbsolute(buttons: 0x02, world: viewportCenter, mustSend: true)
                                } else {
                                    handleDrawEnded()
                                }
                            }
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack(spacing: 7) {
            // Draw / Pan toggle
            Button {
                tool = (tool == .draw) ? .pan : .draw
                lightHaptic.impactOccurred()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: tool == .draw ? "pencil.tip" : "hand.raised.fill")
                        .font(.caption.weight(.bold))
                    Text(tool == .draw ? "Draw" : "Pan")
                        .font(.caption2.weight(.bold))
                }
                .padding(.horizontal, 10)
                .frame(height: 42)
                .background(
                    tool == .pan ? Color.cyan : Color.white.opacity(0.11),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                )
                .foregroundStyle(tool == .pan ? Color.black : Color.white)
            }
            .buttonStyle(.plain)

            // Latency / Delay mode switcher
            Button {
                cancelCountdown()
                sendMode = sendMode.next
                mediumHaptic.impactOccurred()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: sendMode == .live ? "bolt.fill" : "timer")
                        .font(.caption2.weight(.bold))
                    Text(sendMode.label)
                        .font(.caption2.monospacedDigit().weight(.bold))
                }
                .padding(.horizontal, 10)
                .frame(height: 42)
                .background(
                    sendMode == .live ? Color.green.opacity(0.24) : Color.white.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(sendMode == .live ? Color.green.opacity(0.75) : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(sendMode == .live ? Color.green : Color.white)
            }
            .buttonStyle(.plain)

            // Keep vs Auto-Clear toggle
            Button {
                autoClear.toggle()
                lightHaptic.impactOccurred()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: autoClear ? "sparkles" : "square.stack.fill")
                        .font(.caption2.weight(.bold))
                    Text(autoClear ? "AutoClr" : "Keep")
                        .font(.caption2.weight(.bold))
                }
                .padding(.horizontal, 9)
                .frame(height: 42)
                .background(
                    autoClear ? Color.orange.opacity(0.22) : Color.cyan.opacity(0.16),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                )
                .foregroundStyle(autoClear ? Color.orange : Color.cyan)
            }
            .buttonStyle(.plain)

            // Zoom cycler
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    if let idx = zoomPresets.firstIndex(of: zoomLevel) {
                        zoomLevel = zoomPresets[(idx + 1) % zoomPresets.count]
                    } else {
                        zoomLevel = 1.6
                    }
                }
                lightHaptic.impactOccurred()
            } label: {
                Text(String(format: "%.1f×", zoomLevel))
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .padding(.horizontal, 9)
                    .frame(height: 42)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            // Send Now button (when delayed/manual strokes are waiting)
            if sendMode != .live {
                Button {
                    triggerDelayedReplay()
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 44, height: 42)
                        .background(
                            hasPendingInk && !isReplaying ? Color.pink : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )
                        .foregroundStyle(hasPendingInk && !isReplaying ? Color.black : Color.secondary)
                }
                .disabled(!hasPendingInk || isReplaying)
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Coordinate Math (Exact 1:1 Absolute Mapping)

    private func pixelsPerWorldUnit(in canvasSize: CGSize) -> CGFloat {
        // At 1.0x zoom, the entire Mac screen width fits edge-to-edge inside the canvas with a slight margin
        let basePPU = min((canvasSize.width - 16) / macAspect, (canvasSize.height - 16) / 1.0)
        return max(40, basePPU * zoomLevel)
    }

    private func screenPoint(from world: CGPoint, canvasSize: CGSize, ppu: CGFloat) -> CGPoint {
        let sx = canvasSize.width / 2.0 + (world.x - viewportCenter.x) * ppu
        let sy = canvasSize.height / 2.0 + (world.y - viewportCenter.y) * ppu
        return CGPoint(x: sx, y: sy)
    }

    private func clampedWorldPoint(from screen: CGPoint, canvasSize: CGSize, ppu: CGFloat) -> CGPoint {
        let wx = viewportCenter.x + (screen.x - canvasSize.width / 2.0) / ppu
        let wy = viewportCenter.y + (screen.y - canvasSize.height / 2.0) / ppu
        return CGPoint(
            x: max(0, min(macAspect, wx)),
            y: max(0, min(1.0, wy))
        )
    }

    private func sendAbsolute(buttons: UInt8, world: CGPoint, mustSend: Bool) {
        let normX = max(0.0, min(1.0, Double(world.x / macAspect)))
        let normY = max(0.0, min(1.0, Double(world.y)))
        let hidX = UInt16(clamping: Int((normX * 32767.0).rounded()))
        let hidY = UInt16(clamping: Int((normY * 32767.0).rounded()))
        lastWorldCursor = world
        ble.sendTablet(buttons: buttons, x: hidX, y: hidY, mustSend: mustSend)
    }

    private func drawWorldStroke(
        _ worldPoints: [CGPoint],
        in context: inout GraphicsContext,
        canvasSize: CGSize,
        ppu: CGFloat,
        style: StrokeStyle,
        color: Color
    ) {
        guard worldPoints.count >= 2 else { return }
        var path = Path()
        let first = screenPoint(from: worldPoints[0], canvasSize: canvasSize, ppu: ppu)
        path.move(to: first)
        for i in 1..<worldPoints.count {
            let prev = screenPoint(from: worldPoints[i - 1], canvasSize: canvasSize, ppu: ppu)
            let curr = screenPoint(from: worldPoints[i], canvasSize: canvasSize, ppu: ppu)
            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = worldPoints.last {
            path.addLine(to: screenPoint(from: last, canvasSize: canvasSize, ppu: ppu))
        }
        context.stroke(path, with: .color(color), style: style)
    }

    // MARK: - Pan & Draw Handlers

    private func handlePanChanged(_ value: DragGesture.Value, ppu: CGFloat) {
        if panStartCenter == nil {
            panStartCenter = viewportCenter
        }
        guard let start = panStartCenter else { return }
        let newX = max(0, min(macAspect, start.x - value.translation.width / ppu))
        let newY = max(0, min(1.0, start.y - value.translation.height / ppu))
        viewportCenter = CGPoint(x: newX, y: newY)

        // Move the Mac cursor live (pen UP / hover) to match the center crosshair!
        let now = CACurrentMediaTime()
        if now - lastLiveSendTime >= 0.018 {
            lastLiveSendTime = now
            sendAbsolute(buttons: 0x02, world: viewportCenter, mustSend: false)
        }
    }

    private func handleDrawChanged(_ value: DragGesture.Value, canvasSize: CGSize, ppu: CGFloat) {
        guard !isReplaying else { return }
        let pt = clampedWorldPoint(from: value.location, canvasSize: canvasSize, ppu: ppu)

        if sendMode == .live {
            if !liveFingerActive {
                liveFingerActive = true
                currentStroke = [pt]
                lastLiveSendTime = CACurrentMediaTime()
                lightHaptic.impactOccurred(intensity: 0.45)
                // Atomic hover-teleport -> pen down on ESP32-S3 (strict FIFO, zero race!)
                sendAbsolute(buttons: 0x81, world: pt, mustSend: true)
            } else if let last = currentStroke.last {
                let lastScreen = screenPoint(from: last, canvasSize: canvasSize, ppu: ppu)
                if hypot(value.location.x - lastScreen.x, value.location.y - lastScreen.y) >= 1.8 {
                    currentStroke.append(pt)
                    let now = CACurrentMediaTime()
                    if now - lastLiveSendTime >= 0.014 {
                        lastLiveSendTime = now
                        sendAbsolute(buttons: 0x01, world: pt, mustSend: false)
                    }
                }
            }
            return
        }

        // Delayed / Manual mode
        cancelCountdown()
        if currentStroke.isEmpty {
            currentStroke.append(pt)
            lightHaptic.impactOccurred(intensity: 0.45)
        } else if let last = currentStroke.last {
            let lastScreen = screenPoint(from: last, canvasSize: canvasSize, ppu: ppu)
            if hypot(value.location.x - lastScreen.x, value.location.y - lastScreen.y) >= 2.2 {
                currentStroke.append(pt)
            }
        }
    }

    private func handleDrawEnded() {
        guard !isReplaying else { return }

        if sendMode == .live {
            if liveFingerActive {
                if let last = currentStroke.last ?? lastWorldCursor {
                    // Send final stroke point with pen down, then lift cleanly
                    sendAbsolute(buttons: 0x01, world: last, mustSend: true)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
                        sendAbsolute(buttons: 0x00, world: last, mustSend: true)
                    }
                }
                liveFingerActive = false
            }
            let finished = currentStroke
            currentStroke = []
            if autoClear {
                sentStrokes = []
            } else if finished.count >= 2 {
                sentStrokes.append(finished)
            }
            return
        }

        // Delayed / Manual mode
        if currentStroke.count >= 2 {
            pendingStrokes.append(currentStroke)
        } else if let single = currentStroke.first {
            pendingStrokes.append([single, CGPoint(x: min(macAspect, single.x + 0.002), y: min(1.0, single.y + 0.002))])
        }
        currentStroke = []

        if !pendingStrokes.isEmpty, sendMode.delaySeconds != nil {
            startCountdown()
        }
    }

    // MARK: - Delayed Replay Engine (1:1 Exact Coordinates!)

    private func startCountdown() {
        cancelCountdown()
        guard let total = sendMode.delaySeconds, total > 0 else { return }
        countdownRemaining = total
        let tick = 0.05
        countdownTimer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { _ in
            guard let cur = countdownRemaining else {
                cancelCountdown()
                return
            }
            let next = cur - tick
            if next <= 0 {
                triggerDelayedReplay()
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

    private func triggerDelayedReplay() {
        cancelCountdown()
        let captured = pendingStrokes.filter { !$0.isEmpty }
        guard !captured.isEmpty, !isReplaying else { return }

        isReplaying = true
        mediumHaptic.impactOccurred()

        replayTask = Task { @MainActor in
            for stroke in captured {
                if Task.isCancelled { break }
                guard let first = stroke.first, let last = stroke.last else { continue }

                // Atomic hover-teleport -> pen down -> smooth trace -> pen up
                sendAbsolute(buttons: 0x81, world: first, mustSend: true)
                try? await Task.sleep(nanoseconds: 18_000_000)

                for pt in stroke.dropFirst() {
                    if Task.isCancelled { break }
                    sendAbsolute(buttons: 0x01, world: pt, mustSend: false)
                    try? await Task.sleep(nanoseconds: 12_000_000)
                }

                sendAbsolute(buttons: 0x01, world: last, mustSend: true)
                try? await Task.sleep(nanoseconds: 14_000_000)
                sendAbsolute(buttons: 0x00, world: last, mustSend: true)
                try? await Task.sleep(nanoseconds: 20_000_000)
            }

            if Task.isCancelled, let last = lastWorldCursor {
                sendAbsolute(buttons: 0x00, world: last, mustSend: true)
            } else {
                notifyHaptic.notificationOccurred(.success)
            }

            withAnimation(.easeOut(duration: 0.2)) {
                if autoClear {
                    sentStrokes = []
                    pendingStrokes = []
                } else {
                    sentStrokes.append(contentsOf: captured)
                    pendingStrokes = []
                }
                isReplaying = false
            }
            replayTask = nil
        }
    }

    // MARK: - Undo / Clear

    private func undoLastStroke() {
        cancelCountdown()
        if !pendingStrokes.isEmpty {
            pendingStrokes.removeLast()
            lightHaptic.impactOccurred()
            if !pendingStrokes.isEmpty, sendMode.delaySeconds != nil {
                startCountdown()
            }
        } else if !sentStrokes.isEmpty {
            sentStrokes.removeLast()
            ble.sendKey(modifiers: .gui, code: .z, action: .tap)
            mediumHaptic.impactOccurred()
        }
    }

    private func clearAll(notify: Bool) {
        cancelCountdown()
        sentStrokes = []
        pendingStrokes = []
        currentStroke = []
        lastWorldCursor = nil
        withAnimation(.easeOut(duration: 0.2)) {
            viewportCenter = CGPoint(x: macAspect / 2.0, y: 0.5)
        }
        if notify {
            notifyHaptic.notificationOccurred(.warning)
        }
    }
}
