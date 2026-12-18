import Foundation
import SwiftUI

enum GridConstants {
    static let columns = 12
    static let rows = 20
}

struct GridRect: Equatable, Hashable, Codable {
    var col: Int
    var row: Int
    var colSpan: Int
    var rowSpan: Int

    var maxCol: Int { col + colSpan }
    var maxRow: Int { row + rowSpan }

    func intersects(_ other: GridRect) -> Bool {
        col < other.maxCol && maxCol > other.col &&
        row < other.maxRow && maxRow > other.row
    }

    var isInBounds: Bool {
        col >= 0 && row >= 0 &&
        colSpan >= 1 && rowSpan >= 1 &&
        maxCol <= GridConstants.columns &&
        maxRow <= GridConstants.rows
    }

    func clamped() -> GridRect {
        let clampedW = max(1, min(GridConstants.columns, colSpan))
        let clampedH = max(1, min(GridConstants.rows, rowSpan))
        let clampedCol = max(0, min(GridConstants.columns - clampedW, col))
        let clampedRow = max(0, min(GridConstants.rows - clampedH, row))
        return GridRect(col: clampedCol, row: clampedRow, colSpan: clampedW, rowSpan: clampedH)
    }
}

struct CornerBendAction: Codable, Equatable {
    var title: String
    var modifiers: HIDModifier
    var keyCode: HIDKeyCode
    var holdWhileArmed: Bool? = nil
    var isEnabled: Bool? = nil

    var effectiveHoldWhileArmed: Bool { holdWhileArmed ?? false }
    var effectiveEnabled: Bool { isEnabled ?? true }

    var shortcutBadge: String {
        guard effectiveEnabled else { return "Empty" }
        let mods = modifiers.symbolString
        return mods.isEmpty ? keyCode.displayName : "\(mods) \(keyCode.displayName)"
    }
}

enum CornerActionSlot: String, CaseIterable, Identifiable, Codable {
    // Top-Left corner
    case topLeftDiag
    case topLeftHorizIn     // → Top-Mid, then ↓ Center
    case topLeftVertIn      // ↓ Left-Mid, then → Center

    // Top-Right corner
    case topRightDiag
    case topRightHorizIn    // ← Top-Mid, then ↓ Center
    case topRightVertIn     // ↓ Right-Mid, then ← Center

    // Bottom-Left corner
    case bottomLeftDiag
    case bottomLeftHorizIn  // → Bottom-Mid, then ↑ Center
    case bottomLeftVertIn   // ↑ Left-Mid, then → Center

    // Bottom-Right corner
    case bottomRightDiag
    case bottomRightHorizIn // ← Bottom-Mid, then ↑ Center
    case bottomRightVertIn  // ↑ Right-Mid, then ← Center

    var id: String { rawValue }

    var gestureLabel: String {
        switch self {
        case .topLeftDiag:        return "↘ Diagonal"
        case .topLeftHorizIn:     return "→ ↓ Top-Mid Bend"
        case .topLeftVertIn:      return "↓ → Left-Mid Bend"
        case .topRightDiag:       return "↙ Diagonal"
        case .topRightHorizIn:    return "← ↓ Top-Mid Bend"
        case .topRightVertIn:     return "↓ ← Right-Mid Bend"
        case .bottomLeftDiag:     return "↗ Diagonal"
        case .bottomLeftHorizIn:  return "→ ↑ Bottom-Mid Bend"
        case .bottomLeftVertIn:   return "↑ → Left-Mid Bend"
        case .bottomRightDiag:    return "↖ Diagonal"
        case .bottomRightHorizIn: return "← ↑ Bottom-Mid Bend"
        case .bottomRightVertIn:  return "↑ ← Right-Mid Bend"
        }
    }

    var defaultAction: CornerBendAction {
        switch self {
        // Top-Left — Revert / History
        case .topLeftDiag:        return CornerBendAction(title: "Esc", modifiers: [], keyCode: .escape)
        case .topLeftHorizIn:     return CornerBendAction(title: "Redo", modifiers: [.gui, .shift], keyCode: .z)
        case .topLeftVertIn:      return CornerBendAction(title: "Undo", modifiers: [.gui], keyCode: .z)

        // Top-Right — Notes & Clipboard
        case .topRightDiag:       return CornerBendAction(title: "+ Note", modifiers: [.alt], keyCode: .c)
        case .topRightHorizIn:    return CornerBendAction(title: "Copy", modifiers: [.gui], keyCode: .c)
        case .topRightVertIn:     return CornerBendAction(title: "Paste", modifiers: [.gui], keyCode: .v)

        // Bottom-Left — Voice & Agent Sends
        case .bottomLeftDiag:     return CornerBendAction(title: "Dictate", modifiers: [.alt], keyCode: .space, holdWhileArmed: true)
        case .bottomLeftHorizIn:  return CornerBendAction(title: "⌥ M", modifiers: [.alt], keyCode: .m)
        case .bottomLeftVertIn:   return CornerBendAction(title: "⌃ Enter", modifiers: [.ctrl], keyCode: .enter)

        // Bottom-Right — Confirm (edge bends intentionally empty for now)
        case .bottomRightDiag:    return CornerBendAction(title: "Enter", modifiers: [], keyCode: .enter)
        case .bottomRightHorizIn: return CornerBendAction(title: "", modifiers: [], keyCode: .space, isEnabled: false)
        case .bottomRightVertIn:  return CornerBendAction(title: "", modifiers: [], keyCode: .space, isEnabled: false)
        }
    }
}

