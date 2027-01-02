import AppKit
import SwiftUI
import FacemaxCore

/// Visual rules for Facemax, adapted from the Apple design analysis in VoltAgent/awesome-design-md
/// (design-md/apple/DESIGN.md) for a native Mac app: the system font, quiet near-black ink on white and
/// parchment surfaces, one blue for every action, 18-point cards with a hairline and no shadow, and a
/// single soft shadow reserved for the photo. Colors adapt to dark mode; controls stay native.
public enum Theme {
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
    static func hex(_ v: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                blue: CGFloat(v & 0xff) / 255, alpha: alpha)
    }

    /// The one action color: buttons, links, the highlighted area on the photo.
    public static let action = dynamic(light: hex(0x0066cc), dark: hex(0x2997ff))
    /// Fill behind white button text. The darker blue in both modes keeps the label readable (over 4.5:1).
    public static let actionFill = Color(nsColor: hex(0x0066cc))
    public static let ink = dynamic(light: hex(0x1d1d1f), dark: hex(0xf5f5f7))
    public static let muted = dynamic(light: hex(0x6e6e73), dark: hex(0x98989d))
    /// Page background behind cards.
    public static let parchment = dynamic(light: hex(0xf5f5f7), dark: hex(0x1c1c1e))
    public static let card = dynamic(light: hex(0xffffff), dark: hex(0x272729))
    public static let hairline = dynamic(light: hex(0x000000, 0.08), dark: hex(0xffffff, 0.10))
    public static let track = dynamic(light: hex(0x000000, 0.06), dark: hex(0xffffff, 0.10))

    /// Reading status colors. Muted, and never used for actions.
    public static let better = dynamic(light: hex(0x248a3d), dark: hex(0x30d158))
    public static let caution = dynamic(light: hex(0xb25000), dark: hex(0xff9f0a))
    public static let strong = dynamic(light: hex(0xa33b00), dark: hex(0xff7a45))

    public static func color(_ status: ReadingStatus) -> Color {
        switch status {
        case .better: return better
        case .usual: return muted
        case .above: return caution
        case .wellAbove: return strong
        case .learning: return muted
        case .notMeasured: return muted.opacity(0.6)
        }
    }

    public static func color(score: Int?) -> Color {
        guard let score else { return muted }
        switch score {
        case 85...: return better
        case 72..<85: return caution
        default: return strong
        }
    }

    // 8-point spacing.
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
    public static let xl: CGFloat = 32

    public static let cardRadius: CGFloat = 18
    public static let smallRadius: CGFloat = 8

    // Type: weights 400 and 600 only, tight tracking on large sizes.
    public static let display = Font.system(size: 30, weight: .semibold)
    public static let title = Font.system(size: 21, weight: .semibold)
    public static let tagline = Font.system(size: 15, weight: .semibold)
    public static let body = Font.system(size: 13.5)
    public static let caption = Font.system(size: 11.5)
    public static let captionStrong = Font.system(size: 11.5, weight: .semibold)
    public static let number = Font.system(size: 30, weight: .semibold, design: .rounded)
}

/// White (or near-black) card with an 18-point radius and a hairline, no shadow.
struct CardModifier: ViewModifier {
    var padding: CGFloat
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
    }
}

extension View {
    func card(padding: CGFloat = Theme.lg) -> some View { modifier(CardModifier(padding: padding)) }
    /// Tight tracking for headlines.
    func headline(_ font: Font = Theme.title) -> some View { self.font(font).tracking(-0.3).foregroundStyle(Theme.ink) }
}

/// The primary action: a blue capsule that shrinks a little when pressed.
public struct PillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var large: Bool
    public init(large: Bool = false) { self.large = large }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 14 : 13, weight: .regular))
            .foregroundStyle(.white)
            .padding(.vertical, large ? 9 : 6)
            .padding(.horizontal, large ? 22 : 16)
            .background(Capsule().fill(Theme.actionFill.opacity(isEnabled ? 1 : 0.35)))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// The second action next to a pill: the same capsule, outlined.
public struct GhostPillButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(Theme.action)
            .padding(.vertical, 6)
            .padding(.horizontal, 16)
            .overlay(Capsule().strokeBorder(Theme.action, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .contentShape(Capsule())
    }
}
