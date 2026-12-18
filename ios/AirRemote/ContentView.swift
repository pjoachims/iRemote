import SwiftUI
import UIKit

private struct PendingPlacement: Identifiable {
    let id = UUID()
    let rect: GridRect
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var ble = BLEManager()
    @StateObject private var motion = MotionController()
    @StateObject private var store = DeckStore()
    @StateObject private var dimmer = IdleDimController()

    @State private var isEditing = false
    @State private var airLocked = false
    @State private var isHoldingAirPad = false
    @State private var precisionLocked = false

    // Spatial grid edit-mode gestures
    @State private var paintRect: GridRect?
    @State private var activeEditPreview: (widgetID: UUID, rect: GridRect, valid: Bool)?
    @State private var pendingPlacement: PendingPlacement?

    @State private var editingWidget: RemoteWidget?
    @State private var showDrawMode = false
    @State private var showDeckManager = false
    @State private var showSettings = false
    @State private var showLiveKeyboard = false
    @State private var topRailShowsModifiers = false
    @AppStorage("airremote.scrollSpeed") private var scrollSpeed: Double = 1.4
    @AppStorage("airremote.invertScroll") private var invertScroll: Bool = false
    @AppStorage("airremote.oledBlack") private var oledBlack: Bool = true
    @AppStorage("airremote.autoDimEnabled") private var autoDimEnabled: Bool = true
    @AppStorage("airremote.autoDimDelay") private var autoDimDelay: Double = 20.0

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let selectHaptic = UISelectionFeedbackGenerator()
    private let notifyHaptic = UINotificationFeedbackGenerator()

    private let cellInset: CGFloat = 4

    private var motionShouldRun: Bool {
        !isEditing && !showDrawMode && (airLocked || isHoldingAirPad)
    }

    private var canAutoDimNow: Bool {
        autoDimEnabled && scenePhase == .active && !isEditing && !showDrawMode && !showSettings && !showLiveKeyboard && !airLocked && !isHoldingAirPad
    }

