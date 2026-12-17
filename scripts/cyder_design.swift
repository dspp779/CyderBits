import AppKit
import QuartzCore

/// Cyder's shared visual spec for the library, preferences and game options
/// windows: three type sizes (15 / 13 / 11) with two named 12pt exceptions,
/// a 4pt spacing grid, a few radii, text colours for status roles that keep
/// a 4.5:1 contrast in light and dark, and motion that honours Reduce Motion.
///
/// Status dots and fills keep the system colours; only text uses the roles
/// below, because system green and orange fall under 4.5:1 as 11pt text.
/// The primary action keeps the user's accent colour (`controlAccentColor`).
enum CyderDesign {
    // MARK: Type

    enum Font {
        /// Window and page titles.
        static var title: NSFont { .systemFont(ofSize: 15, weight: .semibold) }
        /// Content, labels and buttons.
        static var body: NSFont { .systemFont(ofSize: 13) }
        /// Choice names in a radio list.
        static var bodyMedium: NSFont { .systemFont(ofSize: 13, weight: .medium) }
        static var bodyEmphasis: NSFont { .systemFont(ofSize: 13, weight: .semibold) }
        /// Notes, explanations and status lines.
        static var caption: NSFont { .systemFont(ofSize: 11) }
        /// Group headings and badges.
        static var captionEmphasis: NSFont { .systemFont(ofSize: 11, weight: .semibold) }
        /// Counters that change while visible, so digits keep their width.
        static var captionDigits: NSFont { .monospacedDigitSystemFont(ofSize: 11, weight: .regular) }
        /// Exception: a game's name under its library tile (two lines at most).
        static func gameName(emphasized: Bool = false) -> NSFont {
            .systemFont(ofSize: 12, weight: emphasized ? .semibold : .regular)
        }
        /// Exception: monospaced input for environment variables and arguments.
        static var input: NSFont { .monospacedSystemFont(ofSize: 12, weight: .regular) }

        /// The sizes any text in the three windows may use.
        static let sizes: Set<CGFloat> = [11, 12, 13, 15]
        /// 12pt is only for the two exceptions above.
        static let exceptionSize: CGFloat = 12
    }

    // MARK: Space and shape

    /// The 4pt grid.
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
        /// Window content inset.
        static let window: CGFloat = 20
        /// Minimum height of a settings row.
        static let rowHeight: CGFloat = 44
    }

    enum Radius {
        /// Grouped settings containers.
        static let group: CGFloat = 10
        /// Library tiles and their selection.
        static let tile: CGFloat = 12
        /// Sidebar items and small filled controls.
        static let control: CGFloat = 7
    }

    // MARK: Colour roles (text)

    enum Role {
        /// 執行中, 就緒.
        static let ready = dynamic(light: 0x137336, dark: 0x4CD47E)
        /// 沒有回應, 待套用, needs attention. Pair it with ▲ where it stands alone.
        static let warning = dynamic(light: 0xA84A00, dark: 0xFFA54F)
        /// 強制結束, 刪除, failures.
        static let danger = dynamic(light: 0xC4271B, dark: 0xFF8277)
        /// Informational badges such as 獨立設定.
        static let info = dynamic(light: 0x0058B8, dark: 0x6CB2FF)

        static let all: [(name: String, color: NSColor)] = [
            ("ready", ready), ("warning", warning), ("danger", danger), ("info", info),
        ]

        /// Backgrounds role text must reach 4.5:1 against: the window, a
        /// grouped row and a selection bar in each appearance.
        static let lightBackgrounds: [UInt32] = [0xFFFFFF, 0xF6F6F6, 0xECECEC]
        static let darkBackgrounds: [UInt32] = [0x1E1E1E, 0x2D2D2D, 0x3D3D3D]

        private static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
            NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? rgb(dark) : rgb(light)
            }
        }

        static func rgb(_ hex: UInt32) -> NSColor {
            NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }

        /// WCAG 2.1 contrast ratio between two opaque colours.
        static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
            func luminance(_ color: NSColor) -> CGFloat {
                guard let c = color.usingColorSpace(.sRGB) else { return 0 }
                func channel(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
                return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
            }
            let (x, y) = (luminance(a), luminance(b))
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }
    }

    // MARK: Motion

    enum Motion {
        static let hover: TimeInterval = 0.12
        static let selection: TimeInterval = 0.18
        static let press: TimeInterval = 0.22

        /// Tests set this to pin Reduce Motion on or off.
        static var reduceMotionOverride: Bool?
        static var isReduced: Bool {
            reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }

        /// Set `alphaValue` at once, then fade the paint toward it unless
        /// Reduce Motion is on. Returns whether an animation was added.
        @discardableResult
        static func fade(_ view: NSView, to alpha: CGFloat, duration: TimeInterval = hover) -> Bool {
            let from = view.alphaValue
            view.alphaValue = alpha
            guard !isReduced, from != alpha, view.window != nil, let layer = view.layer else { return false }
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = Float(from)
            animation.toValue = Float(alpha)
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: "cyder.fade")
            return true
        }

        /// Grow a view's shadow in from nothing (the selected tile's glow).
        @discardableResult
        static func revealShadow(of view: NSView, duration: TimeInterval = selection) -> Bool {
            guard !isReduced, view.shadow != nil, view.window != nil, let layer = view.layer else { return false }
            let opacity = CABasicAnimation(keyPath: "shadowOpacity")
            opacity.fromValue = 0
            let radius = CABasicAnimation(keyPath: "shadowRadius")
            radius.fromValue = 0
            let group = CAAnimationGroup()
            group.animations = [opacity, radius]
            group.duration = duration
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(group, forKey: "cyder.reveal-shadow")
            return true
        }

        /// A small press: 0.96 → 1 about the view's centre.
        @discardableResult
        static func bounce(_ view: NSView, duration: TimeInterval = press) -> Bool {
            guard !isReduced, view.window != nil, let layer = view.layer else { return false }
            let center = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
            func scaled(_ s: CGFloat) -> CATransform3D {
                var t = CATransform3DMakeTranslation(center.x, center.y, 0)
                t = CATransform3DScale(t, s, s, 1)
                return CATransform3DTranslate(t, -center.x, -center.y, 0)
            }
            let animation = CAKeyframeAnimation(keyPath: "transform")
            animation.values = [scaled(1), scaled(0.96), scaled(1)].map { NSValue(caTransform3D: $0) }
            animation.keyTimes = [0, 0.35, 1]
            animation.duration = duration
            animation.timingFunctions = [
                CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut),
            ]
            layer.add(animation, forKey: "cyder.bounce")
            return true
        }
    }
}
