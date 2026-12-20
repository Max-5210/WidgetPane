import SwiftUI
import AppKit
import Combine

// MARK: - Global Liquid Glass Theme Mode

enum GlassThemeMode: String, CaseIterable, Identifiable, Sendable {
    case frameless
    case liquidClear
    case liquidDark
    case liquidTinted
    case white
    case dark
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .frameless: return "Clear"
        case .liquidClear: return "Liquid Clear"
        case .liquidDark: return "Liquid Dark"
        case .liquidTinted: return "Liquid Tinted"
        case .white: return "White"
        case .dark: return "Dark"
        case .custom: return "Custom"
        }
    }

    var iconName: String {
        switch self {
        case .frameless: return "rectangle.dashed"
        case .liquidClear: return "sparkles"
        case .liquidDark: return "moon.stars.fill"
        case .liquidTinted: return "drop.fill"
        case .white: return "sun.max.fill"
        case .dark: return "moon.fill"
        case .custom: return "paintpalette.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .frameless: return "No box at all: only text and controls float over your wallpaper."
        case .liquidClear: return "Crystal-clear Liquid Glass that refracts the wallpaper."
        case .liquidDark: return "Smoky dark Liquid Glass with maximum contrast."
        case .liquidTinted: return "Liquid Glass richly tinted with your accent color."
        case .white: return "Crisp solid white surface with dark text."
        case .dark: return "Crisp solid dark surface with white text."
        case .custom: return "Solid surface filled with your accent color."
        }
    }
}

// MARK: - Shared Reactive Theme Store

@MainActor
final class GlassThemeStore: ObservableObject {
    static let shared = GlassThemeStore()

    private enum Keys {
        static let mode = "glass.theme.mode"
        static let accentHex = "glass.theme.accentHex"
        static let cornerRadius = "glass.theme.cornerRadius"
        static let tintStrength = "glass.theme.tintStrength"
        static let glassBlurAmount = "glass.theme.glassBlurAmount"
        static let blurZeroMigrated = "glass.theme.blurZeroMigratedV3"
    }

    private let defaults: UserDefaults

    @Published var mode: GlassThemeMode {
        didSet {
            defaults.set(mode.rawValue, forKey: Keys.mode)
            DiagnosticsLogger.shared.log("GLASS", "mode=\(mode.rawValue) blur=\(String(format: "%.2f", glassBlurAmount)) tint=\(String(format: "%.2f", tintStrength)) accent=\(accentHex)")
        }
    }

    @Published var accentHex: String {
        didSet {
            defaults.set(accentHex, forKey: Keys.accentHex)
            DiagnosticsLogger.shared.log("GLASS", "accentHex=\(accentHex)")
        }
    }

    @Published var cornerRadius: Double {
        didSet {
            defaults.set(cornerRadius, forKey: Keys.cornerRadius)
        }
    }

    @Published var tintStrength: Double {
        didSet {
            let c = max(0.0, min(1.0, tintStrength))
            if c != tintStrength { tintStrength = c; return }
            defaults.set(tintStrength, forKey: Keys.tintStrength)
            DiagnosticsLogger.shared.log("GLASS", "tintStrength=\(String(format: "%.2f", tintStrength))")
        }
    }

    @Published var glassBlurAmount: Double = 0.0 {
        didSet {
            let c = max(0, min(1, glassBlurAmount))
            if c != glassBlurAmount { glassBlurAmount = c; return }
            defaults.set(glassBlurAmount, forKey: Keys.glassBlurAmount)
            DiagnosticsLogger.shared.log("GLASS", "glassBlurAmount=\(String(format: "%.2f", glassBlurAmount))")
        }
    }

    /// Changes whenever any visual theme input changes; used to force glass re-render.
    var surfaceRevision: String {
        "\(mode.rawValue)|\(accentHex)|\(tintStrength)|\(glassBlurAmount)|\(cornerRadius)"
    }

    var primaryTextColor: Color { adaptiveForegroundColor }
    var secondaryTextColor: Color { adaptiveSecondaryColor }
    var preferredColorScheme: ColorScheme { usesLightSurface() ? .light : .dark }