    var body: some View {
        ZStack {
            Group {
                if oledBlack {
                    Color.black
                } else {
                    LinearGradient(
                        colors: [Color(red: 0.06, green: 0.07, blue: 0.11), Color(red: 0.02, green: 0.03, blue: 0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .ignoresSafeArea()

            // Native live iOS keyboard bridge (streams every keystroke/backspace/return directly to desktop)
            LiveKeyboardBridge(isActive: $showLiveKeyboard, ble: ble)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)

            VStack(spacing: 8) {
                headerBar
                deckBar
                modifierRail

                if isEditing {
                    editHintBar
                }

                spatialCanvas
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }
            .padding(.top, 4)
            .ignoresSafeArea(.keyboard)

            // OLED Battery Saver dim veil (fades out instantly on any touch without blocking gestures)
            if dimmer.isDimmed {
                Color.black.opacity(0.62)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // Transparent hitTest-only activity monitor (always returns nil -> zero gesture interference!)
            TouchActivityPassthroughView {
                dimmer.registerActivity()
            }
            .ignoresSafeArea()
        }
        .animation(.easeOut(duration: 0.16), value: dimmer.isDimmed)
        .preferredColorScheme(.dark)
        .onAppear {
            motion.onDelta = { dx, dy in
                ble.sendMouseMove(dx: dx, dy: dy)
            }
            motion.isPrecisionMode = precisionLocked
            dimmer.configure(enabled: canAutoDimNow, delay: autoDimDelay)
            lightHaptic.prepare()
            mediumHaptic.prepare()
            selectHaptic.prepare()
            notifyHaptic.prepare()
        }
        .onDisappear {
            dimmer.restoreBrightnessImmediately()
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                ble.clearModifiers()
                dimmer.restoreBrightnessImmediately()
            }
            dimmer.configure(enabled: canAutoDimNow, delay: autoDimDelay)
        }
        .onChange(of: canAutoDimNow) { allowed in
            dimmer.configure(enabled: allowed, delay: autoDimDelay)
        }
        .onChange(of: autoDimDelay) { newDelay in
            dimmer.configure(enabled: canAutoDimNow, delay: newDelay)
        }
        .onChange(of: motionShouldRun) { active in
            motion.isActive = active
        }
        .onChange(of: precisionLocked) { fine in
            motion.isPrecisionMode = fine
        }
        .onChange(of: isEditing) { editing in
            if editing {
                showLiveKeyboard = false
                airLocked = false
                isHoldingAirPad = false
            } else {
                paintRect = nil
                activeEditPreview = nil
            }
        }
        .onChange(of: store.selectedDeckID) { _ in
            if store.currentDeck.widgets.isEmpty {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isEditing = true
                }
            }
        }
        .sheet(item: $pendingPlacement) { placement in
            WidgetLibrarySheet(targetRect: placement.rect, store: store) { newWidget, opensEditor in
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    store.addWidget(newWidget)
                }
                if opensEditor {
                    editingWidget = newWidget
                }
            }
        }
        .sheet(item: $editingWidget) { widget in
            WidgetEditorSheet(
                draft: widget,
                ble: ble,
                onSave: { updated in
                    store.updateWidget(updated)
                },
                onSaveToLibrary: { saved in
                    store.savePreset(saved)
                },
                onDelete: {
                    store.deleteWidget(id: widget.id)
                }
            )
        }
        .fullScreenCover(isPresented: $showDrawMode) {
            FullScreenDrawingView(ble: ble)
        }
        .sheet(isPresented: $showDeckManager) {
            DeckManagerSheet(store: store)
        }
        .sheet(isPresented: $showSettings) {
            settingsSheet
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 8) {
            Button {
                ble.reconnect()
                lightHaptic.impactOccurred()
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: statusColor.opacity(0.8), radius: 4)

                    Text(ble.state.isConnected ? "AirRemote-S3" : ble.state.label)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)

                    if let rssi = ble.rssi, ble.state.isConnected {
                        Text("\(rssi)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    isEditing.toggle()
                }
                mediumHaptic.impactOccurred()
            } label: {
                Label(isEditing ? "Done" : "Edit", systemImage: isEditing ? "checkmark" : "square.grid.3x3")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(isEditing ? Color.cyan : Color.white.opacity(0.1), in: Capsule())
                    .foregroundStyle(isEditing ? .black : .white)
            }
            .buttonStyle(.plain)

            Button {
                showLiveKeyboard = false
                showDrawMode = true
                mediumHaptic.impactOccurred()
            } label: {
                Image(systemName: "scribble.variable")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 32, height: 32)
                    .background(Color.pink.opacity(0.22), in: Circle())
                    .foregroundStyle(.pink)
            }
            .buttonStyle(.plain)

            Button {
                showLiveKeyboard.toggle()
                lightHaptic.impactOccurred()
            } label: {
                Image(systemName: showLiveKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(showLiveKeyboard ? Color.cyan : Color.white.opacity(0.08), in: Circle())
                    .foregroundStyle(showLiveKeyboard ? .black : .white)
            }
            .buttonStyle(.plain)

            Button {
                showLiveKeyboard = false
                showSettings = true
                lightHaptic.impactOccurred()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
    }

    private var statusColor: Color {
        switch ble.state {
        case .connected: return .green
        case .scanning, .connecting: return .orange
        default: return .red
        }
    }

    // MARK: - Deck Bar

    private var deckBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.decks) { deck in
                    let selected = deck.id == store.selectedDeckID
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            store.selectedDeckID = deck.id
                        }
                        lightHaptic.impactOccurred()
                    } label: {
                        Text(deck.name)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(
                                selected ? Color.white : Color.white.opacity(0.08),
                                in: Capsule()
                            )
                            .foregroundStyle(selected ? .black : .secondary)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showDeckManager = true
                    lightHaptic.impactOccurred()
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                        .frame(width: 28, height: 26)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
        }
    }

    // MARK: - Split Top Rail (Quick Actions <-> Modifiers)

