import SwiftUI

struct WidgetLibrarySheet: View {
    let targetRect: GridRect
    @ObservedObject var store: DeckStore
    let onPick: (RemoteWidget, Bool) -> Void

    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss

    private let tileColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Target area pill
                    HStack(spacing: 8) {
                        Image(systemName: "square.dashed")
                            .foregroundStyle(.cyan)
                        Text("Placing in \(targetRect.colSpan) × \(targetRect.rowSpan) area")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text("col \(targetRect.col), row \(targetRect.row)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    // User's saved custom presets
                    let matchingSaved = filteredSavedPresets
                    if !matchingSaved.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            groupHeader(title: "My Saved Widgets", icon: "star.fill", tint: .yellow)

                            LazyVGrid(columns: tileColumns, spacing: 10) {
                                ForEach(matchingSaved) { saved in
                                    presetTile(widget: saved, opensEditor: false)
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                store.deleteSavedPreset(id: saved.id)
                                            } label: {
                                                Label("Remove from Library", systemImage: "trash")
                                            }
                                        }
                                }
                            }
                        }
                    }

                    // Built-in grouped widget catalog
                    ForEach(filteredBuiltInGroups) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            groupHeader(title: group.title, icon: group.icon, tint: .cyan)

                            LazyVGrid(columns: tileColumns, spacing: 10) {
                                ForEach(group.presets) { preset in
                                    presetTile(widget: preset.template, opensEditor: preset.opensEditorImmediately)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .navigationTitle("Widget Library")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Prev, Esc, Note, Click...")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func groupHeader(title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
        }
    }

    private func presetTile(widget: RemoteWidget, opensEditor: Bool) -> some View {
        let tint = widget.accent.color
        let isNeutral = widget.accent == .neutral

        return Button {
            var placed = widget
            placed.id = UUID()
            placed.rect = targetRect
            onPick(placed, opensEditor)
            dismiss()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: widget.icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isNeutral ? .white : tint)

                Text(widget.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let badge = subtitleBadge(for: widget) {
                    Text(badge)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 78)
            .background(
                isNeutral ? Color.white.opacity(0.08) : tint.opacity(0.13),
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(isNeutral ? Color.white.opacity(0.12) : tint.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func subtitleBadge(for widget: RemoteWidget) -> String? {
        switch widget.kind {
        case .shortcut, .dictate:
            return widget.shortcutBadge
        case .mouseButton:
            return "Holdable"
        case .airMotion:
            return "Gyro"
        case .trackpad:
            return "Touch"
        case .drawingPad:
            return "Sketch"
        case .scrollWheel:
            return "Wheel"
        case .media:
            return "Media"
        case .textMacro:
            return "Macro"
        case .sequence:
            let count = widget.effectiveSequenceSteps.count
            return count == 1 ? "1 step" : "\(count) steps"
        }
    }

    private var filteredSavedPresets: [RemoteWidget] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.savedPresets }
        return store.savedPresets.filter {
            $0.title.lowercased().contains(q) ||
            $0.shortcutBadge.lowercased().contains(q) ||
            $0.kind.displayName.lowercased().contains(q)
        }
    }

    private var filteredBuiltInGroups: [WidgetPresetGroup] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return WidgetPresetCatalog.builtInGroups }

        return WidgetPresetCatalog.builtInGroups.compactMap { group in
            let matchesGroup = group.title.lowercased().contains(q)
            let presets = matchesGroup ? group.presets : group.presets.filter { preset in
                let w = preset.template
                return w.title.lowercased().contains(q) ||
                    w.shortcutBadge.lowercased().contains(q) ||
                    w.kind.displayName.lowercased().contains(q)
            }
            guard !presets.isEmpty else { return nil }
            return WidgetPresetGroup(id: group.id, title: group.title, icon: group.icon, presets: presets)
        }
    }
}

struct WidgetEditorSheet: View {
    @State var draft: RemoteWidget
    @ObservedObject var ble: BLEManager
    let onSave: (RemoteWidget) -> Void
    let onSaveToLibrary: (RemoteWidget) -> Void
    let onDelete: () -> Void

