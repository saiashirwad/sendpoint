import AppKit
import Carbon.HIToolbox

/// Global shortcuts.
@MainActor
public enum Keys {
    nonisolated(unsafe) private static var handler: (Int32, Bool) -> Void = { _, _ in }
    private static var refs: [EventHotKeyRef] = []

    public static func install(_ onKey: @escaping @Sendable (Int32, Bool) -> Void) {
        handler = onKey
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let actionId = Int32(id.id - 1)
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { Keys.handler(actionId, down) }
            return noErr
        }, specs.count, &specs, nil, nil)
    }

    public static func bind(codes: [Int32], mods: [Int32], names: [String]) -> [String] {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        var problems: [String] = []

        let count = min(codes.count, mods.count, names.count)
        for i in 0..<count {
            let code = codes[i]
            let mod = mods[i]
            let name = names[i]

            if code < 0 { continue }

            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5344_5054), id: UInt32(i + 1))   // 'SDPT'
            let status = RegisterEventHotKey(UInt32(code), UInt32(mod), id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
            } else {
                let label = shortcutLabel(code: code, mods: Int(mod))
                let problem = label.isEmpty ? "\(name) shortcut is taken by another app" : "\(label) (\(name)) is taken by another app"
                problems.append(problem)
            }
        }
        return problems
    }

    private static func shortcutLabel(code: Int32, mods: Int) -> String {
        var out = ""
        if mods & modCtrl != 0 { out += "⌃" }
        if mods & modOpt != 0 { out += "⌥" }
        if mods & modShift != 0 { out += "⇧" }
        if mods & modCmd != 0 { out += "⌘" }
        guard let k = keyCodes.firstIndex(of: Int(code)) else { return out + "?" }
        return out + keyLabels[k]
    }
}

public let modCmd = 0x100, modShift = 0x200, modOpt = 0x800, modCtrl = 0x1000

public let keyNames = [
    "a", "s", "d", "f", "h", "g", "z", "x", "c", "v", "b", "q", "w", "e", "r", "y", "t",
    "1", "2", "3", "4", "6", "5", "=", "9", "7", "-", "8", "0", "]", "o", "u", "[", "i", "p",
    "return", "l", "j", "'", "k", ";", "\\", ",", "/", "n", "m", ".", "tab", "space", "`", "delete", "escape",
    "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12",
    "left", "right", "down", "up",
]
public let keyCodes = [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17,
    18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
    36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 53,
    122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
    123, 124, 125, 126,
]
let keyLabels = [
    "A", "S", "D", "F", "H", "G", "Z", "X", "C", "V", "B", "Q", "W", "E", "R", "Y", "T",
    "1", "2", "3", "4", "6", "5", "=", "9", "7", "-", "8", "0", "]", "O", "U", "[", "I", "P",
    "↩", "L", "J", "'", "K", ";", "\\", ",", "/", "N", "M", ".", "⇥", "Space", "`", "⌫", "⎋",
    "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
    "←", "→", "↓", "↑",
]