    private var modifierRail: some View {
        let hasLatchedMods = !ble.activeModifiers.isEmpty
        return HStack(spacing: 6) {
            // Switch between Quick Actions (Esc, Note) and Modifiers (⌘ ⌃ ⌥ ⇧)
            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    topRailShowsModifiers.toggle()
                }
                lightHaptic.impactOccurred()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: topRailShowsModifiers ? "bolt.fill" : "command")
                        .font(.system(size: 11, weight: .bold))
                    if !topRailShowsModifiers && hasLatchedMods {
                        Text(ble.activeModifiers.symbolString)
                            .font(.system(size: 11, weight: .bold))
                    } else {
                        Text(topRailShowsModifiers ? "Quick" : "Mods")
                            .font(.caption2.weight(.bold))
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(
                    (!topRailShowsModifiers && hasLatchedMods) ? Color.cyan : Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .foregroundStyle((!topRailShowsModifiers && hasLatchedMods) ? Color.black : Color.white)
            }
            .buttonStyle(.plain)

            // Escape — always visible in both Quick and Mods modes!
            Button {
                ble.sendKey(code: .escape)
                lightHaptic.impactOccurred()
            } label: {
                Text("Esc")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Color.red.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.red.opacity(0.45), lineWidth: 1)
                    )
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)

            ZStack {
                if topRailShowsModifiers {
                    HStack(spacing: 6) {
                        ModifierKeyPill(symbol: "⌘", label: "", flag: .gui, tint: .cyan, ble: ble)
                        ModifierKeyPill(symbol: "⌃", label: "", flag: .ctrl, tint: .indigo, ble: ble)
                        ModifierKeyPill(symbol: "⌥", label: "", flag: .alt, tint: .orange, ble: ble)
                        ModifierKeyPill(symbol: "⇧", label: "", flag: .shift, tint: .green, ble: ble)
                    }
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .trailing).combined(with: .opacity)))
                } else {
                    HStack(spacing: 6) {
                        Button {
                            ble.sendKey(modifiers: .alt, code: .c, action: .tap)
                            lightHaptic.impactOccurred()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "note.text.badge.plus")
                                    .font(.caption2.weight(.bold))
                                Text("Note")
                                    .font(.caption.weight(.bold))
                                Text("⌥C")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.green.opacity(0.45), lineWidth: 1)
                            )
                            .foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)
                    }
                    .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                }
            }
            .clipped()
        }
        .padding(.horizontal, 12)
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if abs(value.translation.width) > abs(value.translation.height) * 1.4 {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                            topRailShowsModifiers = value.translation.width < 0
                        }
                        lightHaptic.impactOccurred()
                    }
                }
        )
    }

    private var editHintBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.draw.fill")
                .foregroundStyle(.cyan)
            Text("Drag on empty grid to place • Drag widget to move • Corner to resize")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if !store.currentDeck.widgets.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.clearCurrentDeck()
                    }
                    mediumHaptic.impactOccurred()
                } label: {
                    Text("Clear")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.22), in: Capsule())
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.05))
    }

    // MARK: - 12×20 Freeform Spatial Grid Canvas

    private var spatialCanvas: some View {
        GeometryReader { geo in
            let cellW = geo.size.width / CGFloat(GridConstants.columns)
            let cellH = geo.size.height / CGFloat(GridConstants.rows)
            let widgets = store.currentDeck.widgets

            ZStack(alignment: .topLeading) {
                // 1. Background 12×20 drafting grid + drag-to-paint gesture (Edit Mode)
                if isEditing {
                    gridBackgroundCanvas(cellW: cellW, cellH: cellH)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    let rect = gridRect(from: value.startLocation, to: value.location, cellW: cellW, cellH: cellH)
                                    if paintRect != rect {
                                        paintRect = rect
                                        selectHaptic.selectionChanged()
                                    }
                                }
                                .onEnded { value in
                                    let rect = gridRect(from: value.startLocation, to: value.location, cellW: cellW, cellH: cellH)
                                    paintRect = nil
                                    if store.canPlace(rect) {
                                        mediumHaptic.impactOccurred()
                                        pendingPlacement = PendingPlacement(rect: rect)
                                    } else {
                                        notifyHaptic.notificationOccurred(.error)
                                    }
                                }
                        )
                }

                // 2. Empty canvas prompt
                if widgets.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "hand.draw")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.cyan.opacity(0.8))
                        Text(isEditing ? "Drag across the grid to paint a widget" : "Empty Deck")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Text(isEditing ? "Select any area (e.g. 6×4), then pick what goes there" : "Tap Edit above to draw your layout")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                }

                // 3. Placed widgets
                ForEach(widgets) { widget in
                    let frame = frameFor(rect: widget.rect, cellW: cellW, cellH: cellH)
                    let isBeingEdited = activeEditPreview?.widgetID == widget.id

                    RemoteWidgetCard(
                        widget: widget,
                        size: frame.size,
                        isEditing: isEditing,
                        ble: ble,
                        motion: motion,
                        airLocked: $airLocked,
                        isHoldingAirPad: $isHoldingAirPad,
                        precisionLocked: $precisionLocked,
                        isPrecisionActive: precisionLocked,
                        onUpdateWidget: { updated in
                            store.updateWidget(updated)
                        },
                        onEditTap: {
                            editingWidget = widget
                            lightHaptic.impactOccurred()
                        },
                        onDelete: {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                                store.deleteWidget(id: widget.id)
                            }
                            mediumHaptic.impactOccurred()
                        },
                        onMoveDragChanged: { translation in
                            let dCol = Int((translation.width / cellW).rounded())
                            let dRow = Int((translation.height / cellH).rounded())
                            let candidate = GridRect(
                                col: widget.col + dCol,
                                row: widget.row + dRow,
                                colSpan: widget.colSpan,
                                rowSpan: widget.rowSpan
                            ).clamped()
                            let valid = store.canPlace(candidate, ignoring: widget.id)
                            if activeEditPreview?.rect != candidate {
                                selectHaptic.selectionChanged()
                            }
                            activeEditPreview = (widget.id, candidate, valid)
                        },
                        onMoveDragEnded: { _ in
                            if let preview = activeEditPreview, preview.widgetID == widget.id, preview.valid {
                                var updated = widget
                                updated.rect = preview.rect
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                                    store.updateWidget(updated)
                                }
                                lightHaptic.impactOccurred()
                            } else if activeEditPreview != nil {
                                notifyHaptic.notificationOccurred(.warning)
                            }
                            activeEditPreview = nil
                        },
                        onResizeDragChanged: { translation in
                            let dW = Int((translation.width / cellW).rounded())
                            let dH = Int((translation.height / cellH).rounded())
                            let newW = max(1, min(GridConstants.columns - widget.col, widget.colSpan + dW))
                            let newH = max(1, min(GridConstants.rows - widget.row, widget.rowSpan + dH))
                            let candidate = GridRect(
                                col: widget.col,
                                row: widget.row,
                                colSpan: newW,
                                rowSpan: newH
                            )
                            let valid = store.canPlace(candidate, ignoring: widget.id)
                            if activeEditPreview?.rect != candidate {
                                selectHaptic.selectionChanged()
                            }
                            activeEditPreview = (widget.id, candidate, valid)
                        },
                        onResizeDragEnded: { _ in
                            if let preview = activeEditPreview, preview.widgetID == widget.id, preview.valid {
                                var updated = widget
                                updated.rect = preview.rect
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                                    store.updateWidget(updated)
                                }
                                lightHaptic.impactOccurred()
                            } else if activeEditPreview != nil {
                                notifyHaptic.notificationOccurred(.warning)
                            }
                            activeEditPreview = nil
                        }
                    )
                    .opacity(isBeingEdited ? 0.32 : 1.0)
                    .position(x: frame.midX, y: frame.midY)
                }

                // 4. Live paint-selection box
                if let rect = paintRect {
                    let valid = store.canPlace(rect)
                    selectionPreviewBox(rect: rect, valid: valid, cellW: cellW, cellH: cellH, label: valid ? "\(rect.colSpan) × \(rect.rowSpan)" : "Overlaps")
                }

                // 5. Live move/resize ghost box
                if let preview = activeEditPreview {
                    selectionPreviewBox(
                        rect: preview.rect,
                        valid: preview.valid,
                        cellW: cellW,
                        cellH: cellH,
                        label: preview.valid ? "\(preview.rect.colSpan) × \(preview.rect.rowSpan)" : "Blocked"
                    )
                }
            }
        }
    }

    private func gridBackgroundCanvas(cellW: CGFloat, cellH: CGFloat) -> some View {
        Canvas { context, size in
            // Minor grid lines
            var minorPath = Path()
            var majorPath = Path()

            for c in 0...GridConstants.columns {
                let x = CGFloat(c) * cellW
                if c % 3 == 0 {
                    majorPath.move(to: CGPoint(x: x, y: 0))
                    majorPath.addLine(to: CGPoint(x: x, y: size.height))
                } else {
                    minorPath.move(to: CGPoint(x: x, y: 0))
                    minorPath.addLine(to: CGPoint(x: x, y: size.height))
                }
            }

            for r in 0...GridConstants.rows {
                let y = CGFloat(r) * cellH
                if r % 4 == 0 {
                    majorPath.move(to: CGPoint(x: 0, y: y))
                    majorPath.addLine(to: CGPoint(x: size.width, y: y))
                } else {
                    minorPath.move(to: CGPoint(x: 0, y: y))
                    minorPath.addLine(to: CGPoint(x: size.width, y: y))
                }
            }

            context.stroke(minorPath, with: .color(.white.opacity(0.07)), lineWidth: 0.6)
            context.stroke(majorPath, with: .color(.cyan.opacity(0.16)), lineWidth: 0.9)
        }
        .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func selectionPreviewBox(rect: GridRect, valid: Bool, cellW: CGFloat, cellH: CGFloat, label: String) -> some View {
        let frame = frameFor(rect: rect, cellW: cellW, cellH: cellH)
        let color: Color = valid ? .cyan : .red

        return ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(0.22))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(color, lineWidth: 2)
                )

            Text(label)
                .font(.caption.monospacedDigit().weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(color, in: Capsule())
                .foregroundStyle(valid ? .black : .white)
        }
        .frame(width: frame.width, height: frame.height)
        .position(x: frame.midX, y: frame.midY)
        .allowsHitTesting(false)
    }

    private func frameFor(rect: GridRect, cellW: CGFloat, cellH: CGFloat) -> CGRect {
        let x = CGFloat(rect.col) * cellW + cellInset / 2
        let y = CGFloat(rect.row) * cellH + cellInset / 2
        let w = max(16, CGFloat(rect.colSpan) * cellW - cellInset)
        let h = max(16, CGFloat(rect.rowSpan) * cellH - cellInset)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func gridRect(from start: CGPoint, to end: CGPoint, cellW: CGFloat, cellH: CGFloat) -> GridRect {
        let c1 = max(0, min(GridConstants.columns - 1, Int(start.x / cellW)))
        let r1 = max(0, min(GridConstants.rows - 1, Int(start.y / cellH)))
        let c2 = max(0, min(GridConstants.columns - 1, Int(end.x / cellW)))
        let r2 = max(0, min(GridConstants.rows - 1, Int(end.y / cellH)))

        let minC = min(c1, c2)
        let minR = min(r1, r2)
        let maxC = max(c1, c2)
        let maxR = max(r1, r2)

        return GridRect(
            col: minC,
            row: minR,
            colSpan: maxC - minC + 1,
            rowSpan: maxR - minR + 1
        )
    }

    // MARK: - Settings & Quick Type Sheets

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Sensitivity")
                            Spacer()
                            Text(String(format: "%.1f", motion.sensitivity))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $motion.sensitivity, in: 4...36, step: 0.5)
                    }

                    Toggle("1€ Anti-Tremor Smoothing", isOn: $motion.smoothingEnabled)

                    if motion.smoothingEnabled {
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Smoothing Strength")
                                Spacer()
                                Text("\(Int((motion.smoothingStrength * 100).rounded()))%")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $motion.smoothingStrength, in: 0.0...1.0, step: 0.05)
                        }
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Soft Deadzone")
                            Spacer()
                            Text(String(format: "%.3f rad/s", motion.deadzone))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $motion.deadzone, in: 0.0...0.12, step: 0.005)
                    }

                    VStack(alignment: .leading) {
                        let slowG = 1.0 - 0.72 * motion.accelerationCurve
                        let fastG = 1.0 + 0.85 * motion.accelerationCurve
                        HStack {
                            Text("Speed Gain Curve")
                            Spacer()
                            Text(String(format: "%.2f× → %.2f×", slowG, fastG))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $motion.accelerationCurve, in: 0.0...1.0, step: 0.05)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Precision Mode Scale")
                            Spacer()
                            Text(String(format: "%.2f×", motion.precisionScale))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $motion.precisionScale, in: 0.15...0.50, step: 0.05)
                    }

                    Toggle("Invert Horizontal (X)", isOn: $motion.invertX)
                    Toggle("Invert Vertical (Y)", isOn: $motion.invertY)

                    Button("Reset Motion Defaults") {
                        motion.resetDefaults()
                    }
                } header: {
                    Text("Air Mouse & Precision")
                } footer: {
                    Text("1€ smoothing removes slow hand tremor without adding lag on fast sweeps. For best precision on Mac/Windows, disable OS pointer acceleration (e.g., LinearMouse on macOS).")
                }

                Section {
                    Toggle("True OLED Black Background", isOn: $oledBlack)
                    Toggle("Auto-Dim When Idle", isOn: $autoDimEnabled)

                    if autoDimEnabled {
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Dim After")
                                Spacer()
                                Text("\(Int(autoDimDelay)) s")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $autoDimDelay, in: 10...60, step: 5)
                        }
                    }
                } header: {
                    Text("Battery Saver (OLED)")
                } footer: {
                    Text("True #000000 black turns off unused OLED pixels. Auto-Dim lowers display brightness while idle and snaps right back the instant you touch the screen.")
                }

                Section("Scroll Rail Tuning") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Scroll Speed")
                            Spacer()
                            Text(String(format: "%.1f×", scrollSpeed))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $scrollSpeed, in: 0.5...3.0, step: 0.1)
                    }
                    Toggle("Invert Scroll Direction", isOn: $invertScroll)
                }

                Section("Decks & Layout") {
                    Button {
                        showSettings = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showDeckManager = true
                        }
                    } label: {
                        Label("Manage Decks (\(store.decks.count))", systemImage: "rectangle.stack")
                    }

                    NavigationLink {
                        ConfigJSONView(store: store)
                    } label: {
                        Label("Import / Export JSON Config", systemImage: "curlybraces")
                    }
                }

                Section("Bridge Status") {
                    LabeledContent("State", value: ble.state.label)
                    LabeledContent("Packets Sent", value: "\(ble.packetsSent)")
                    if !ble.lastStatusText.isEmpty {
                        LabeledContent("Bridge Info", value: ble.lastStatusText)
                    }
                    Button("Release All Keys / Buttons") {
                        ble.sendReleaseAll()
                    }
                    Button("Reconnect BLE") {
                        ble.reconnect()
                    }
                }
            }
            .navigationTitle("Remote Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showSettings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}


// MARK: - OLED Idle Auto-Dim Battery Saver (Zero-Interference Touch Activity Monitor)

@MainActor
private final class IdleDimController: ObservableObject {
    @Published private(set) var isDimmed = false

    private var enabled = false
    private var delay: TimeInterval = 20.0
    private var idleTimer: Timer?
    private var savedBrightness: CGFloat?

    func configure(enabled: Bool, delay: TimeInterval) {
        self.enabled = enabled
        self.delay = max(5.0, delay)

        if !enabled {
            restoreBrightnessImmediately()
            return
        }

        if !isDimmed {
            scheduleIdleTimer()
        }
    }

    func registerActivity() {
        guard enabled else { return }
        if isDimmed {
            restoreBrightnessImmediately()
        }
        scheduleIdleTimer()
    }

    func restoreBrightnessImmediately() {
        idleTimer?.invalidate()
        idleTimer = nil

        if let saved = savedBrightness {
            UIScreen.main.brightness = saved
            savedBrightness = nil
        }
        if isDimmed {
            isDimmed = false
        }
    }

    private func scheduleIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.engageDim()
            }
        }
    }

    private func engageDim() {
        guard enabled, !isDimmed else { return }
        let current = UIScreen.main.brightness
        savedBrightness = current
        UIScreen.main.brightness = min(current, 0.04)
        isDimmed = true
    }

    deinit {
        idleTimer?.invalidate()
    }
}

