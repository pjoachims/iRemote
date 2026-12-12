import Foundation
import CoreBluetooth

enum AirRemoteBLE {
    static let deviceName = "AirRemote-S3"
    static let serviceUUID = CBUUID(string: "A1B20001-5EED-4C0D-9A11-E53000000001")
    static let commandCharUUID = CBUUID(string: "A1B20002-5EED-4C0D-9A11-E53000000001")
    static let statusCharUUID = CBUUID(string: "A1B20003-5EED-4C0D-9A11-E53000000001")
}

enum HostOS: String, CaseIterable, Identifiable, Codable {
    case macOS = "macOS"
    case windowsLinux = "Win / Linux"

    var id: String { rawValue }

    var primaryModifier: HIDModifier {
        switch self {
        case .macOS: return .gui
        case .windowsLinux: return .ctrl
        }
    }
}

struct HIDModifier: OptionSet, Codable, Hashable {
    let rawValue: UInt8

    static let ctrl  = HIDModifier(rawValue: 0x01)
    static let shift = HIDModifier(rawValue: 0x02)
    static let alt   = HIDModifier(rawValue: 0x04)
    static let gui   = HIDModifier(rawValue: 0x08)

    var symbolString: String {
        var parts: [String] = []
        if contains(.ctrl)  { parts.append("⌃") }
        if contains(.alt)   { parts.append("⌥") }
        if contains(.shift) { parts.append("⇧") }
        if contains(.gui)   { parts.append("⌘") }
        return parts.joined()
    }
}

enum MouseButtonMask: UInt8, CaseIterable, Identifiable, Codable {
    case left   = 0x01
    case right  = 0x02
    case middle = 0x04

    var id: UInt8 { rawValue }

    var label: String {
        switch self {
        case .left: return "Left Click"
        case .right: return "Right Click"
        case .middle: return "Middle Click"
        }
    }

    var defaultIcon: String {
        switch self {
        case .left: return "cursorarrow.click"
        case .right: return "cursorarrow.click.2"
        case .middle: return "computermouse"
        }
    }
}

enum MouseAction: UInt8 {
    case release     = 0x00
    case press       = 0x01
    case click       = 0x02
    case doubleClick = 0x03
}

enum KeyAction: UInt8 {
    case releaseAll = 0x00
    case press      = 0x01
    case tap        = 0x02
}

enum HIDKeyCode: UInt8, CaseIterable, Identifiable, Codable {
    // Letters
    case a = 0x04, b = 0x05, c = 0x06, d = 0x07, e = 0x08, f = 0x09, g = 0x0A
    case h = 0x0B, i = 0x0C, j = 0x0D, k = 0x0E, l = 0x0F, m = 0x10, n = 0x11
    case o = 0x12, p = 0x13, q = 0x14, r = 0x15, s = 0x16, t = 0x17, u = 0x18
    case v = 0x19, w = 0x1A, x = 0x1B, y = 0x1C, z = 0x1D

    // Numbers
    case num1 = 0x1E, num2 = 0x1F, num3 = 0x20, num4 = 0x21, num5 = 0x22
    case num6 = 0x23, num7 = 0x24, num8 = 0x25, num9 = 0x26, num0 = 0x27

    // Control & whitespace
    case enter = 0x28
    case escape = 0x29
    case backspace = 0x2A
    case tab = 0x2B
    case space = 0x2C

    // Symbols
    case minus = 0x2D
    case equal = 0x2E
    case leftBracket = 0x2F
    case rightBracket = 0x30
    case slash = 0x38
    case grave = 0x35

    // Function keys
    case f1 = 0x3A, f2 = 0x3B, f3 = 0x3C, f4 = 0x3D, f5 = 0x3E, f6 = 0x3F
    case f7 = 0x40, f8 = 0x41, f9 = 0x42, f10 = 0x43, f11 = 0x44, f12 = 0x45

    // Navigation
    case pageUp = 0x4B
    case deleteForward = 0x4C
    case pageDown = 0x4E
    case rightArrow = 0x4F
    case leftArrow = 0x50
    case downArrow = 0x51
    case upArrow = 0x52

    var id: UInt8 { rawValue }