enum PinchZoomMode: String, CaseIterable, Identifiable, Codable {
    case cmdPlusMinus = "cmdPlusMinus"
    case ctrlScroll = "ctrlScroll"
    case cmdScroll = "cmdScroll"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cmdPlusMinus: return "⌘ + / ⌘ − (Universal)"
        case .ctrlScroll: return "⌃ + Scroll (Canvas Pinch)"
        case .cmdScroll: return "⌘ + Scroll (App Zoom)"
        }
    }

    var shortBadge: String {
        switch self {
        case .cmdPlusMinus: return "⌘ ±"
        case .ctrlScroll: return "⌃ Scr"
        case .cmdScroll: return "⌘ Scr"
        }
    }
}

enum WidgetAccent: String, CaseIterable, Identifiable, Codable {
    case cyan
    case orange
    case indigo
    case green
    case pink
    case neutral

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cyan: return "Cyan"
        case .orange: return "Orange"
        case .indigo: return "Indigo"
        case .green: return "Green"
        case .pink: return "Pink"
        case .neutral: return "Neutral"
        }
    }

    var color: Color {
        switch self {
        case .cyan: return .cyan
        case .orange: return .orange
        case .indigo: return .indigo
        case .green: return .green
        case .pink: return .pink
        case .neutral: return .white
        }
    }
}

enum MacroStepKind: String, CaseIterable, Identifiable, Codable {
    case key
    case mouseClick
    case doubleClick
    case text
    case delay
    case media

    var id: String { rawValue }

    var label: String {
        switch self {
        case .key: return "Key Combo"
        case .mouseClick: return "Mouse Click"
        case .doubleClick: return "Double Click"
        case .text: return "Type Text"
        case .delay: return "Wait / Delay"
        case .media: return "Media Key"
        }
    }

    var icon: String {
        switch self {
        case .key: return "command"
        case .mouseClick: return "cursorarrow.click"
        case .doubleClick: return "cursorarrow.click.2"
        case .text: return "text.cursor"
        case .delay: return "timer"
        case .media: return "playpause.fill"
        }
    }
}

struct MacroStep: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var kind: MacroStepKind

    // Key
    var modifiers: HIDModifier = []
    var keyCode: HIDKeyCode = .space

    // Mouse
    var mouseButton: MouseButtonMask = .left

    // Text
    var text: String = ""

    // Delay (milliseconds)
    var delayMs: Int = 150

    // Media
    var consumerUsage: ConsumerUsage = .playPause

    var summary: String {
        switch kind {
        case .key:
            let mods = modifiers.symbolString
            return mods.isEmpty ? keyCode.displayName : "\(mods) \(keyCode.displayName)"
        case .mouseClick:
            return mouseButton.label
        case .doubleClick:
            return "2× \(mouseButton.label)"
        case .text:
            return text.isEmpty ? "Type (empty)" : "Type \"\(text)\""
        case .delay:
            return "Wait \(delayMs)ms"
        case .media:
            return consumerUsage.label
        }
    }

    static func key(_ mods: HIDModifier = [], _ code: HIDKeyCode) -> MacroStep {
        MacroStep(kind: .key, modifiers: mods, keyCode: code)
    }

    static func click(_ button: MouseButtonMask = .left) -> MacroStep {
        MacroStep(kind: .mouseClick, mouseButton: button)
    }

    static func wait(_ ms: Int = 150) -> MacroStep {
        MacroStep(kind: .delay, delayMs: ms)
    }

    static func type(_ text: String) -> MacroStep {
        MacroStep(kind: .text, text: text)
    }
}

enum WidgetKind: String, CaseIterable, Identifiable, Codable {
    case airMotion
    case trackpad
    case drawingPad
    case scrollWheel
    case mouseButton
    case dictate
    case shortcut
    case sequence
    case media
    case textMacro

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .airMotion: return "Air Motion Pad"
        case .trackpad: return "Touch Trackpad"
        case .drawingPad: return "Drawing Pad"
        case .scrollWheel: return "Scroll Rail"
        case .mouseButton: return "Mouse Click"
        case .dictate: return "Dictate (Handy)"
        case .shortcut: return "Keyboard Shortcut"
        case .sequence: return "Multi-Step Sequence"
        case .media: return "Media Key"
        case .textMacro: return "Text Macro"
        }
    }

    var description: String {
        switch self {
        case .airMotion: return "Hold & wave iPhone to move cursor, tap to click, Air Lock"
        case .trackpad: return "Drag thumb to move cursor like a laptop trackpad"
        case .drawingPad: return "Sketch on iPhone, then replay strokes on Mac after a short delay"
        case .scrollWheel: return "Drag up/down to smoothly scroll pages or canvases"
        case .mouseButton: return "Left, Right, or Middle click (holdable for dragging)"
        case .dictate: return "Hold-to-talk hotkey with swipe-to-cancel Auto-Enter"
        case .shortcut: return "Any key + ⌘ ⌥ ⌃ ⇧ modifiers (tap or hold)"
        case .sequence: return "Chain multiple clicks, key combos, waits & text on one button"
        case .media: return "Play/Pause, Next, Prev, Volume, or Mute"
        case .textMacro: return "Type a preset phrase or slash command in one tap"
        }
    }

    var defaultIcon: String {
        switch self {
        case .airMotion: return "gyroscope"
        case .trackpad: return "hand.point.up.left.fill"
        case .drawingPad: return "scribble.variable"
        case .scrollWheel: return "arrow.up.arrow.down"
        case .mouseButton: return "cursorarrow.click"
        case .dictate: return "mic.fill"
        case .shortcut: return "command"
        case .sequence: return "list.number"
        case .media: return "playpause.fill"
        case .textMacro: return "text.bubble.fill"
        }
    }
}