private struct TouchActivityPassthroughView: UIViewRepresentable {
    let onTouch: () -> Void

    func makeUIView(context: Context) -> PassthroughDetectorUIView {
        let view = PassthroughDetectorUIView()
        view.backgroundColor = .clear
        view.onTouch = onTouch
        return view
    }

    func updateUIView(_ uiView: PassthroughDetectorUIView, context: Context) {
        uiView.onTouch = onTouch
    }

    final class PassthroughDetectorUIView: UIView {
        var onTouch: (() -> Void)?

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            if event?.type == .touches {
                onTouch?()
            }
            return nil
        }
    }
}


// MARK: - Live Native iOS Keyboard Bridge (Streams Real-Time Keystrokes Over BLE)

private struct LiveKeyboardBridge: UIViewRepresentable {
    @Binding var isActive: Bool
    @ObservedObject var ble: BLEManager

    func makeUIView(context: Context) -> LiveKeyboardResponderView {
        let view = LiveKeyboardResponderView()
        view.ble = ble
        view.onDismiss = {
            DispatchQueue.main.async {
                if isActive {
                    isActive = false
                }
            }
        }
        return view
    }

    func updateUIView(_ uiView: LiveKeyboardResponderView, context: Context) {
        uiView.ble = ble
        uiView.onDismiss = {
            DispatchQueue.main.async {
                if isActive {
                    isActive = false
                }
            }
        }

        if isActive && !uiView.isFirstResponder {
            DispatchQueue.main.async {
                uiView.becomeFirstResponder()
            }
        } else if !isActive && uiView.isFirstResponder {
            DispatchQueue.main.async {
                uiView.resignFirstResponder()
            }
        }
    }

