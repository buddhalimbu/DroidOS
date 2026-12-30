import SwiftUI

enum Theme {
    static let background = Color(red: 0.039, green: 0.047, blue: 0.063)
    static let green = Color(red: 0.239, green: 0.863, blue: 0.518)
    static let greenDark = Color(red: 0.075, green: 0.145, blue: 0.106)
    static let blue = Color(red: 0.302, green: 0.639, blue: 1.0)
    static let amber = Color(red: 1.0, green: 0.769, blue: 0.420)
    static let amberDark = Color(red: 0.165, green: 0.129, blue: 0.071)
    static let secondary = Color(red: 0.604, green: 0.639, blue: 0.686)
    static let card = Color.white.opacity(0.05)
    static let cardBorder = Color.white.opacity(0.08)
}

struct CardBackground: ViewModifier {
    var radius: CGFloat = 22
    func body(content: Content) -> some View {
        content
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
    }
}

extension View {
    func card(radius: CGFloat = 22) -> some View { modifier(CardBackground(radius: radius)) }
}

/// The small rounded square with a version number or icon, used in lists.
struct VersionBadge: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .heavy))
            .foregroundStyle(color)
            .frame(width: 42, height: 42)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct PillButtonStyle: ButtonStyle {
    var color: Color = Theme.green
    var filled: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .padding(.horizontal, 16)
            .frame(minHeight: 34)
            .foregroundStyle(filled ? Color(red: 0.024, green: 0.125, blue: 0.071) : color)
            .background(filled ? color : color.opacity(0.16), in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct BigButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Color(red: 0.024, green: 0.125, blue: 0.071))
            .background(Theme.green, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// The note that says which engine mode DroidOS will use, and why.
struct EngineModeNote: View {
    let mode: EngineMode

    var body: some View {
        let color = mode == .fast ? Theme.green : Theme.amber
        VStack(alignment: .leading, spacing: 6) {
            Label(mode == .fast ? "Fast mode: JIT is on" : "Slow mode: JIT is off",
                  systemImage: mode == .fast ? "bolt.fill" : "exclamationmark.triangle")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(color)
            Text(mode == .fast
                 ? "JIT is turned on for DroidOS, so Android uses the fast engine. It stays on until you close DroidOS."
                 : "iOS blocks JIT for apps like this, so Android runs slowly and the first start can take a long time. Light apps work, games will lag. To use fast mode, turn on JIT for DroidOS with a tool such as StikDebug, then come back.")
                .font(.system(size: 13))
                .foregroundStyle(Color(white: 0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(mode == .fast ? Theme.greenDark : Theme.amberDark, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(color.opacity(0.4), lineWidth: 1))
    }
}

/// The small pill that shows the engine mode.
struct EngineModePill: View {
    let mode: EngineMode
    var short = false
    var body: some View {
        let color = mode == .fast ? Theme.green : Theme.amber
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(short ? mode.short : mode.label)
        }
        .font(.system(size: short ? 12 : 13, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, short ? 10 : 12)
        .frame(height: short ? 28 : 32)
        .background(mode == .fast ? Theme.greenDark : Theme.amberDark, in: Capsule())
    }
}

extension Int64 {
    var byteText: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}