    var displayName: String {
        switch self {
        case .a: return "A"
        case .b: return "B"
        case .c: return "C"
        case .d: return "D"
        case .e: return "E"
        case .f: return "F"
        case .g: return "G"
        case .h: return "H"
        case .i: return "I"
        case .j: return "J"
        case .k: return "K"
        case .l: return "L"
        case .m: return "M"
        case .n: return "N"
        case .o: return "O"
        case .p: return "P"
        case .q: return "Q"
        case .r: return "R"
        case .s: return "S"
        case .t: return "T"
        case .u: return "U"
        case .v: return "V"
        case .w: return "W"
        case .x: return "X"
        case .y: return "Y"
        case .z: return "Z"
        case .num1: return "1"
        case .num2: return "2"
        case .num3: return "3"
        case .num4: return "4"
        case .num5: return "5"
        case .num6: return "6"
        case .num7: return "7"
        case .num8: return "8"
        case .num9: return "9"
        case .num0: return "0"
        case .enter: return "Enter ↵"
        case .escape: return "Esc"
        case .backspace: return "Backspace ⌫"
        case .tab: return "Tab ⇥"
        case .space: return "Space"
        case .minus: return "-"
        case .equal: return "="
        case .leftBracket: return "["
        case .rightBracket: return "]"
        case .slash: return "/"
        case .grave: return "`"
        case .f1: return "F1"
        case .f2: return "F2"
        case .f3: return "F3"
        case .f4: return "F4"
        case .f5: return "F5"
        case .f6: return "F6"
        case .f7: return "F7"
        case .f8: return "F8"
        case .f9: return "F9"
        case .f10: return "F10"
        case .f11: return "F11"
        case .f12: return "F12"
        case .pageUp: return "PgUp"
        case .deleteForward: return "Del ⌦"
        case .pageDown: return "PgDn"
        case .rightArrow: return "→"
        case .leftArrow: return "←"
        case .downArrow: return "↓"
        case .upArrow: return "↑"
        }
    }
}

enum ConsumerUsage: UInt16, CaseIterable, Identifiable, Codable {
    case playPause  = 0x00CD
    case nextTrack  = 0x00B5
    case prevTrack  = 0x00B6
    case volumeUp   = 0x00E9
    case volumeDown = 0x00EA
    case mute       = 0x00E2

    var id: UInt16 { rawValue }

    var label: String {
        switch self {
        case .playPause: return "Play / Pause"
        case .nextTrack: return "Next"
        case .prevTrack: return "Prev"
        case .volumeUp: return "Vol +"
        case .volumeDown: return "Vol -"
        case .mute: return "Mute"
        }
    }

    var defaultIcon: String {
        switch self {
        case .playPause: return "playpause.fill"
        case .nextTrack: return "forward.fill"
        case .prevTrack: return "backward.fill"
        case .volumeUp: return "speaker.wave.3.fill"
        case .volumeDown: return "speaker.wave.1.fill"
        case .mute: return "speaker.slash.fill"
        }
    }
}

enum HIDPacket {
    static func mouseMove(dx: Int8, dy: Int8, wheel: Int8 = 0, pan: Int8 = 0) -> Data {
        Data([
            0x01,
            UInt8(bitPattern: dx),
            UInt8(bitPattern: dy),
            UInt8(bitPattern: wheel),
            UInt8(bitPattern: pan)
        ])
    }

    static func mouseButton(_ button: MouseButtonMask, action: MouseAction) -> Data {
        Data([0x02, button.rawValue, action.rawValue])
    }

    static func key(modifiers: HIDModifier = [], code: HIDKeyCode, action: KeyAction = .tap) -> Data {
        Data([0x03, modifiers.rawValue, code.rawValue, action.rawValue])
    }

    static func holdModifiers(_ modifiers: HIDModifier) -> Data {
        if modifiers.isEmpty {
            return Data([0x03, 0x00, 0x00, KeyAction.releaseAll.rawValue])
        }
        return Data([0x03, modifiers.rawValue, 0x00, KeyAction.press.rawValue])
    }

    static func consumer(_ usage: ConsumerUsage) -> Data {
        let low = UInt8(usage.rawValue & 0xFF)
        let high = UInt8((usage.rawValue >> 8) & 0xFF)
        return Data([0x04, low, high])
    }

    static func textChunks(_ text: String) -> [Data] {
        let bytes = Array(text.utf8)
        guard !bytes.isEmpty else { return [] }
        let chunkSize = 18 // Fits safely in default 20-byte BLE ATT payload
        var packets: [Data] = []
        var idx = 0
        while idx < bytes.count {
            let end = min(idx + chunkSize, bytes.count)
            var payload = Data([0x05])
            payload.append(contentsOf: bytes[idx..<end])
            packets.append(payload)
            idx = end
        }
        return packets
    }

    static func releaseAll() -> Data {
        Data([0x06])
    }

    static func tablet(buttons: UInt8, x: UInt16, y: UInt16) -> Data {
        let clampedX = min(x, 32767)
        let clampedY = min(y, 32767)
        return Data([
            0x07,
            buttons & 0x87,
            UInt8(clampedX & 0xFF),
            UInt8((clampedX >> 8) & 0xFF),
            UInt8(clampedY & 0xFF),
            UInt8((clampedY >> 8) & 0xFF)
        ])
    }
}