    final class LiveKeyboardResponderView: UIView, UIKeyInput {
        weak var ble: BLEManager?
        var onDismiss: (() -> Void)?

        private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
        private lazy var accessoryToolbar: UIView = makeAccessoryToolbar()

        override var canBecomeFirstResponder: Bool { true }
        override var inputAccessoryView: UIView? { accessoryToolbar }

        // Always true so pressing Backspace on the iOS keyboard always sends Backspace to desktop
        var hasText: Bool { true }

        var autocorrectionType: UITextAutocorrectionType = .no
        var autocapitalizationType: UITextAutocapitalizationType = .none
        var spellCheckingType: UITextSpellCheckingType = .no
        var smartQuotesType: UITextSmartQuotesType = .no
        var smartDashesType: UITextSmartDashesType = .no
        var keyboardAppearance: UIKeyboardAppearance = .dark
        var returnKeyType: UIReturnKeyType = .default

        func insertText(_ text: String) {
            guard let ble else { return }
            if text == "\n" {
                ble.sendKey(code: .enter)
                return
            }

            // If user latched a modifier (⌘ / ⌃ / ⌥) in top rail and typed a single character,
            // route it as a real HID shortcut (e.g. ⌘+C, ⌘+V, ⌃+C) instead of plain text.
            if text.count == 1, !ble.activeModifiers.isEmpty, let keyCode = Self.hidKeyCode(for: text) {
                ble.sendKey(modifiers: [], code: keyCode, action: .tap)
                return
            }

            ble.sendText(text)
        }