struct RemoteWidget: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var kind: WidgetKind

    // 2D spatial grid geometry (12 x 20)
    var col: Int
    var row: Int
    var colSpan: Int
    var rowSpan: Int

    var title: String
    var icon: String
    var accent: WidgetAccent

    // Mouse Button
    var mouseButton: MouseButtonMask = .left

    // Shortcut & Dictate
    var modifiers: HIDModifier = []
    var keyCode: HIDKeyCode = .space
    var holdMode: Bool = false

    // Dictate Auto-Enter
    var autoEnterEnabled: Bool = true
    var autoEnterDelay: Double = 2.5

    // Media
    var consumerUsage: ConsumerUsage = .playPause

    // Text Macro
    var macroText: String = ""
    var macroPressEnter: Bool = true

    // Drawing Pad (optional for backwards compatibility with saved decks)
    var drawDelay: Double? = nil
    var drawScale: Double? = nil

    // Multi-Step Sequence (optional for backwards compatibility)
    var sequenceSteps: [MacroStep]? = nil

    // Air Motion Pad integrated rails, clicks, gestures, pinch zoom & record trigger (optional for backwards compatibility)
    var enableSwipeScroll: Bool? = nil
    var enableThumbScroll: Bool? = nil
    var enablePinchZoom: Bool? = nil
    var pinchZoomMode: PinchZoomMode? = nil
    var showIntegratedRecord: Bool? = nil
    var recordModifiers: HIDModifier? = nil
    var recordKey: HIDKeyCode? = nil
    var recordAutoEnter: Bool? = nil
    var recordAutoEnterDelay: Double? = nil
    var showVerticalScroll: Bool? = nil
    var showHorizontalScroll: Bool? = nil
    var showSeparateHScrollRail: Bool? = nil
    var showIntegratedClicks: Bool? = nil
    var enableCornerFlicks: Bool? = nil
    var topLeftTitle: String? = nil
    var topLeftModifiers: HIDModifier? = nil
    var topLeftKey: HIDKeyCode? = nil
    var topRightTitle: String? = nil
    var topRightModifiers: HIDModifier? = nil
    var topRightKey: HIDKeyCode? = nil
    var bottomLeftTitle: String? = nil
    var bottomLeftModifiers: HIDModifier? = nil
    var bottomLeftKey: HIDKeyCode? = nil
    var bottomRightTitle: String? = nil
    var bottomRightModifiers: HIDModifier? = nil
    var bottomRightKey: HIDKeyCode? = nil
    var cornerBendActions: [String: CornerBendAction]? = nil

    var effectiveDrawDelay: Double { drawDelay ?? 1.5 }
    var effectiveDrawScale: Double { drawScale ?? 1.6 }
    var effectiveSequenceSteps: [MacroStep] { sequenceSteps ?? [] }
    var effectiveEnableSwipeScroll: Bool { enableSwipeScroll ?? false }
    var effectiveEnableThumbScroll: Bool { enableThumbScroll ?? true }
    var effectiveEnablePinchZoom: Bool { enablePinchZoom ?? true }
    var effectivePinchZoomMode: PinchZoomMode { pinchZoomMode ?? .cmdPlusMinus }
    var effectiveShowIntegratedRecord: Bool { showIntegratedRecord ?? false }
    var effectiveRecordModifiers: HIDModifier { recordModifiers ?? [.alt] }
    var effectiveRecordKey: HIDKeyCode { recordKey ?? .space }
    var effectiveRecordAutoEnter: Bool { recordAutoEnter ?? true }
    var effectiveRecordAutoEnterDelay: Double { recordAutoEnterDelay ?? 2.5 }
    var effectiveShowVerticalScroll: Bool { showVerticalScroll ?? false }
    var effectiveShowHorizontalScroll: Bool { showHorizontalScroll ?? true }
    var effectiveShowSeparateHScrollRail: Bool { showSeparateHScrollRail ?? false }
    var effectiveShowIntegratedClicks: Bool { showIntegratedClicks ?? true }
    var effectiveEnableCornerFlicks: Bool { enableCornerFlicks ?? true }
    var effectiveTopLeftTitle: String { topLeftTitle ?? "Esc" }
    var effectiveTopLeftModifiers: HIDModifier { topLeftModifiers ?? [] }
    var effectiveTopLeftKey: HIDKeyCode { topLeftKey ?? .escape }
    var effectiveTopRightTitle: String { topRightTitle ?? "+ Note" }
    var effectiveTopRightModifiers: HIDModifier { topRightModifiers ?? [.alt] }
    var effectiveTopRightKey: HIDKeyCode { topRightKey ?? .c }
    var effectiveBottomLeftTitle: String { bottomLeftTitle ?? "Dictate" }
    var effectiveBottomLeftModifiers: HIDModifier { bottomLeftModifiers ?? [.alt] }
    var effectiveBottomLeftKey: HIDKeyCode { bottomLeftKey ?? .space }
    var effectiveBottomRightTitle: String { bottomRightTitle ?? "Enter" }
    var effectiveBottomRightModifiers: HIDModifier { bottomRightModifiers ?? [] }
    var effectiveBottomRightKey: HIDKeyCode { bottomRightKey ?? .enter }

    func cornerAction(for slot: CornerActionSlot) -> CornerBendAction {
        if let custom = cornerBendActions?[slot.rawValue] {
            return custom
        }
        switch slot {
        case .topLeftDiag:
            return CornerBendAction(title: effectiveTopLeftTitle, modifiers: effectiveTopLeftModifiers, keyCode: effectiveTopLeftKey)
        case .topRightDiag:
            return CornerBendAction(title: effectiveTopRightTitle, modifiers: effectiveTopRightModifiers, keyCode: effectiveTopRightKey)
        case .bottomLeftDiag:
            let defaultHold = (bottomLeftTitle == nil && bottomLeftKey == nil)
            return CornerBendAction(title: effectiveBottomLeftTitle, modifiers: effectiveBottomLeftModifiers, keyCode: effectiveBottomLeftKey, holdWhileArmed: defaultHold)
        case .bottomRightDiag:
            return CornerBendAction(title: effectiveBottomRightTitle, modifiers: effectiveBottomRightModifiers, keyCode: effectiveBottomRightKey)
        default:
            return slot.defaultAction
        }
    }

    mutating func setCornerAction(_ action: CornerBendAction, for slot: CornerActionSlot) {
        var map = cornerBendActions ?? [:]
        map[slot.rawValue] = action
        cornerBendActions = map
        switch slot {
        case .topLeftDiag:
            topLeftTitle = action.title
            topLeftModifiers = action.modifiers
            topLeftKey = action.keyCode
        case .topRightDiag:
            topRightTitle = action.title
            topRightModifiers = action.modifiers
            topRightKey = action.keyCode
        case .bottomLeftDiag:
            bottomLeftTitle = action.title
            bottomLeftModifiers = action.modifiers
            bottomLeftKey = action.keyCode
        case .bottomRightDiag:
            bottomRightTitle = action.title
            bottomRightModifiers = action.modifiers
            bottomRightKey = action.keyCode
        default:
            break
        }
    }

    var rect: GridRect {
        get { GridRect(col: col, row: row, colSpan: colSpan, rowSpan: rowSpan) }
        set {
            let c = newValue.clamped()
            col = c.col
            row = c.row
            colSpan = c.colSpan
            rowSpan = c.rowSpan
        }
    }

    var shortcutBadge: String {
        let mods = modifiers.symbolString
        if mods.isEmpty {
            return keyCode.displayName
        }
        return "\(mods) \(keyCode.displayName)"
    }

    static func template(for kind: WidgetKind, in rect: GridRect) -> RemoteWidget {
        let r = rect.clamped()
        switch kind {
        case .airMotion:
            return RemoteWidget(
                kind: .airMotion,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Air Motion", icon: "gyroscope", accent: .cyan
            )
        case .trackpad:
            return RemoteWidget(
                kind: .trackpad,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Trackpad", icon: "hand.point.up.left", accent: .indigo
            )
        case .drawingPad:
            return RemoteWidget(
                kind: .drawingPad,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Draw Pad", icon: "scribble.variable", accent: .pink,
                drawDelay: 1.5, drawScale: 1.6
            )
        case .scrollWheel:
            return RemoteWidget(
                kind: .scrollWheel,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Scroll", icon: "arrow.up.arrow.down", accent: .neutral
            )
        case .mouseButton:
            return RemoteWidget(
                kind: .mouseButton,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Left Click", icon: "cursorarrow.click", accent: .cyan,
                mouseButton: .left
            )
        case .dictate:
            return RemoteWidget(
                kind: .dictate,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Trigger Handy", icon: "mic.fill", accent: .orange,
                modifiers: .alt, keyCode: .space, holdMode: true,
                autoEnterEnabled: true, autoEnterDelay: 2.5
            )
        case .shortcut:
            return RemoteWidget(
                kind: .shortcut,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "+ Note", icon: "note.text.badge.plus", accent: .green,
                modifiers: [.alt], keyCode: .c, holdMode: false
            )
        case .sequence:
            return RemoteWidget(
                kind: .sequence,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Click+Note", icon: "note.text.badge.plus", accent: .green,
                sequenceSteps: [
                    .click(.left),
                    .wait(120),
                    .key([.alt], .c)
                ]
            )
        case .media:
            return RemoteWidget(
                kind: .media,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "Play", icon: "playpause.fill", accent: .cyan,
                consumerUsage: .playPause
            )
        case .textMacro:
            return RemoteWidget(
                kind: .textMacro,
                col: r.col, row: r.row, colSpan: r.colSpan, rowSpan: r.rowSpan,
                title: "LGTM", icon: "text.bubble.fill", accent: .pink,
                macroText: "Looks good!", macroPressEnter: true
            )
        }
    }
}

