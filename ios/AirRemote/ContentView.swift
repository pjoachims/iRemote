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

    @State private var isEditing = false
    @State private var airLocked = false
    @State private var isHoldingAirPad = false

    // Spatial grid edit-mode gestures
    @State private var paintRect: GridRect?
    @State private var activeEditPreview: (widgetID: UUID, rect: GridRect, valid: Bool)?
    @State private var pendingPlacement: PendingPlacement?

    @State private var editingWidget: RemoteWidget?
    @State private var showDrawMode = false
    @State private var showDeckManager = false
    @State private var showSettings = false
    @State private var showTypeSheet = false
    @State private var textToType = ""
    @State private var topRailShowsModifiers = false
    @AppStorage("airremote.scrollSpeed") private var scrollSpeed: Double = 1.4
    @AppStorage("airremote.invertScroll") private var invertScroll: Bool = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let selectHaptic = UISelectionFeedbackGenerator()
    private let notifyHaptic = UINotificationFeedbackGenerator()

    private let cellInset: CGFloat = 4

    private var motionShouldRun: Bool {
        !isEditing && !showDrawMode && (airLocked || isHoldingAirPad)
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.07, blue: 0.11), Color(red: 0.02, green: 0.03, blue: 0.05)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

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
        }
        .preferredColorScheme(.dark)
        .onAppear {
            motion.onDelta = { dx, dy in
                ble.sendMouseMove(dx: dx, dy: dy)
            }
            lightHaptic.prepare()
            mediumHaptic.prepare()
            selectHaptic.prepare()
            notifyHaptic.prepare()
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                ble.clearModifiers()
            }
        }
        .onChange(of: motionShouldRun) { active in
            motion.isActive = active
        }
        .onChange(of: isEditing) { editing in
            if editing {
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
        .sheet(isPresented: $showTypeSheet) {
            typeTextSheet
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
                showTypeSheet = true
                lightHaptic.impactOccurred()
            } label: {
                Image(systemName: "keyboard")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)

            Button {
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
                Section("Air Mouse Tuning") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Sensitivity")
                            Spacer()
                            Text(String(format: "%.1f", motion.sensitivity))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $motion.sensitivity, in: 4...32, step: 0.5)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Deadzone")
                            Spacer()
                            Text(String(format: "%.3f", motion.deadzone))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $motion.deadzone, in: 0.0...0.15, step: 0.005)
                    }

                    Toggle("Invert Horizontal (X)", isOn: $motion.invertX)
                    Toggle("Invert Vertical (Y)", isOn: $motion.invertY)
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

    private var typeTextSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                TextField("Type text to send to desktop...", text: $textToType, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)
                    .autocorrectionDisabled()

                HStack(spacing: 12) {
                    Button {
                        ble.sendKey(code: .backspace)
                        lightHaptic.impactOccurred()
                    } label: {
                        Label("Backspace", systemImage: "delete.left")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        ble.sendKey(code: .enter)
                        lightHaptic.impactOccurred()
                    } label: {
                        Label("Enter", systemImage: "return")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    guard !textToType.isEmpty else { return }
                    ble.sendText(textToType)
                    textToType = ""
                    mediumHaptic.impactOccurred()
                } label: {
                    Label("Send Text", systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .disabled(textToType.isEmpty)

                Spacer()
            }
            .padding()
            .navigationTitle("Quick Type")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showTypeSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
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