        func deleteBackward() {
            ble?.sendKey(code: .backspace)
        }

        private func makeAccessoryToolbar() -> UIView {
            let bar = UIView(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 42))
            bar.backgroundColor = UIColor(red: 0.11, green: 0.12, blue: 0.16, alpha: 0.98)

            let topLine = UIView()
            topLine.backgroundColor = UIColor.white.withAlphaComponent(0.12)
            topLine.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(topLine)

            let scroll = UIScrollView()
            scroll.showsHorizontalScrollIndicator = false
            scroll.translatesAutoresizingMaskIntoConstraints = false

            let stack = UIStackView()
            stack.axis = .horizontal
            stack.spacing = 6
            stack.alignment = .center
            stack.translatesAutoresizingMaskIntoConstraints = false

            let quickKeys: [(String, HIDModifier, HIDKeyCode)] = [
                ("⌘C", [.gui], .c),
                ("⌘V", [.gui], .v),
                ("⌘A", [.gui], .a),
                ("⌘Z", [.gui], .z),
                ("Esc", [], .escape),
                ("Tab", [], .tab),
                ("←", [], .leftArrow),
                ("↓", [], .downArrow),
                ("↑", [], .upArrow),
                ("→", [], .rightArrow)
            ]

            for item in quickKeys {
                let btn = UIButton(type: .system)
                var cfg = UIButton.Configuration.filled()
                cfg.title = item.0
                cfg.baseBackgroundColor = UIColor.white.withAlphaComponent(0.11)
                cfg.baseForegroundColor = .white
                cfg.cornerStyle = .medium
                cfg.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
                cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                    var out = incoming
                    out.font = .systemFont(ofSize: 12, weight: .semibold)
                    return out
                }
                btn.configuration = cfg
                btn.addAction(UIAction { [weak self] _ in
                    self?.ble?.sendKey(modifiers: item.1, code: item.2, action: .tap)
                    self?.lightHaptic.impactOccurred(intensity: 0.6)
                }, for: .touchUpInside)
                stack.addArrangedSubview(btn)
            }