struct RemoteDeck: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var widgets: [RemoteWidget]
}

enum WidgetIconCatalog {
    static let symbols: [String] = [
        "note.text.badge.plus", "plus.bubble.fill", "pencil.and.outline", "scribble.variable",
        "mic.fill", "waveform", "sparkles", "bolt.fill",
        "star.fill", "1.circle.fill", "2.circle.fill", "3.circle.fill",
        "arrow.left", "arrow.right", "arrow.up", "arrow.down",
        "chevron.left", "chevron.right", "return", "escape", "delete.left",
        "command", "option", "space", "keyboard",
        "cursorarrow.click", "cursorarrow.click.2", "gyroscope", "hand.point.up.left",
        "doc.on.doc", "doc.on.clipboard", "arrow.uturn.backward", "checkmark.circle.fill",
        "xmark.circle.fill", "paperplane.fill", "magnifyingglass", "square.on.square",
        "playpause.fill", "backward.fill", "forward.fill",
        "speaker.wave.3.fill", "speaker.wave.1.fill", "speaker.slash.fill"
    ]
}

struct WidgetPreset: Identifiable {
    let id: String
    let template: RemoteWidget
    var opensEditorImmediately: Bool = false
}

struct WidgetPresetGroup: Identifiable {
    let id: String
    let title: String
    let icon: String
    let presets: [WidgetPreset]
}

