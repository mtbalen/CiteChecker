import AppKit
import SwiftUI

/// The look, as Inkling's: corners, tints and the small pieces (chips, quiet buttons) the windows share.
enum Theme {
    /// CiteChecker's blue, from the icon's page (lighter in dark mode, to read on it), unless an accent colour has
    /// been chosen in System Settings: then that one, as macOS does for an app with an accent of its own.
    static let nsAccent = NSColor(name: nil) { appearance in
        if UserDefaults.standard.object(forKey: "AppleAccentColor") != nil { return .controlAccentColor }
        return appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.45, green: 0.64, blue: 1.0, alpha: 1)
            : NSColor(srgbRed: 0.16, green: 0.38, blue: 0.80, alpha: 1)
    }
    static let accent = Color(nsColor: nsAccent)

    static let corner: CGFloat = 8
    static let selection = accent.opacity(0.16)
    /// A field, chip or card at rest: a shade off the window.
    static let fill = Color.primary.opacity(0.05)
    static let stroke = Color.primary.opacity(0.08)
    /// Behind a passage of a judgment: a grey a shade darker than the window.
    static let desk = Color.primary.opacity(0.06)

    static let ok = Color(nsColor: .systemGreen)
    static let look = Color(nsColor: .systemOrange)
    static let wrong = Color(nsColor: .systemRed)
}

/// A rounded tag: a count, a citation, a filter that's on.
struct Chip<Label: View>: View {
    var active = false
    @ViewBuilder let label: Label

    var body: some View {
        label
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(active ? Theme.accent : Color.secondary)
            .background(Capsule().fill(active ? Theme.accent.opacity(0.14) : Theme.fill))
            .contentShape(Capsule())
    }
}

/// A chip that's a button (a filter): tinted while on, and a shade darker under the pointer.
struct ChipButtonStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View { ChipButton(configuration: configuration, active: active) }

    private struct ChipButton: View {
        let configuration: Configuration
        let active: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let hot = hovering && isEnabled
            configuration.label
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .foregroundStyle(active ? Theme.accent : hot ? Color.primary : Color.secondary)
                .background(Capsule().fill(active
                    ? Theme.accent.opacity(configuration.isPressed ? 0.3 : hot ? 0.22 : 0.14)
                    : Color.primary.opacity(configuration.isPressed ? 0.15 : hot ? 0.1 : 0.05)))
                .contentShape(Capsule())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.1), value: hovering)
        }
    }
}

/// A quiet button (a report's actions, a clear ✕): no frame at rest; under the pointer a soft rounded fill and the
/// label in full colour.
struct QuietButtonStyle: ButtonStyle {
    var padding = EdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6)

    func makeBody(configuration: Configuration) -> some View { QuietButton(configuration: configuration, padding: padding) }

    private struct QuietButton: View {
        let configuration: Configuration
        let padding: EdgeInsets
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let hot = hovering && isEnabled
            configuration.label
                .padding(padding)
                .foregroundStyle(!isEnabled ? Color.secondary.opacity(0.5) : hot ? Color.primary : Color.secondary)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.15 : hot ? 0.08 : 0)))
                .contentShape(RoundedRectangle(cornerRadius: 6))
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.1), value: hovering)
        }
    }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
    /// For an icon alone, as a ✕.
    static var quietIcon: QuietButtonStyle { QuietButtonStyle(padding: EdgeInsets(top: 2, leading: 3, bottom: 2, trailing: 3)) }
}

/// A check's mark as an icon: ✓ green, ! orange, ✗ red, – grey.
struct MarkIcon: View {
    let mark: CiteMark
    var pending = false

    var body: some View {
        Group {
            if pending {
                ProgressView().controlSize(.mini)
            } else {
                switch mark {
                case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.ok)
                case .look: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.look)
                case .wrong: Image(systemName: "xmark.octagon.fill").foregroundStyle(Theme.wrong)
                case .none: Image(systemName: "minus.circle").foregroundStyle(.tertiary)
                }
            }
        }
        .accessibilityLabel(mark.symbol)
    }
}