            scroll.addSubview(stack)

            let doneBtn = UIButton(type: .system)
            var doneCfg = UIButton.Configuration.filled()
            doneCfg.title = "Done"
            doneCfg.baseBackgroundColor = .systemCyan
            doneCfg.baseForegroundColor = .black
            doneCfg.cornerStyle = .capsule
            doneCfg.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12)
            doneCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = .systemFont(ofSize: 12, weight: .bold)
                return out
            }
            doneBtn.configuration = doneCfg
            doneBtn.translatesAutoresizingMaskIntoConstraints = false
            doneBtn.addAction(UIAction { [weak self] _ in
                self?.resignFirstResponder()
                self?.onDismiss?()
                self?.lightHaptic.impactOccurred()
            }, for: .touchUpInside)

            bar.addSubview(scroll)
            bar.addSubview(doneBtn)

            NSLayoutConstraint.activate([
                topLine.topAnchor.constraint(equalTo: bar.topAnchor),
                topLine.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
                topLine.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
                topLine.heightAnchor.constraint(equalToConstant: 0.5),

                doneBtn.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -8),
                doneBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

                scroll.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 8),
                scroll.trailingAnchor.constraint(equalTo: doneBtn.leadingAnchor, constant: -8),
                scroll.topAnchor.constraint(equalTo: bar.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: bar.bottomAnchor),

                stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
                stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
                stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
                stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
            ])

            return bar
        }

        private static func hidKeyCode(for char: String) -> HIDKeyCode? {
            switch char.lowercased() {
            case "a": return .a
            case "b": return .b
            case "c": return .c
            case "d": return .d
            case "e": return .e
            case "f": return .f
            case "g": return .g
            case "h": return .h
            case "i": return .i
            case "j": return .j
            case "k": return .k
            case "l": return .l
            case "m": return .m
            case "n": return .n
            case "o": return .o
            case "p": return .p
            case "q": return .q
            case "r": return .r
            case "s": return .s
            case "t": return .t
            case "u": return .u
            case "v": return .v
            case "w": return .w
            case "x": return .x
            case "y": return .y
            case "z": return .z
            case "0": return .num0
            case "1": return .num1
            case "2": return .num2
            case "3": return .num3
            case "4": return .num4
            case "5": return .num5
            case "6": return .num6
            case "7": return .num7
            case "8": return .num8
            case "9": return .num9
            case " ": return .space
            case "-": return .minus
            case "=": return .equal
            case "[": return .leftBracket
            case "]": return .rightBracket
            case "/": return .slash
            case "`": return .grave
            default: return nil
            }
        }
    }
}