    @State private var savedToLibraryFlash = false
    @State private var editingStepIndex: Int?
    @State private var showStepEditor = false
    @State private var selectedCornerTab: Int = 2 // 0=TL, 1=TR, 2=BL, 3=BR
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    TextField("Button Label", text: $draft.title)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(WidgetAccent.allCases) { accent in
                                Button {
                                    draft.accent = accent
                                } label: {
                                    Circle()
                                        .fill(accent.color)
                                        .frame(width: 28, height: 28)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(.white, lineWidth: draft.accent == accent ? 2.5 : 0)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    DisclosureGroup {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                            ForEach(WidgetIconCatalog.symbols, id: \.self) { symbol in
                                Button {
                                    draft.icon = symbol
                                } label: {
                                    Image(systemName: symbol)
                                        .font(.system(size: 16, weight: .semibold))
                                        .frame(width: 38, height: 38)
                                        .background(
                                            draft.icon == symbol ? draft.accent.color.opacity(0.28) : Color.white.opacity(0.07),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                        .foregroundStyle(draft.icon == symbol ? draft.accent.color : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    } label: {
                        HStack {
                            Text("Icon")
                            Spacer()
                            Image(systemName: draft.icon)
                                .foregroundStyle(draft.accent.color)
                        }
                    }
                }

                actionSection

                Section("Grid Position (\(GridConstants.columns)×\(GridConstants.rows))") {
                    Stepper("Width: \(draft.colSpan) cols", value: $draft.colSpan, in: 1...(GridConstants.columns - draft.col))
                    Stepper("Height: \(draft.rowSpan) rows", value: $draft.rowSpan, in: 1...(GridConstants.rows - draft.row))
                    Stepper("Column X: \(draft.col)", value: $draft.col, in: 0...(GridConstants.columns - draft.colSpan))
                    Stepper("Row Y: \(draft.row)", value: $draft.row, in: 0...(GridConstants.rows - draft.rowSpan))
                }

                Section("Reusable Library") {
                    Button {
                        onSaveToLibrary(draft)
                        withAnimation { savedToLibraryFlash = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            withAnimation { savedToLibraryFlash = false }
                        }
                    } label: {
                        Label(
                            savedToLibraryFlash ? "Saved to My Library!" : "Save Widget to My Library",
                            systemImage: savedToLibraryFlash ? "checkmark.circle.fill" : "star.badge.plus"
                        )
                        .foregroundStyle(savedToLibraryFlash ? .green : .yellow)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Label("Remove from Canvas", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Edit \(draft.kind.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
        .sheet(isPresented: $showStepEditor) {
            if let idx = editingStepIndex, idx < draft.effectiveSequenceSteps.count {
                StepEditorSheet(step: draft.effectiveSequenceSteps[idx]) { updatedStep in
                    var steps = draft.effectiveSequenceSteps
                    if idx < steps.count {
                        steps[idx] = updatedStep
                        draft.sequenceSteps = steps
                    }
                } onDelete: {
                    var steps = draft.effectiveSequenceSteps
                    if idx < steps.count {
                        steps.remove(at: idx)
                        draft.sequenceSteps = steps
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        switch draft.kind {
        case .shortcut:
            Section("Keyboard Shortcut") {
                modifierPicker
                Picker("Key", selection: $draft.keyCode) {
                    ForEach(HIDKeyCode.allCases) { code in
                        Text(code.displayName).tag(code)
                    }
                }
                Toggle("Hold while pressed (instead of Tap)", isOn: $draft.holdMode)

                Button {
                    ble.sendKey(modifiers: draft.modifiers, code: draft.keyCode, action: .tap)
                } label: {
                    Label("Test Shortcut (\(draft.shortcutBadge))", systemImage: "bolt.fill")
                }
            }

        case .dictate:
            Section("Dictation Trigger (Handy)") {
                modifierPicker
                Picker("Key", selection: $draft.keyCode) {
                    ForEach(HIDKeyCode.allCases) { code in
                        Text(code.displayName).tag(code)
                    }
                }
                Toggle("Auto-Enter after Hold & Release", isOn: $draft.autoEnterEnabled)
                if draft.autoEnterEnabled {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Delay before Enter")
                            Spacer()
                            Text(String(format: "%.1f s", draft.autoEnterDelay))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $draft.autoEnterDelay, in: 1.0...5.0, step: 0.5)
                    }
                }
                Button {
                    ble.sendKey(modifiers: draft.modifiers, code: draft.keyCode, action: .tap)
                } label: {
                    Label("Test Trigger (\(draft.shortcutBadge))", systemImage: "bolt.fill")
                }
            }

        case .mouseButton:
            Section("Mouse Button") {
                Picker("Button", selection: $draft.mouseButton) {
                    ForEach(MouseButtonMask.allCases) { btn in
                        Text(btn.label).tag(btn)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: draft.mouseButton) { newBtn in
                    draft.title = newBtn.label
                    draft.icon = newBtn.defaultIcon
                }
            }

        case .media:
            Section("Media Action") {
                Picker("Action", selection: $draft.consumerUsage) {
                    ForEach(ConsumerUsage.allCases) { usage in
                        Text(usage.label).tag(usage)
                    }
                }
                .onChange(of: draft.consumerUsage) { newUsage in
                    draft.title = newUsage.label
                    draft.icon = newUsage.defaultIcon
                }
            }

        case .textMacro:
            Section("Text Macro") {
                TextField("Text to type...", text: $draft.macroText, axis: .vertical)
                    .lineLimit(2...4)
                    .autocorrectionDisabled()
                Toggle("Press Enter after typing", isOn: $draft.macroPressEnter)
                Button {
                    ble.sendText(draft.macroText)
                    if draft.macroPressEnter {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            ble.sendKey(code: .enter)
                        }
                    }
                } label: {
                    Label("Test Macro Now", systemImage: "paperplane.fill")
                }
                .disabled(draft.macroText.isEmpty)
            }

        case .drawingPad:
            Section("Drawing Pad") {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Delay before Drawing on Mac")
                        Spacer()
                        Text(String(format: "%.1f s", draft.effectiveDrawDelay))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { draft.effectiveDrawDelay },
                            set: { draft.drawDelay = $0 }
                        ),
                        in: 0.5...4.0,
                        step: 0.5
                    )
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Drawing Scale on Screen")
                        Spacer()
                        Text(String(format: "%.1f×", draft.effectiveDrawScale))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { draft.effectiveDrawScale },
                            set: { draft.drawScale = $0 }
                        ),
                        in: 0.5...4.0,
                        step: 0.1
                    )
                }
            }

        case .sequence:
            Section("Sequence Steps (Chained in Order)") {
                let steps = draft.effectiveSequenceSteps
                if steps.isEmpty {
                    Text("No steps yet — add clicks, keys, waits, or text below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { idx, step in
                        HStack(spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .frame(width: 20, height: 20)
                                .background(Color.cyan.opacity(0.22), in: Circle())
                                .foregroundStyle(.cyan)

                            Image(systemName: step.kind.icon)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18)

                            Text(step.summary)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)

                            Spacer()

                            if idx > 0 {
                                Button {
                                    var list = draft.effectiveSequenceSteps
                                    list.swapAt(idx, idx - 1)
                                    draft.sequenceSteps = list
                                } label: {
                                    Image(systemName: "arrow.up")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }

                            if idx < steps.count - 1 {
                                Button {
                                    var list = draft.effectiveSequenceSteps
                                    list.swapAt(idx, idx + 1)
                                    draft.sequenceSteps = list
                                } label: {
                                    Image(systemName: "arrow.down")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editingStepIndex = idx
                            showStepEditor = true
                        }
                    }
                    .onDelete { offsets in
                        var list = draft.effectiveSequenceSteps
                        list.remove(atOffsets: offsets)
                        draft.sequenceSteps = list
                    }
                }

                Menu {
                    ForEach(MacroStepKind.allCases) { kind in
                        Button {
                            var list = draft.effectiveSequenceSteps
                            let newStep = MacroStep(kind: kind)
                            list.append(newStep)
                            draft.sequenceSteps = list
                            editingStepIndex = list.count - 1
                            showStepEditor = true
                        } label: {
                            Label(kind.label, systemImage: kind.icon)
                        }
                    }
                } label: {
                    Label("Add Step...", systemImage: "plus.circle.fill")
                        .foregroundStyle(.cyan)
                }

                Button {
                    let toRun = draft.effectiveSequenceSteps
                    Task { @MainActor in
                        await MacroRunner.run(steps: toRun, ble: ble)
                    }
                } label: {
                    Label("Test Sequence Now (\(steps.count) steps)", systemImage: "bolt.fill")
                }
                .disabled(steps.isEmpty)
            }

        case .airMotion:
            Section("Main Pad Gestures") {
                Toggle(
                    "1-Thumb Omni-Scroll (↑ ↓ ← →)",
                    isOn: Binding(
                        get: { draft.effectiveEnableThumbScroll },
                        set: { draft.enableThumbScroll = $0 }
                    )
                )
                Toggle(
                    "2-Finger Pinch to Zoom",
                    isOn: Binding(
                        get: { draft.effectiveEnablePinchZoom },
                        set: { draft.enablePinchZoom = $0 }
                    )
                )
                if draft.effectiveEnablePinchZoom {
                    Picker(
                        "Pinch Zoom Method",
                        selection: Binding(
                            get: { draft.effectivePinchZoomMode },
                            set: { draft.pinchZoomMode = $0 }
                        )
                    ) {
                        ForEach(PinchZoomMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                }
            }

            Section("Corner Pulls & L-Bends (12 Actions)") {
                Toggle(
                    "Enable Corner Pulls & L-Bends",
                    isOn: Binding(
                        get: { draft.effectiveEnableCornerFlicks },
                        set: { draft.enableCornerFlicks = $0 }
                    )
                )
                if draft.effectiveEnableCornerFlicks {
                    Picker("Corner", selection: $selectedCornerTab) {
                        Text("Top-Left").tag(0)
                        Text("Top-Right").tag(1)
                        Text("Bot-Left").tag(2)
                        Text("Bot-Right").tag(3)
                    }
                    .pickerStyle(.segmented)

                    let slots: [CornerActionSlot] = {
                        switch selectedCornerTab {
                        case 0: return [.topLeftDiag, .topLeftHorizIn, .topLeftVertIn]
                        case 1: return [.topRightDiag, .topRightHorizIn, .topRightVertIn]
                        case 2: return [.bottomLeftDiag, .bottomLeftHorizIn, .bottomLeftVertIn]
                        default: return [.bottomRightDiag, .bottomRightHorizIn, .bottomRightVertIn]
                        }
                    }()

                    ForEach(slots) { slot in
                        cornerSlotEditor(slot)
                    }
                }
            }

            Section("Optional Side & Bottom Controls") {
                Toggle(
                    "Bottom Left / Right Click Bar",
                    isOn: Binding(
                        get: { draft.effectiveShowHorizontalScroll && draft.effectiveShowIntegratedClicks },
                        set: {
                            draft.showHorizontalScroll = $0
                            draft.showIntegratedClicks = $0
                        }
                    )
                )
                Toggle(
                    "Separate Vertical Scroll Rail (right edge)",
                    isOn: Binding(
                        get: { draft.effectiveShowVerticalScroll },
                        set: { draft.showVerticalScroll = $0 }
                    )
                )
                Toggle(
                    "Separate Horizontal Scroll Rail",
                    isOn: Binding(
                        get: { draft.effectiveShowSeparateHScrollRail },
                        set: { draft.showSeparateHScrollRail = $0 }
                    )
                )
            }

        case .trackpad, .scrollWheel:
            EmptyView()
        }
    }

    @ViewBuilder
    private func cornerSlotEditor(_ slot: CornerActionSlot) -> some View {
        let current = draft.cornerAction(for: slot)
        VStack(alignment: .leading, spacing: 6) {
            Toggle(
                isOn: Binding(
                    get: { draft.cornerAction(for: slot).effectiveEnabled },
                    set: { enabled in
                        var updated = draft.cornerAction(for: slot)
                        updated.isEnabled = enabled
                        if enabled && updated.title.isEmpty {
                            updated.title = updated.keyCode.displayName
                        }
                        draft.setCornerAction(updated, for: slot)
                    }
                )
            ) {
                HStack(spacing: 6) {
                    Text(slot.gestureLabel)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(current.effectiveEnabled ? .cyan : .secondary)
                    Text(current.shortcutBadge)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            if current.effectiveEnabled {
                TextField(
                    "Label",
                    text: Binding(
                        get: { draft.cornerAction(for: slot).title },
                        set: { newTitle in
                            var updated = draft.cornerAction(for: slot)
                            updated.title = newTitle
                            draft.setCornerAction(updated, for: slot)
                        }
                    )
                )
                .textFieldStyle(.roundedBorder)

                HStack(spacing: 6) {
                    cornerModToggle("⌘", flag: .gui, slot: slot)
                    cornerModToggle("⌥", flag: .alt, slot: slot)
                    cornerModToggle("⌃", flag: .ctrl, slot: slot)
                    cornerModToggle("⇧", flag: .shift, slot: slot)

                    Spacer()

                    Picker(
                        "Key",
                        selection: Binding(
                            get: { draft.cornerAction(for: slot).keyCode },
                            set: { newKey in
                                var updated = draft.cornerAction(for: slot)
                                updated.keyCode = newKey
                                draft.setCornerAction(updated, for: slot)
                            }
                        )
                    ) {
                        ForEach(HIDKeyCode.allCases) { code in
                            Text(code.displayName).tag(code)
                        }
                    }
                    .labelsHidden()
                }

                Toggle(
                    "Hold while armed (Push-to-Talk)",
                    isOn: Binding(
                        get: { draft.cornerAction(for: slot).effectiveHoldWhileArmed },
                        set: { hold in
                            var updated = draft.cornerAction(for: slot)
                            updated.holdWhileArmed = hold
                            draft.setCornerAction(updated, for: slot)
                        }
                    )
                )
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }

    private func cornerModToggle(_ label: String, flag: HIDModifier, slot: CornerActionSlot) -> some View {
        let active = draft.cornerAction(for: slot).modifiers.contains(flag)
        return Button {
            var updated = draft.cornerAction(for: slot)
            if active {
                updated.modifiers.remove(flag)
            } else {
                updated.modifiers.insert(flag)
            }
            draft.setCornerAction(updated, for: slot)
        } label: {
            Text(label)
                .font(.caption.weight(.bold))
                .frame(width: 28, height: 26)
                .background(active ? Color.cyan : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .foregroundStyle(active ? .black : .white)
        }
        .buttonStyle(.plain)
    }

    private var modifierPicker: some View {
        HStack(spacing: 8) {
            Text("Modifiers")
                .foregroundStyle(.secondary)
            Spacer()
            modifierToggle("⌘", flag: .gui)
            modifierToggle("⌥", flag: .alt)
            modifierToggle("⌃", flag: .ctrl)
            modifierToggle("⇧", flag: .shift)
        }
    }

    private func modifierToggle(_ label: String, flag: HIDModifier) -> some View {
        let active = draft.modifiers.contains(flag)
        return Button {
            if active {
                draft.modifiers.remove(flag)
            } else {
                draft.modifiers.insert(flag)
            }
        } label: {
            Text(label)
                .font(.headline)
                .frame(width: 38, height: 34)
                .background(active ? Color.cyan : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(active ? .black : .primary)
        }
        .buttonStyle(.plain)
    }
}

struct DeckManagerSheet: View {
    @ObservedObject var store: DeckStore
    @State private var newDeckName = ""
    @State private var renameText = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Current Deck") {
                    HStack {
                        TextField("Deck Name", text: $renameText)
                        Button("Rename") {
                            store.renameCurrentDeck(to: renameText)
                        }
                        .disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    Button {
                        store.addDeck(name: "\(store.currentDeck.name) Copy", basedOn: store.currentDeck)
                        renameText = store.currentDeck.name
                    } label: {
                        Label("Duplicate Current Deck", systemImage: "plus.square.on.square")
                    }

                    Button(role: .destructive) {
                        store.clearCurrentDeck()
                    } label: {
                        Label("Clear All Widgets on \(store.currentDeck.name)", systemImage: "eraser")
                    }
                }

                Section("Create Blank Deck") {
                    HStack {
                        TextField("e.g. Dupe, Figma, Couch...", text: $newDeckName)
                        Button("Add") {
                            store.addDeck(name: newDeckName)
                            newDeckName = ""
                            renameText = store.currentDeck.name
                        }
                        .disabled(newDeckName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section("All Decks") {
                    ForEach(store.decks) { deck in
                        Button {
                            store.selectedDeckID = deck.id
                            renameText = deck.name
                        } label: {
                            HStack {
                                Text(deck.name)
                                    .foregroundStyle(.primary)
                                Text("(\(deck.widgets.count) widgets)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if deck.id == store.selectedDeckID {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.cyan)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deleteDeck(id: store.decks[idx].id)
                        }
                        renameText = store.currentDeck.name
                    }
                }

                Section("Config Import / Export (JSON)") {
                    NavigationLink {
                        ConfigJSONView(store: store)
                    } label: {
                        Label("Import / Export JSON Config", systemImage: "curlybraces")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        store.resetToDefaults()
                        renameText = store.currentDeck.name
                    } label: {
                        Label("Reset All Decks to Defaults", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .navigationTitle("Manage Decks")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                renameText = store.currentDeck.name
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}


// MARK: - Single Macro Step Editor

struct StepEditorSheet: View {
    @State var step: MacroStep
    let onSave: (MacroStep) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Step Action") {
                    Picker("Type", selection: $step.kind) {
                        ForEach(MacroStepKind.allCases) { kind in
                            Label(kind.label, systemImage: kind.icon).tag(kind)
                        }
                    }
                }

                Section("Parameters") {
                    switch step.kind {
                    case .key:
                        HStack(spacing: 8) {
                            Text("Modifiers")
                                .foregroundStyle(.secondary)
                            Spacer()
                            stepModToggle("⌘", flag: .gui)
                            stepModToggle("⌥", flag: .alt)
                            stepModToggle("⌃", flag: .ctrl)
                            stepModToggle("⇧", flag: .shift)
                        }
                        Picker("Key", selection: $step.keyCode) {
                            ForEach(HIDKeyCode.allCases) { code in
                                Text(code.displayName).tag(code)
                            }
                        }

                    case .mouseClick, .doubleClick:
                        Picker("Mouse Button", selection: $step.mouseButton) {
                            ForEach(MouseButtonMask.allCases) { btn in
                                Text(btn.label).tag(btn)
                            }
                        }
                        .pickerStyle(.segmented)

                    case .text:
                        TextField("Text to type...", text: $step.text, axis: .vertical)
                            .lineLimit(2...4)
                            .autocorrectionDisabled()

                    case .delay:
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Delay")
                                Spacer()
                                Text("\(step.delayMs) ms")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(step.delayMs) },
                                    set: { step.delayMs = Int($0) }
                                ),
                                in: 50...2000,
                                step: 50
                            )
                        }

                    case .media:
                        Picker("Media Action", selection: $step.consumerUsage) {
                            ForEach(ConsumerUsage.allCases) { usage in
                                Text(usage.label).tag(usage)
                            }
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Label("Delete Step", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Edit Step")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(step)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func stepModToggle(_ label: String, flag: HIDModifier) -> some View {
        let active = step.modifiers.contains(flag)
        return Button {
            if active {
                step.modifiers.remove(flag)
            } else {
                step.modifiers.insert(flag)
            }
        } label: {
            Text(label)
                .font(.headline)
                .frame(width: 38, height: 34)
                .background(active ? Color.cyan : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(active ? .black : .primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - JSON Import / Export View

struct ConfigJSONView: View {
    @ObservedObject var store: DeckStore
    @State private var jsonText = ""
    @State private var copiedFlash = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    var body: some View {
        Form {
            Section("Export Current Decks & Library") {
                Button {
                    let exported = store.exportJSON()
                    UIPasteboard.general.string = exported
                    jsonText = exported
                    withAnimation { copiedFlash = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        withAnimation { copiedFlash = false }
                    }
                } label: {
                    Label(
                        copiedFlash ? "Copied JSON to Clipboard!" : "Copy Config JSON to Clipboard",
                        systemImage: copiedFlash ? "checkmark.circle.fill" : "doc.on.doc"
                    )
                    .foregroundStyle(copiedFlash ? .green : .cyan)
                }
            }

            Section("Import Config JSON (Decks, Deck, or Widget List)") {
                Button {
                    if let clip = UIPasteboard.general.string {
                        jsonText = clip
                        statusMessage = nil
                    }
                } label: {
                    Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                }

                TextEditor(text: $jsonText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 160)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)

                if let msg = statusMessage {
                    Text(msg)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(statusIsError ? .red : .green)
                }

                Button {
                    runImport(replaceExisting: false)
                } label: {
                    Label("Merge into My Decks & Library", systemImage: "plus.square.on.square")
                }
                .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button(role: .destructive) {
                    runImport(replaceExisting: true)
                } label: {
                    Label("Replace All Decks with This JSON", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle("JSON Config")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func runImport(replaceExisting: Bool) {
        do {
            let result = try store.importJSON(jsonText, replaceExisting: replaceExisting)
            statusIsError = false
            statusMessage = "Imported \(result.deckCount) deck(s) and \(result.presetCount) library preset(s)!"
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }
}
