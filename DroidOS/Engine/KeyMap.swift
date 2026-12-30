import Foundation

/// US keyboard layout: characters to PC (XT, set 1) scan codes, and the special keys
/// the toolbar sends. Extended (E0) keys are written as 0x80 + code, as QEMU expects.
enum KeyMap {
    struct Stroke {
        let keysym: UInt32
        let code: UInt32
        let shift: Bool
    }

    static let shiftCode: UInt32 = 0x2a
    static let altCode: UInt32 = 0x38

    static let escape = Stroke(keysym: 0xff1b, code: 0x01, shift: false)       // Android: Back
    static let homePage = Stroke(keysym: 0x1008ff18, code: 0x80 | 0x32, shift: false) // KEY_HOMEPAGE: Android Home
    static let tab = Stroke(keysym: 0xff09, code: 0x0f, shift: false)
    static let enter = Stroke(keysym: 0xff0d, code: 0x1c, shift: false)
    static let backspace = Stroke(keysym: 0xff08, code: 0x0e, shift: false)

    private static let unshifted: [Character: UInt32] = {
        var map: [Character: UInt32] = [:]
        let rows: [(String, UInt32)] = [("1234567890-=", 0x02), ("qwertyuiop[]", 0x10), ("asdfghjkl;'`", 0x1e), ("zxcvbnm,./", 0x2c)]
        for (chars, start) in rows {
            for (offset, char) in chars.enumerated() { map[char] = start + UInt32(offset) }
        }
        map["\\"] = 0x2b
        map[" "] = 0x39
        return map
    }()

    private static let shifted: [Character: Character] = [
        "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
        "_": "-", "+": "=", "{": "[", "}": "]", ":": ";", "\"": "'", "~": "`", "|": "\\", "<": ",", ">": ".", "?": "/",
    ]

    /// The strokes for a typed character, or nil when the US layout can't type it.
    static func stroke(for character: Character) -> Stroke? {
        if character == "\n" { return enter }
        if character == "\t" { return tab }
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return nil }
        let keysym = scalar.value
        if let code = unshifted[character] { return Stroke(keysym: keysym, code: code, shift: false) }
        if character.isUppercase, let lower = character.lowercased().first, let code = unshifted[lower] {
            return Stroke(keysym: keysym, code: code, shift: true)
        }
        if let base = shifted[character], let code = unshifted[base] {
            return Stroke(keysym: keysym, code: code, shift: true)
        }
        return nil
    }
}

extension VNCClient {
    func tap(_ stroke: KeyMap.Stroke) {
        if stroke.shift { key(keysym: 0xffe1, keycode: KeyMap.shiftCode, down: true) }
        key(keysym: stroke.keysym, keycode: stroke.code, down: true)
        key(keysym: stroke.keysym, keycode: stroke.code, down: false)
        if stroke.shift { key(keysym: 0xffe1, keycode: KeyMap.shiftCode, down: false) }
    }

    func type(_ text: String) {
        for character in text {
            if let stroke = KeyMap.stroke(for: character) { tap(stroke) }
        }
    }

    /// Alt+Tab opens recent apps on Android.
    func recents() {
        key(keysym: 0xffe9, keycode: KeyMap.altCode, down: true)
        tap(KeyMap.tab)
        key(keysym: 0xffe9, keycode: KeyMap.altCode, down: false)
    }
}