// MARK: - Top Rail Modifier Key Pill (Tap to Latch One-Handed • Hold for Momentary)

private struct ModifierKeyPill: View {
    let symbol: String
    let label: String
    let flag: HIDModifier
    let tint: Color
    @ObservedObject var ble: BLEManager

    @State private var touchStart: Date?
    @State private var wasActiveOnTouchDown = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    private var isActive: Bool {
        ble.activeModifiers.contains(flag)
    }

    var body: some View {
        HStack(spacing: label.isEmpty ? 0 : 4) {
            Text(symbol)
                .font(.system(size: label.isEmpty ? 15 : 13, weight: .bold))
            if !label.isEmpty {
                Text(label)
                    .font(.caption2.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .background(
            isActive ? tint : Color.white.opacity(0.075),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isActive ? tint : Color.white.opacity(0.11), lineWidth: 1)
        )
        .foregroundStyle(isActive ? Color.black : Color.white.opacity(0.88))
        .shadow(color: isActive ? tint.opacity(0.45) : .clear, radius: 6)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if touchStart == nil {
                        touchStart = Date()
                        wasActiveOnTouchDown = isActive
                        if !isActive {
                            ble.setModifier(flag, active: true)
                            mediumHaptic.impactOccurred(intensity: 0.7)
                        }
                    }
                }
                .onEnded { _ in
                    let held = touchStart.map { Date().timeIntervalSince($0) } ?? 0
                    touchStart = nil

                    if wasActiveOnTouchDown {
                        // Already latched -> tap/release turns it OFF
                        ble.setModifier(flag, active: false)
                        lightHaptic.impactOccurred()
                    } else if held >= 0.32 {
                        // Held down momentarily -> release turns it OFF like a real physical key
                        ble.setModifier(flag, active: false)
                        lightHaptic.impactOccurred(intensity: 0.5)
                    }
                    // Otherwise quick tap (< 0.32s) -> stays LATCHED ON for one-handed Cmd+Scroll / Cmd+Click!
                }
        )
    }
}