    static let presetAccentHexes: [(name: String, hex: String)] = [
        ("Electric Blue", "#0A84FF"),
        ("Prism Violet", "#8B5CF6"),
        ("Cyan Frost", "#38BDF8"),
        ("Emerald", "#34D399"),
        ("Coral Rose", "#FB7185"),
        ("Solar Amber", "#FBBF24"),
        ("Platinum", "#E2E8F0")
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let legacy = ["clear": "liquidClear", "tinted": "liquidTinted"]
        if let raw = defaults.string(forKey: Keys.mode),
           let parsed = GlassThemeMode(rawValue: legacy[raw] ?? raw) {
            self.mode = parsed
        } else {
            self.mode = .liquidClear
        }

        self.accentHex = defaults.string(forKey: Keys.accentHex) ?? "#8B5CF6"

        if defaults.object(forKey: Keys.tintStrength) != nil {
            self.tintStrength = max(0.0, min(1.0, defaults.double(forKey: Keys.tintStrength)))
        } else {
            self.tintStrength = 0.45
        }

        if !defaults.bool(forKey: Keys.blurZeroMigrated) {
            self.glassBlurAmount = 0.0
            defaults.set(0.0, forKey: Keys.glassBlurAmount)
            defaults.set(true, forKey: Keys.blurZeroMigrated)
        } else if defaults.object(forKey: Keys.glassBlurAmount) != nil {
            self.glassBlurAmount = max(0, min(1, defaults.double(forKey: Keys.glassBlurAmount)))
        } else {
            self.glassBlurAmount = 0.0
        }

        if defaults.object(forKey: Keys.cornerRadius) != nil {
            self.cornerRadius = max(12, min(36, defaults.double(forKey: Keys.cornerRadius)))
        } else {
            self.cornerRadius = 22
        }
    }

    var accentColor: Color {
        Color.fromHexString(accentHex) ?? Color(red: 0.55, green: 0.36, blue: 0.96)
    }

    func setAccentColor(_ color: Color) {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.systemPurple
        let r = Int(round(nsColor.redComponent * 255))
        let g = Int(round(nsColor.greenComponent * 255))
        let b = Int(round(nsColor.blueComponent * 255))
        accentHex = String(format: "#%02X%02X%02X", r, g, b)
    }

    // MARK: - Unified Surface Palette

    var accentIsLight: Bool {
        let ns = NSColor(accentColor).usingColorSpace(.sRGB) ?? .systemPurple
        let lum = 0.2126 * ns.redComponent + 0.7152 * ns.greenComponent + 0.0722 * ns.blueComponent
        return lum > 0.6
    }

    /// Perceived luminance (0...1) of the active solid/glass backdrop.
    var backgroundLuminance: Double {
        switch mode {
        case .white: return 1.0
        case .dark, .liquidDark, .liquidClear, .frameless: return 0.0
        case .liquidTinted:
            return 0.0
        case .custom:
            let ns = NSColor(accentColor).usingColorSpace(.sRGB) ?? .systemPurple
            return 0.299 * ns.redComponent + 0.587 * ns.greenComponent + 0.114 * ns.blueComponent
        }
    }
    var adaptiveForegroundColor: Color {
        switch mode {
        case .white: return Color(red: 0.07, green: 0.09, blue: 0.16)
        case .custom:
            return backgroundLuminance > 0.55 ? Color(red: 0.06, green: 0.08, blue: 0.18) : Color(red: 1.0, green: 0.99, blue: 0.96)
        default: return .white
        }
    }
    var adaptiveSecondaryColor: Color { adaptiveForegroundColor.opacity(0.68) }

    func usesLightSurface(for modeOverride: GlassThemeMode? = nil) -> Bool {
        switch modeOverride ?? mode {
        case .white: return true
        case .custom: return backgroundLuminance > 0.55
        default: return false
        }
    }

    func foreground(for modeOverride: GlassThemeMode? = nil) -> Color {
        switch modeOverride ?? mode {
        case .white:
            return Color(red: 0.07, green: 0.09, blue: 0.16)
        case .custom:
            let ns = NSColor(accentColor).usingColorSpace(.sRGB) ?? .systemPurple
            let lum = 0.299 * ns.redComponent + 0.587 * ns.greenComponent + 0.114 * ns.blueComponent
            return lum > 0.55 ? Color(red: 0.06, green: 0.08, blue: 0.18) : Color(red: 1.0, green: 0.99, blue: 0.96)
        default:
            return .white
        }
    }

    func secondaryForeground(for modeOverride: GlassThemeMode? = nil) -> Color {
        foreground(for: modeOverride).opacity(0.68)
    }

    func solidFill(for modeOverride: GlassThemeMode? = nil) -> Color? {
        switch modeOverride ?? mode {
        case .white: return .white
        case .dark: return Color(red: 0.09, green: 0.09, blue: 0.11)
        case .custom: return accentColor
        default: return nil
        }
    }