enum WidgetPresetCatalog {
    static let builtInGroups: [WidgetPresetGroup] = [
        WidgetPresetGroup(
            id: "pointer",
            title: "Pointer & Clicks",
            icon: "cursorarrow.motionlines",
            presets: [
                WidgetPreset(id: "air-motion", template: RemoteWidget(kind: .airMotion, col: 0, row: 0, colSpan: 10, rowSpan: 8, title: "Air Motion", icon: "gyroscope", accent: .cyan)),
                WidgetPreset(id: "trackpad", template: RemoteWidget(kind: .trackpad, col: 0, row: 0, colSpan: 10, rowSpan: 8, title: "Trackpad", icon: "hand.point.up.left", accent: .indigo)),
                WidgetPreset(id: "drawing-pad", template: RemoteWidget(kind: .drawingPad, col: 0, row: 0, colSpan: 12, rowSpan: 8, title: "Draw Pad", icon: "scribble.variable", accent: .pink, drawDelay: 1.5, drawScale: 1.6)),
                WidgetPreset(id: "scroll", template: RemoteWidget(kind: .scrollWheel, col: 0, row: 0, colSpan: 2, rowSpan: 8, title: "V-Scroll", icon: "arrow.up.arrow.down", accent: .neutral)),
                WidgetPreset(id: "h-scroll", template: RemoteWidget(kind: .scrollWheel, col: 0, row: 0, colSpan: 12, rowSpan: 2, title: "H-Scroll", icon: "arrow.left.arrow.right", accent: .cyan)),
                WidgetPreset(id: "left-click", template: RemoteWidget(kind: .mouseButton, col: 0, row: 0, colSpan: 6, rowSpan: 5, title: "Left Click", icon: "cursorarrow.click", accent: .cyan, mouseButton: .left)),
                WidgetPreset(id: "right-click", template: RemoteWidget(kind: .mouseButton, col: 0, row: 0, colSpan: 6, rowSpan: 5, title: "Right Click", icon: "cursorarrow.click.2", accent: .indigo, mouseButton: .right)),
                WidgetPreset(id: "mid-click", template: RemoteWidget(kind: .mouseButton, col: 0, row: 0, colSpan: 4, rowSpan: 4, title: "Middle", icon: "computermouse", accent: .neutral, mouseButton: .middle))
            ]
        ),
        WidgetPresetGroup(
            id: "dictation",
            title: "Dictation & Voice",
            icon: "mic.fill",
            presets: [
                WidgetPreset(id: "handy-auto", template: RemoteWidget(kind: .dictate, col: 0, row: 0, colSpan: 12, rowSpan: 4, title: "Handy Auto-↵", icon: "mic.fill", accent: .orange, modifiers: .alt, keyCode: .space, holdMode: true, autoEnterEnabled: true, autoEnterDelay: 2.5)),
                WidgetPreset(id: "handy-manual", template: RemoteWidget(kind: .dictate, col: 0, row: 0, colSpan: 12, rowSpan: 4, title: "Handy Manual", icon: "waveform", accent: .orange, modifiers: .alt, keyCode: .space, holdMode: true, autoEnterEnabled: false, autoEnterDelay: 2.5))
            ]
        ),
        WidgetPresetGroup(
            id: "navigation",
            title: "Navigation & Keys",
            icon: "arrow.left.arrow.right",
            presets: [
                WidgetPreset(id: "nav-prev", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Prev", icon: "arrow.left", accent: .neutral, modifiers: [], keyCode: .leftArrow)),
                WidgetPreset(id: "nav-next", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Next", icon: "arrow.right", accent: .neutral, modifiers: [], keyCode: .rightArrow)),
                WidgetPreset(id: "nav-up", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Up", icon: "arrow.up", accent: .neutral, modifiers: [], keyCode: .upArrow)),
                WidgetPreset(id: "nav-down", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Down", icon: "arrow.down", accent: .neutral, modifiers: [], keyCode: .downArrow)),
                WidgetPreset(id: "key-esc", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Esc", icon: "escape", accent: .neutral, modifiers: [], keyCode: .escape)),
                WidgetPreset(id: "key-enter", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Enter", icon: "return", accent: .green, modifiers: [], keyCode: .enter)),
                WidgetPreset(id: "key-space", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Space", icon: "space", accent: .neutral, modifiers: [], keyCode: .space)),
                WidgetPreset(id: "key-back", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Back", icon: "delete.left", accent: .neutral, modifiers: [], keyCode: .backspace)),
                WidgetPreset(id: "key-tab", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Tab", icon: "arrow.right.to.line", accent: .neutral, modifiers: [], keyCode: .tab))
            ]
        ),
        WidgetPresetGroup(
            id: "canvas",
            title: "Canvas & Editing",
            icon: "note.text.badge.plus",
            presets: [
                WidgetPreset(id: "canvas-note", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "+ Note", icon: "note.text.badge.plus", accent: .green, modifiers: [.alt], keyCode: .c)),
                WidgetPreset(id: "edit-copy", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Copy", icon: "doc.on.doc", accent: .cyan, modifiers: [.gui], keyCode: .c)),
                WidgetPreset(id: "edit-paste", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Paste", icon: "doc.on.clipboard", accent: .cyan, modifiers: [.gui], keyCode: .v)),
                WidgetPreset(id: "edit-undo", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Undo", icon: "arrow.uturn.backward", accent: .neutral, modifiers: [.gui], keyCode: .z)),
                WidgetPreset(id: "edit-redo", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Redo", icon: "arrow.uturn.forward", accent: .neutral, modifiers: [.gui, .shift], keyCode: .z)),
                WidgetPreset(id: "app-switch", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Apps", icon: "square.on.square", accent: .indigo, modifiers: [.gui], keyCode: .tab)),
                WidgetPreset(id: "spotlight", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Search", icon: "magnifyingglass", accent: .indigo, modifiers: [.gui], keyCode: .space))
            ]
        ),
        WidgetPresetGroup(
            id: "herdr",
            title: "Herdr Agents",
            icon: "sparkles",
            presets: [
                WidgetPreset(id: "herdr-prev", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 6, rowSpan: 2, title: "Prev Agent", icon: "chevron.left", accent: .indigo, modifiers: [.gui], keyCode: .leftBracket)),
                WidgetPreset(id: "herdr-next", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 6, rowSpan: 2, title: "Next Agent", icon: "chevron.right", accent: .indigo, modifiers: [.gui], keyCode: .rightBracket)),
                WidgetPreset(id: "herdr-1", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Fav 1", icon: "1.circle.fill", accent: .cyan, modifiers: [.gui], keyCode: .num1)),
                WidgetPreset(id: "herdr-2", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Fav 2", icon: "2.circle.fill", accent: .cyan, modifiers: [.gui], keyCode: .num2)),
                WidgetPreset(id: "herdr-3", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Fav 3", icon: "3.circle.fill", accent: .cyan, modifiers: [.gui], keyCode: .num3)),
                WidgetPreset(id: "agent-ctrl-enter", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 3, title: "Mid Send", icon: "paperplane.circle.fill", accent: .cyan, modifiers: [.ctrl], keyCode: .enter)),
                WidgetPreset(id: "agent-ctrl-m", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 3, title: "Ctrl+M", icon: "bolt.circle.fill", accent: .indigo, modifiers: [.ctrl], keyCode: .m)),
                WidgetPreset(id: "agent-alt-m", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 3, title: "Opt+M", icon: "bolt.circle.fill", accent: .pink, modifiers: [.alt], keyCode: .m))
            ]
        ),
        WidgetPresetGroup(
            id: "media",
            title: "Media Controls",
            icon: "playpause.fill",
            presets: [
                WidgetPreset(id: "media-play", template: RemoteWidget(kind: .media, col: 0, row: 0, colSpan: 4, rowSpan: 2, title: "Play", icon: "playpause.fill", accent: .cyan, consumerUsage: .playPause)),
                WidgetPreset(id: "media-prev", template: RemoteWidget(kind: .media, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Prev", icon: "backward.fill", accent: .neutral, consumerUsage: .prevTrack)),
                WidgetPreset(id: "media-next", template: RemoteWidget(kind: .media, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Next", icon: "forward.fill", accent: .neutral, consumerUsage: .nextTrack)),
                WidgetPreset(id: "media-voldown", template: RemoteWidget(kind: .media, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Vol -", icon: "speaker.wave.1.fill", accent: .neutral, consumerUsage: .volumeDown)),
                WidgetPreset(id: "media-mute", template: RemoteWidget(kind: .media, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Mute", icon: "speaker.slash.fill", accent: .orange, consumerUsage: .mute)),
                WidgetPreset(id: "media-volup", template: RemoteWidget(kind: .media, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Vol +", icon: "speaker.wave.3.fill", accent: .neutral, consumerUsage: .volumeUp))
            ]
        ),
        WidgetPresetGroup(
            id: "custom",
            title: "Build Your Own",
            icon: "wand.and.stars",
            presets: [
                WidgetPreset(id: "custom-shortcut", template: RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 3, rowSpan: 2, title: "Shortcut", icon: "command", accent: .pink, modifiers: [.gui], keyCode: .k), opensEditorImmediately: true),
                WidgetPreset(id: "custom-sequence", template: RemoteWidget(kind: .sequence, col: 0, row: 0, colSpan: 4, rowSpan: 2, title: "Sequence", icon: "list.number", accent: .pink, sequenceSteps: [.click(.left), .wait(120), .key([.alt], .c)]), opensEditorImmediately: true),
                WidgetPreset(id: "custom-macro", template: RemoteWidget(kind: .textMacro, col: 0, row: 0, colSpan: 4, rowSpan: 2, title: "Text Macro", icon: "text.bubble.fill", accent: .pink, macroText: "Looks good!", macroPressEnter: true), opensEditorImmediately: true),
                WidgetPreset(id: "preset-click-note", template: RemoteWidget(kind: .sequence, col: 0, row: 0, colSpan: 4, rowSpan: 2, title: "Click+Note", icon: "note.text.badge.plus", accent: .green, sequenceSteps: [.click(.left), .wait(120), .key([.alt], .c)]))
            ]
        )
    ]
}

struct AirRemoteConfigBundle: Codable {
    var version: Int = 1
    var decks: [RemoteDeck]
    var savedPresets: [RemoteWidget]
}

enum MacroRunner {
    @MainActor
    static func run(
        steps: [MacroStep],
        ble: BLEManager,
        onStep: ((Int) -> Void)? = nil
    ) async {
        for (idx, step) in steps.enumerated() {
            if Task.isCancelled { break }
            onStep?(idx)
            switch step.kind {
            case .key:
                ble.sendKey(modifiers: step.modifiers, code: step.keyCode, action: .tap)
                try? await Task.sleep(nanoseconds: 35_000_000)
            case .mouseClick:
                ble.sendMouseButton(step.mouseButton, action: .click)
                try? await Task.sleep(nanoseconds: 35_000_000)
            case .doubleClick:
                ble.sendMouseButton(step.mouseButton, action: .doubleClick)
                try? await Task.sleep(nanoseconds: 85_000_000)
            case .text:
                if !step.text.isEmpty {
                    ble.sendText(step.text)
                    // Allow ESP32-S3 time to type each char (4ms/char + BLE margin)
                    let waitMs = max(60, step.text.utf8.count * 8 + 40)
                    try? await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
                }
            case .delay:
                let ms = max(10, min(5000, step.delayMs))
                try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
            case .media:
                ble.sendConsumer(step.consumerUsage)
                try? await Task.sleep(nanoseconds: 35_000_000)
            }
        }
    }
}

final class DeckStore: ObservableObject {
    @Published var decks: [RemoteDeck] = [] {
        didSet { save() }
    }
    @Published var selectedDeckID: UUID = UUID() {
        didSet {
            UserDefaults.standard.set(selectedDeckID.uuidString, forKey: selectedDeckKey)
        }
    }
    @Published var savedPresets: [RemoteWidget] = [] {
        didSet { savePresets() }
    }

    private let decksKey = "airremote.decks.v8"
    private let selectedDeckKey = "airremote.selectedDeckID.v8"
    private let savedPresetsKey = "airremote.savedPresets.v1"

    init() {
        load()
    }

    func savePreset(_ widget: RemoteWidget) {
        var copy = widget
        copy.id = UUID()
        // Replace existing preset with same title + kind if already saved, otherwise append
        if let idx = savedPresets.firstIndex(where: { $0.title == copy.title && $0.kind == copy.kind }) {
            savedPresets[idx] = copy
        } else {
            savedPresets.insert(copy, at: 0)
        }
    }

    func deleteSavedPreset(id: UUID) {
        savedPresets.removeAll { $0.id == id }
    }

    var currentDeckIndex: Int {
        decks.firstIndex(where: { $0.id == selectedDeckID }) ?? 0
    }

    var currentDeck: RemoteDeck {
        if decks.isEmpty {
            return Self.defaultDecks()[0]
        }
        return decks[currentDeckIndex]
    }

    func canPlace(_ rect: GridRect, ignoring widgetID: UUID? = nil) -> Bool {
        guard rect.isInBounds else { return false }
        for existing in currentDeck.widgets {
            if let ignore = widgetID, existing.id == ignore { continue }
            if existing.rect.intersects(rect) {
                return false
            }
        }
        return true
    }

    func addWidget(_ widget: RemoteWidget) {
        guard !decks.isEmpty else { return }
        decks[currentDeckIndex].widgets.append(widget)
    }

    func updateWidget(_ widget: RemoteWidget) {
        guard !decks.isEmpty else { return }
        let deckIdx = currentDeckIndex
        if let idx = decks[deckIdx].widgets.firstIndex(where: { $0.id == widget.id }) {
            decks[deckIdx].widgets[idx] = widget
        }
    }

    func deleteWidget(id: UUID) {
        guard !decks.isEmpty else { return }
        decks[currentDeckIndex].widgets.removeAll { $0.id == id }
    }

    func clearCurrentDeck() {
        guard !decks.isEmpty else { return }
        decks[currentDeckIndex].widgets = []
    }

    func addDeck(name: String, basedOn source: RemoteDeck? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Deck \(decks.count + 1)" : trimmed
        let widgets: [RemoteWidget]
        if let source {
            widgets = source.widgets.map {
                var copy = $0
                copy.id = UUID()
                return copy
            }
        } else {
            widgets = [] // Fresh blank canvas ready to paint!
        }
        let deck = RemoteDeck(name: finalName, widgets: widgets)
        decks.append(deck)
        selectedDeckID = deck.id
    }

    func renameCurrentDeck(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !decks.isEmpty else { return }
        decks[currentDeckIndex].name = trimmed
    }

    func deleteDeck(id: UUID) {
        guard decks.count > 1 else { return }
        decks.removeAll { $0.id == id }
        if !decks.contains(where: { $0.id == selectedDeckID }), let first = decks.first {
            selectedDeckID = first.id
        }
    }

    func resetToDefaults() {
        let defaults = Self.defaultDecks()
        decks = defaults
        selectedDeckID = defaults[0].id
    }

    // MARK: - JSON Import / Export

    func exportJSON() -> String {
        let bundle = AirRemoteConfigBundle(version: 1, decks: decks, savedPresets: savedPresets)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(bundle),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    func importJSON(_ jsonString: String, replaceExisting: Bool) throws -> (deckCount: Int, presetCount: Int) {
        guard let data = jsonString.data(using: .utf8) else {
            throw NSError(domain: "AirRemote", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 text."])
        }
        let decoder = JSONDecoder()

        // Accept either full AirRemoteConfigBundle OR a single RemoteDeck OR an array of RemoteWidget presets
        if let bundle = try? decoder.decode(AirRemoteConfigBundle.self, from: data) {
            if replaceExisting && !bundle.decks.isEmpty {
                decks = bundle.decks
                savedPresets = bundle.savedPresets
                selectedDeckID = decks[0].id
            } else {
                for var deck in bundle.decks {
                    deck.id = UUID()
                    decks.append(deck)
                }
                for preset in bundle.savedPresets {
                    savePreset(preset)
                }
                if let last = decks.last, !bundle.decks.isEmpty {
                    selectedDeckID = last.id
                }
            }
            return (bundle.decks.count, bundle.savedPresets.count)
        } else if var singleDeck = try? decoder.decode(RemoteDeck.self, from: data) {
            singleDeck.id = UUID()
            if replaceExisting {
                decks = [singleDeck]
            } else {
                decks.append(singleDeck)
            }
            selectedDeckID = singleDeck.id
            return (1, 0)
        } else if let presetList = try? decoder.decode([RemoteWidget].self, from: data), !presetList.isEmpty {
            for preset in presetList {
                savePreset(preset)
            }
            return (0, presetList.count)
        } else {
            throw NSError(
                domain: "AirRemote",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Could not parse JSON. Expected an AirRemote config bundle, deck, or widget list."]
            )
        }
    }

    // MARK: - Persistence

    private func load() {
        if let data = UserDefaults.standard.data(forKey: decksKey),
           let decoded = try? JSONDecoder().decode([RemoteDeck].self, from: data),
           !decoded.isEmpty {
            decks = decoded
        } else {
            decks = Self.defaultDecks()
        }

        if let savedID = UserDefaults.standard.string(forKey: selectedDeckKey),
           let uuid = UUID(uuidString: savedID),
           decks.contains(where: { $0.id == uuid }) {
            selectedDeckID = uuid
        } else if let first = decks.first {
            selectedDeckID = first.id
        }

        if let presetData = UserDefaults.standard.data(forKey: savedPresetsKey),
           let decodedPresets = try? JSONDecoder().decode([RemoteWidget].self, from: presetData) {
            savedPresets = decodedPresets
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(decks) else { return }
        UserDefaults.standard.set(data, forKey: decksKey)
    }

    private func savePresets() {
        guard let data = try? JSONEncoder().encode(savedPresets) else { return }
        UserDefaults.standard.set(data, forKey: savedPresetsKey)
    }

    // MARK: - Starter Decks on 12x20 Grid

    static func defaultDecks() -> [RemoteDeck] {
        let reviewDeck = RemoteDeck(
            name: "Review",
            widgets: [
                RemoteWidget(kind: .airMotion, col: 0, row: 0, colSpan: 12, rowSpan: 14, title: "Air Motion", icon: "gyroscope", accent: .cyan),
                RemoteWidget(kind: .shortcut, col: 0, row: 14, colSpan: 3, rowSpan: 3, title: "⌃ Enter", icon: "paperplane.circle.fill", accent: .cyan, modifiers: [.ctrl], keyCode: .enter),
                RemoteWidget(kind: .shortcut, col: 0, row: 17, colSpan: 3, rowSpan: 3, title: "⌃ M", icon: "bolt.circle.fill", accent: .indigo, modifiers: [.ctrl], keyCode: .m),
                RemoteWidget(kind: .dictate, col: 3, row: 14, colSpan: 9, rowSpan: 6, title: "Trigger Handy", icon: "mic.fill", accent: .orange, modifiers: .alt, keyCode: .space, holdMode: true, autoEnterEnabled: true, autoEnterDelay: 2.5)
            ]
        )

        let herdrDeck = RemoteDeck(
            name: "Herdr",
            widgets: [
                RemoteWidget(kind: .shortcut, col: 0, row: 0, colSpan: 6, rowSpan: 2, title: "Prev Agent", icon: "chevron.left", accent: .indigo, modifiers: [.gui], keyCode: .leftBracket),
                RemoteWidget(kind: .shortcut, col: 6, row: 0, colSpan: 6, rowSpan: 2, title: "Next Agent", icon: "chevron.right", accent: .indigo, modifiers: [.gui], keyCode: .rightBracket),

                RemoteWidget(kind: .shortcut, col: 0, row: 2, colSpan: 3, rowSpan: 2, title: "Fav 1", icon: "1.circle.fill", accent: .cyan, modifiers: [.gui], keyCode: .num1),
                RemoteWidget(kind: .shortcut, col: 3, row: 2, colSpan: 3, rowSpan: 2, title: "Fav 2", icon: "2.circle.fill", accent: .cyan, modifiers: [.gui], keyCode: .num2),
                RemoteWidget(kind: .shortcut, col: 6, row: 2, colSpan: 3, rowSpan: 2, title: "Fav 3", icon: "3.circle.fill", accent: .cyan, modifiers: [.gui], keyCode: .num3),
                RemoteWidget(kind: .shortcut, col: 9, row: 2, colSpan: 3, rowSpan: 2, title: "+ Note", icon: "note.text.badge.plus", accent: .green, modifiers: [.alt], keyCode: .c),

                RemoteWidget(kind: .airMotion, col: 0, row: 4, colSpan: 12, rowSpan: 10, title: "Air Motion", icon: "gyroscope", accent: .cyan),

                RemoteWidget(kind: .dictate, col: 0, row: 14, colSpan: 12, rowSpan: 6, title: "Trigger Handy", icon: "mic.fill", accent: .orange, modifiers: .alt, keyCode: .space, holdMode: true, autoEnterEnabled: true, autoEnterDelay: 2.5)
            ]
        )

        let blankDeck = RemoteDeck(
            name: "Custom",
            widgets: []
        )

        return [reviewDeck, herdrDeck, blankDeck]
    }
}