    func rimGradient(for modeOverride: GlassThemeMode? = nil) -> LinearGradient {
        let a = (modeOverride ?? mode) == .liquidTinted ? accentColor.opacity(0.5) : Color.white.opacity(0.2)
        return LinearGradient(
            stops: [
                .init(color: .white.opacity(0.5), location: 0.0),
                .init(color: a, location: 0.5),
                .init(color: .white.opacity(0.28), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func shadowOpacity(for modeOverride: GlassThemeMode? = nil) -> Double {
        switch modeOverride ?? mode {
        case .frameless: return 0
        case .liquidClear: return 0.18
        case .white: return 0.15
        default: return 0.34
        }
    }

    var primaryText: Color { foreground() }
    var secondaryText: Color { foreground().opacity(0.78) }
    var tertiaryText: Color { foreground().opacity(0.58) }

    func effectiveCornerRadius(override: CGFloat? = nil) -> CGFloat {
        if let override, override > 0 {
            return CGFloat(cornerRadius)
        }
        return CGFloat(cornerRadius)
    }
}

// MARK: - Adaptive Foreground Environment Keys

private struct GlassAdaptiveForegroundKey: EnvironmentKey {
    static let defaultValue: Color = .white
}

private struct GlassAdaptiveSecondaryKey: EnvironmentKey {
    static let defaultValue: Color = Color.white.opacity(0.68)
}

extension EnvironmentValues {
    var glassAdaptiveForeground: Color {
        get { self[GlassAdaptiveForegroundKey.self] }
        set { self[GlassAdaptiveForegroundKey.self] = newValue }
    }

    var glassAdaptiveSecondary: Color {
        get { self[GlassAdaptiveSecondaryKey.self] }
        set { self[GlassAdaptiveSecondaryKey.self] = newValue }
    }
}

// MARK: - Universal Liquid Glass Surface View

struct UniversalGlassSurface<S: InsettableShape>: View {
    @ObservedObject private var theme = GlassThemeStore.shared
    let shape: S
    var modeOverride: GlassThemeMode? = nil
    var showShadow: Bool = true
    var cornerHighlight: Bool = true

    var body: some View {
        let activeMode = modeOverride ?? theme.mode
        let fg = theme.foreground(for: activeMode)
        let sec = theme.secondaryForeground(for: activeMode)
        surface(activeMode)
            .id(theme.surfaceRevision + "|" + activeMode.rawValue)
            .foregroundStyle(fg)
            .tint(fg)
            .environment(\.controlActiveState, .key)
            .environment(\.appearsActive, true)
            .environment(\.glassAdaptiveForeground, fg)
            .environment(\.glassAdaptiveSecondary, sec)
    }

    @ViewBuilder
    private func surface(_ activeMode: GlassThemeMode) -> some View {
        switch activeMode {
        case .frameless:
            Color.clear
        case .white:
            shape.fill(Color.white)
        case .dark:
            shape.fill(Color(red: 0.08, green: 0.08, blue: 0.10))
        case .custom:
            shape.fill(theme.accentColor)
        case .liquidClear, .liquidDark, .liquidTinted:
            if #available(macOS 26.0, *) {
                OfficialLiquidGlass(shape: shape, mode: activeMode)
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
    }
}

@available(macOS 26.0, *)
private struct OfficialLiquidGlass<S: InsettableShape>: View {
    @ObservedObject private var theme = GlassThemeStore.shared
    let shape: S
    let mode: GlassThemeMode

    var body: some View {
        let blur = max(0, min(1, theme.glassBlurAmount))
        let tintColor: Color? = {
            switch mode {
            case .liquidClear:
                return nil
            case .liquidDark:
                guard theme.tintStrength > 0.001 else { return nil }
                return Color.black.opacity(theme.tintStrength * 0.88)
            case .liquidTinted:
                guard theme.tintStrength > 0.001 else { return nil }
                return theme.accentColor.opacity(theme.tintStrength * 0.88)
            default:
                return nil
            }
        }()

        Group {
            if blur <= 0.01 {
                // Single-layer native Liquid Glass — zero .regular frosting overlay
                Color.clear
                    .glassEffect(clearGlass(tintColor), in: shape)
            } else if blur >= 0.99 {
                Color.clear
                    .glassEffect(regularGlass(tintColor), in: shape)
            } else {
                ZStack {
                    Color.clear
                        .glassEffect(clearGlass(tintColor), in: shape)
                        .opacity(1.0 - blur)
                    Color.clear
                        .glassEffect(regularGlass(tintColor), in: shape)
                        .opacity(blur)
                }
            }
        }
        .environment(\.controlActiveState, .key)
        .environment(\.appearsActive, true)
        .environment(\.colorScheme, mode == .liquidDark ? .dark : theme.preferredColorScheme)
    }

    private func clearGlass(_ tint: Color?) -> Glass {
        if let tint { return Glass.clear.tint(tint).interactive() }
        return Glass.clear.interactive()
    }

    private func regularGlass(_ tint: Color?) -> Glass {
        if let tint { return Glass.regular.tint(tint).interactive() }
        return Glass.regular.interactive()
    }
}

// MARK: - Hex Color Helper

extension Color {
    static func fromHexString(_ hex: String) -> Color? {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
