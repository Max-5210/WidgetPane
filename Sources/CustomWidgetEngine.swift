import Foundation
import SwiftUI
import AppKit
import Combine
import Darwin
import IOKit
import IOKit.ps
import IOKit.graphics
import CoreAudio
import AudioToolbox

// MARK: - Detailed JSON Validation Formatter (Line/Column + Coding Path)

enum JSONValidationFormatter {
    static func validate(_ text: String) -> (definition: CustomWidgetDefinition?, error: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, nil)
        }
        guard let data = text.data(using: .utf8) else {
            return (nil, "Invalid UTF-8 text encoding.")
        }

        // Step 1: Check raw JSON syntax with JSONSerialization to capture exact line & column
        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch let nsErr as NSError {
            let debug = (nsErr.userInfo["NSDebugDescription"] as? String) ?? nsErr.localizedDescription
            if let charIndex = nsErr.userInfo["NSJSONSerializationErrorIndex"] as? Int {
                let loc = lineAndColumn(in: text, byteOrCharOffset: charIndex)
                return (nil, "Syntax error at Line \(loc.line), Col \(loc.column): \(debug)")
            }
            return (nil, "JSON syntax error: \(debug)")
        }

        // Step 2: Decode against CustomWidgetDefinition schema for exact failing key path
        do {
            let decoded = try JSONDecoder().decode(CustomWidgetDefinition.self, from: data)
            if decoded.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (nil, "id: must be a non-empty string.")
            }
            if decoded.size.width < 40 || decoded.size.height < 0 {
                return (nil, "size: width must be >= 40 and height >= 0.")
            }
            return (decoded, nil)
        } catch let err as DecodingError {
            return (nil, formatDecodingError(err))
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    private static func lineAndColumn(in text: String, byteOrCharOffset: Int) -> (line: Int, column: Int) {
        let utf8 = Array(text.utf8)
        let clamped = max(0, min(byteOrCharOffset, utf8.count))
        var line = 1
        var col = 1
        for i in 0..<clamped {
            if utf8[i] == 0x0A { // '\n'
                line += 1
                col = 1
            } else {
                col += 1
            }
        }
        return (line, col)
    }

    private static func codingPathString(_ path: [CodingKey]) -> String {
        guard !path.isEmpty else { return "root" }
        var out = ""
        for key in path {
            if let idx = key.intValue {
                out += "[\(idx)]"
            } else {
                out += out.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return out
    }

    private static func friendlyType(_ type: Any.Type) -> String {
        switch type {
        case is String.Type: return "String"
        case is Double.Type, is Float.Type: return "Number"
        case is Int.Type: return "Integer"
        case is Bool.Type: return "Boolean (true/false)"
        case is PaddingValue.Type: return "Number or PaddingObject ({top,leading,bottom,trailing})"
        case is WidgetDimensions.Type: return "SizeObject ({width, height})"
        case is WidgetNode.Type: return "WidgetNode Object"
        case is [WidgetNode].Type: return "Array of WidgetNode"
        case is [Double].Type: return "Array of Numbers"
        default: return String(describing: type)
        }
    }

    private static func formatDecodingError(_ error: DecodingError) -> String {
        switch error {
        case .typeMismatch(let expected, let ctx):
            let path = codingPathString(ctx.codingPath)
            return "\(path): expected \(friendlyType(expected))"
        case .keyNotFound(let key, let ctx):
            let path = codingPathString(ctx.codingPath + [key])
            return "\(path): missing required key '\(key.stringValue)'"
        case .valueNotFound(let expected, let ctx):
            let path = codingPathString(ctx.codingPath)
            return "\(path): expected non-null \(friendlyType(expected))"
        case .dataCorrupted(let ctx):
            let path = codingPathString(ctx.codingPath)
            return "\(path): \(ctx.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}

// MARK: - Declarative Custom Widget Schema v2

struct CustomWidgetDefinition: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var category: String?
    var size: WidgetDimensions
    /// When true, height dynamically expands/shrinks to fit content (ideal for feeds, notes, charts).
    var autoSize: Bool?
    var updateInterval: Double?
    var glass: GlassStyle?
    var initialState: [String: String]?
    var root: WidgetNode

    var effectiveUpdateInterval: Double {
        updateInterval ?? 1.0
    }

    var isAutoSized: Bool {
        autoSize == true || size.height <= 0
    }

    /// Custom JSON widgets strictly honor the exact width and height declared in their JSON.
    func normalizedToGrid() -> CustomWidgetDefinition {
        self
    }

    var effectiveGlass: GlassStyle {
        glass ?? GlassStyle()
    }
}

struct WidgetDimensions: Codable, Equatable, Sendable {
    var width: Double
    var height: Double
}

struct GlassStyle: Codable, Equatable, Sendable {
    var tint: String?
    var opacity: Double?
    var cornerRadius: Double?
    var interactive: Bool?

    var effectiveTint: String { tint ?? "#0D0D14" }
    var effectiveOpacity: Double { max(0.0, min(1.0, opacity ?? 0.42)) }
    var effectiveCornerRadius: CGFloat { CGFloat(max(0, cornerRadius ?? 24)) }
    var isInteractive: Bool { interactive ?? true }
}

struct PaddingValue: Codable, Equatable, Sendable {
    var top: Double
    var leading: Double
    var bottom: Double
    var trailing: Double

    init(all: Double) {
        self.top = all
        self.leading = all
        self.bottom = all
        self.trailing = all
    }

    init(top: Double, leading: Double, bottom: Double, trailing: Double) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let value = try? single.decode(Double.self) {
            self.init(all: value)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let h = try container.decodeIfPresent(Double.self, forKey: .horizontal) ?? 0
        let v = try container.decodeIfPresent(Double.self, forKey: .vertical) ?? 0
        let t = try container.decodeIfPresent(Double.self, forKey: .top) ?? v
        let b = try container.decodeIfPresent(Double.self, forKey: .bottom) ?? v
        let l = try container.decodeIfPresent(Double.self, forKey: .leading) ?? h
        let r = try container.decodeIfPresent(Double.self, forKey: .trailing) ?? h
        self.init(top: t, leading: l, bottom: b, trailing: r)
    }

    func encode(to encoder: Encoder) throws {
        if top == leading && leading == bottom && bottom == trailing {
            var single = encoder.singleValueContainer()
            try single.encode(top)
        } else {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(top, forKey: .top)
            try container.encode(leading, forKey: .leading)
            try container.encode(bottom, forKey: .bottom)
            try container.encode(trailing, forKey: .trailing)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case top, leading, bottom, trailing, horizontal, vertical
    }

    var edgeInsets: EdgeInsets {
        EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing)
    }
}

struct WidgetNode: Codable, Equatable, Sendable {
    var type: String

    // Containers
    var spacing: Double?
    var alignment: String?
    var children: [WidgetNode]?

    // Content (text / icon / image / bar / ring / visualizer / lyrics / scrubber / input / button)
    var value: String?
    var text: String?
    var label: String?
    var name: String?
    var symbol: String?
    var source: String?
    var placeholder: String?
    var stateKey: String?

    // Lyrics, visualizer & graph options
    var fontSize: Double?
    var boldness: String?
    var showNext: Bool?
    var showTimes: Bool?
    var tapToSeek: Bool?
    var barCount: Int?
    var lineSpacing: Double?
    var visibleLines: Int?
    var style: String?
    var data: [Double]?
    var showMinMax: Bool?
    var unit: String?
    var unitPosition: String?
    var minValue: Double?
    var maxValue: Double?
    var multiline: Bool?

    // Styling
    var size: Double?
    var weight: String?
    var color: String?
    var trackColor: String?
    var opacity: Double?
    var marquee: Bool?
    var monospaced: Bool?
    var lineLimit: Int?
    var lineWidth: Double?
    var thickness: Double?
    var contentMode: String?
    var minLength: Double?

    // Common layout & decoration
    var padding: PaddingValue?
    var width: Double?
    var height: Double?
    var maxWidth: String?
    var maxHeight: String?
    var background: String?
    var backgroundOpacity: Double?
    var cornerRadius: Double?
    var borderColor: String?
    var borderWidth: Double?

    // Interaction
    var onTap: String?
    var onSubmit: String?

    var numericValue: Double? {
        guard let value else { return nil }
        return Double(value)
    }

    private enum CodingKeys: String, CodingKey {
        case type, spacing, alignment, children
        case value, text, label, name, symbol, source, placeholder, stateKey
        case fontSize, boldness, showNext, showTimes, tapToSeek, barCount, lineSpacing, visibleLines
        case style, data, showMinMax, unit, unitPosition, minValue, maxValue, multiline
        case size, weight, color, trackColor, opacity, marquee, monospaced
        case lineLimit, lineWidth, thickness, contentMode, minLength
        case padding, width, height, maxWidth, maxHeight
        case background, backgroundOpacity, cornerRadius
        case borderColor, borderWidth, onTap, onSubmit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.type = try c.decode(String.self, forKey: .type).lowercased()
        self.spacing = try c.decodeIfPresent(Double.self, forKey: .spacing)
        self.alignment = try c.decodeIfPresent(String.self, forKey: .alignment)
        self.children = try c.decodeIfPresent([WidgetNode].self, forKey: .children)

        if let strVal = try? c.decodeIfPresent(String.self, forKey: .value) {
            self.value = strVal
        } else if let numVal = try? c.decodeIfPresent(Double.self, forKey: .value) {
            self.value = String(numVal)
        } else if let boolVal = try? c.decodeIfPresent(Bool.self, forKey: .value) {
            self.value = boolVal ? "true" : "false"
        } else {
            self.value = nil
        }

        self.text = try c.decodeIfPresent(String.self, forKey: .text)
        self.label = try c.decodeIfPresent(String.self, forKey: .label)
        self.name = try c.decodeIfPresent(String.self, forKey: .name)
        self.symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        self.source = try c.decodeIfPresent(String.self, forKey: .source)
        self.placeholder = try c.decodeIfPresent(String.self, forKey: .placeholder)
        self.stateKey = try c.decodeIfPresent(String.self, forKey: .stateKey)

        self.fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize)
        self.boldness = try c.decodeIfPresent(String.self, forKey: .boldness)
        self.showNext = try c.decodeIfPresent(Bool.self, forKey: .showNext)
        self.showTimes = try c.decodeIfPresent(Bool.self, forKey: .showTimes)
        self.tapToSeek = try c.decodeIfPresent(Bool.self, forKey: .tapToSeek)
        self.barCount = try c.decodeIfPresent(Int.self, forKey: .barCount)
        self.lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing)
        self.visibleLines = try c.decodeIfPresent(Int.self, forKey: .visibleLines)
        self.style = try c.decodeIfPresent(String.self, forKey: .style)
        self.data = try c.decodeIfPresent([Double].self, forKey: .data)
        self.showMinMax = try c.decodeIfPresent(Bool.self, forKey: .showMinMax)
        self.unit = try c.decodeIfPresent(String.self, forKey: .unit)
        self.unitPosition = try c.decodeIfPresent(String.self, forKey: .unitPosition)
        self.minValue = try c.decodeIfPresent(Double.self, forKey: .minValue)
        self.maxValue = try c.decodeIfPresent(Double.self, forKey: .maxValue)
        self.multiline = try c.decodeIfPresent(Bool.self, forKey: .multiline)

        self.size = try c.decodeIfPresent(Double.self, forKey: .size)
        self.weight = try c.decodeIfPresent(String.self, forKey: .weight)
        self.color = try c.decodeIfPresent(String.self, forKey: .color)
        self.trackColor = try c.decodeIfPresent(String.self, forKey: .trackColor)
        self.opacity = try c.decodeIfPresent(Double.self, forKey: .opacity)
        self.marquee = try c.decodeIfPresent(Bool.self, forKey: .marquee)
        self.monospaced = try c.decodeIfPresent(Bool.self, forKey: .monospaced)
        self.lineLimit = try c.decodeIfPresent(Int.self, forKey: .lineLimit)
        self.lineWidth = try c.decodeIfPresent(Double.self, forKey: .lineWidth)
        self.thickness = try c.decodeIfPresent(Double.self, forKey: .thickness)
        self.contentMode = try c.decodeIfPresent(String.self, forKey: .contentMode)
        self.minLength = try c.decodeIfPresent(Double.self, forKey: .minLength)
        self.padding = try c.decodeIfPresent(PaddingValue.self, forKey: .padding)
        self.width = try c.decodeIfPresent(Double.self, forKey: .width)
        self.height = try c.decodeIfPresent(Double.self, forKey: .height)
        self.maxWidth = try c.decodeIfPresent(String.self, forKey: .maxWidth)
        self.maxHeight = try c.decodeIfPresent(String.self, forKey: .maxHeight)
        self.background = try c.decodeIfPresent(String.self, forKey: .background)
        self.backgroundOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundOpacity)
        self.cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius)
        self.borderColor = try c.decodeIfPresent(String.self, forKey: .borderColor)
        self.borderWidth = try c.decodeIfPresent(Double.self, forKey: .borderWidth)
        self.onTap = try c.decodeIfPresent(String.self, forKey: .onTap)
        self.onSubmit = try c.decodeIfPresent(String.self, forKey: .onSubmit)
    }
}

// MARK: - Color & Alignment Helpers

extension Color {
    static func fromToken(_ raw: String?, fallback: Color? = nil) -> Color {
        let adaptive = MainActor.assumeIsolated { GlassThemeStore.shared.adaptiveForegroundColor }
        let lightSurface = MainActor.assumeIsolated { GlassThemeStore.shared.usesLightSurface() }
        let fallback = fallback ?? adaptive
        guard let raw else { return fallback }
        let resolved = resolveBase(raw, fallback: fallback)
        // On White / bright Custom surfaces, near-white tokens become the adaptive dark foreground.
        if lightSurface, let ns = NSColor(resolved).usingColorSpace(.sRGB), ns.alphaComponent > 0.05,
           (0.299 * ns.redComponent + 0.587 * ns.greenComponent + 0.114 * ns.blueComponent) > 0.82 {
            return adaptive.opacity(Double(ns.alphaComponent))
        }
        return resolved
    }

    private static func resolveBase(_ raw: String, fallback: Color) -> Color {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "white": return .white
        case "black": return .black
        case "clear": return .clear
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "mint": return .mint
        case "teal": return .teal
        case "cyan": return .cyan
        case "blue": return .blue
        case "indigo": return .indigo
        case "purple": return .purple
        case "pink": return .pink
        case "gray", "grey": return .gray
        default:
            return parseHex(trimmed) ?? fallback
        }
    }

    private static func parseHex(_ raw: String) -> Color? {
        let hex = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard let value = UInt64(hex, radix: 16) else { return nil }
        switch hex.count {
        case 3:
            let r = Double((value >> 8) & 0xF) / 15.0
            let g = Double((value >> 4) & 0xF) / 15.0
            let b = Double(value & 0xF) / 15.0
            return Color(red: r, green: g, blue: b)
        case 6:
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            return Color(red: r, green: g, blue: b)
        case 8:
            let a = Double((value >> 24) & 0xFF) / 255.0
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            return Color(red: r, green: g, blue: b, opacity: a)
        default:
            return nil
        }
    }
}

private func parseFontWeight(_ raw: String?) -> Font.Weight {
    switch (raw ?? "regular").lowercased() {
    case "ultralight", "ultra_light": return .ultraLight
    case "thin": return .thin
    case "light": return .light
    case "medium": return .medium
    case "semibold", "semi_bold": return .semibold
    case "bold": return .bold
    case "heavy": return .heavy
    case "black": return .black
    default: return .regular
    }
}

private func parseHorizontalAlignment(_ raw: String?) -> HorizontalAlignment {
    switch (raw ?? "center").lowercased() {
    case "leading", "left": return .leading
    case "trailing", "right": return .trailing
    default: return .center
    }
}

private func parseVerticalAlignment(_ raw: String?) -> VerticalAlignment {
    switch (raw ?? "center").lowercased() {
    case "top": return .top
    case "bottom": return .bottom
    default: return .center
    }
}

private func parseZAlignment(_ raw: String?) -> Alignment {
    switch (raw ?? "center").lowercased() {
    case "top": return .top
    case "bottom": return .bottom
    case "leading", "left": return .leading
    case "trailing", "right": return .trailing
    case "topleading": return .topLeading
    case "toptrailing": return .topTrailing
    case "bottomleading": return .bottomLeading
    case "bottomtrailing": return .bottomTrailing
    default: return .center
    }
}

private func parseTextAlignment(_ raw: String?) -> TextAlignment {
    switch (raw ?? "leading").lowercased() {
    case "center": return .center
    case "trailing", "right": return .trailing
    default: return .leading
    }
}

// MARK: - Safe Recursive-Descent Math Evaluator (for Desktop Calculators)

enum SafeMathEvaluator {
    static func evaluate(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return "0" }
        var parser = Parser(input: Array(cleaned))
        guard let result = parser.parseExpression(), parser.isAtEnd, result.isFinite else {
            return "Err"
        }
        if abs(result.rounded() - result) < 1e-9 && abs(result) < 1e12 {
            return String(format: "%.0f", result.rounded())
        }
        let formatted = String(format: "%.6f", result)
        return formatted
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }

    private struct Parser {
        let input: [Character]
        var index: Int = 0

        var isAtEnd: Bool { index >= input.count }
        var current: Character? { isAtEnd ? nil : input[index] }

        mutating func parseExpression() -> Double? {
            guard var lhs = parseTerm() else { return nil }
            while let ch = current, ch == "+" || ch == "-" {
                index += 1
                guard let rhs = parseTerm() else { return nil }
                lhs = (ch == "+") ? (lhs + rhs) : (lhs - rhs)
            }
            return lhs
        }

        mutating func parseTerm() -> Double? {
            guard var lhs = parseFactor() else { return nil }
            while let ch = current, ch == "*" || ch == "/" || ch == "%" {
                index += 1
                guard let rhs = parseFactor() else { return nil }
                if ch == "*" {
                    lhs *= rhs
                } else if ch == "/" {
                    guard abs(rhs) > 1e-12 else { return nil }
                    lhs /= rhs
                } else {
                    guard abs(rhs) > 1e-12 else { return nil }
                    lhs = lhs.truncatingRemainder(dividingBy: rhs)
                }
            }
            return lhs
        }

        mutating func parseFactor() -> Double? {
            if let ch = current, ch == "+" {
                index += 1
                return parseFactor()
            }
            if let ch = current, ch == "-" {
                index += 1
                return parseFactor().map { -$0 }
            }
            if let ch = current, ch == "(" {
                index += 1
                guard let inner = parseExpression(), current == ")" else { return nil }
                index += 1
                return inner
            }
            var numStr = ""
            var sawDot = false
            while let ch = current, ch.isNumber || (ch == "." && !sawDot) {
                if ch == "." { sawDot = true }
                numStr.append(ch)
                index += 1
            }
            guard !numStr.isEmpty else { return nil }
            return Double(numStr)
        }
    }
}

// MARK: - Live Per-Widget State Store

@MainActor
final class WidgetLocalStateStore: ObservableObject {
    @Published private(set) var values: [String: String] = [:]
    private let defaultsKey: String
    private let defaults: UserDefaults

    init(widgetID: String, initial: [String: String]? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.defaultsKey = "customWidgetState.\(widgetID)"
        if let saved = defaults.dictionary(forKey: defaultsKey) as? [String: String] {
            self.values = saved
        }
        if let initial {
            for (k, v) in initial where self.values[k] == nil {
                self.values[k] = v
            }
        }
    }

    func get(_ key: String) -> String? {
        values[key]
    }

    func set(_ key: String, value: String) {
        values[key] = value
        persist()
    }

    func toggle(_ key: String) {
        let cur = (values[key] ?? "0").lowercased()
        let next = (cur == "1" || cur == "true" || cur == "yes") ? "0" : "1"
        values[key] = next
        persist()
    }

    func append(_ key: String, text: String) {
        let cur = values[key] ?? ""
        if cur == "0" || cur == "Err" {
            values[key] = text
        } else {
            values[key] = cur + text
        }
        persist()
    }

    func backspace(_ key: String) {
        var cur = values[key] ?? ""
        if !cur.isEmpty { cur.removeLast() }
        values[key] = cur.isEmpty ? "0" : cur
        persist()
    }

    func clear(_ key: String) {
        values[key] = ""
        persist()
    }

    func evaluateMath(_ key: String) {
        let expr = values[key] ?? "0"
        values[key] = SafeMathEvaluator.evaluate(expr)
        persist()
    }

    private func persist() {
        defaults.set(values, forKey: defaultsKey)
    }
}

// MARK: - Live macOS System Metrics Service (Event-Driven Power + Full System Telemetry)

private func widgetPanePowerSourceCallback(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let service = Unmanaged<SystemMetricsService>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in
        service.handlePowerSourceNotification()
    }
}

@MainActor
final class SystemMetricsService: ObservableObject {
    @Published private(set) var cpuUsage: Double = 0.0
    @Published private(set) var cpuTemperatureText: String = "Nominal"
    @Published private(set) var gpuUsage: Double = 0.0
    @Published private(set) var gpuName: String = "Apple GPU"
    @Published private(set) var ramUsage: Double = 0.0
    @Published private(set) var ramUsedGB: Double = 0.0
    @Published private(set) var ramTotalGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0

    // Deep Battery Telemetry (event-driven via IOPSNotificationCreateRunLoopSource)
    @Published private(set) var batteryLevel: Double = 1.0
    @Published private(set) var hasBattery: Bool = false
    @Published private(set) var batteryIsCharging: Bool = false
    @Published private(set) var batteryExternalConnected: Bool = false
    @Published private(set) var batteryState: String = "Plugged In"
    @Published private(set) var batteryTimeRemaining: String = "Full"
    @Published private(set) var batteryWattage: String = "0.0W"
    @Published private(set) var batteryWattsRaw: Double = 0.0
    @Published private(set) var batteryHealth: String = "100%"
    @Published private(set) var batteryCycles: Int = 0

    // Audio, Display, Network, Disk, Environment
    @Published private(set) var volumeLevel: Double = 0.5
    @Published private(set) var isMuted: Bool = false
    @Published private(set) var audioOutputDeviceName: String = "Built-in Speakers"
    @Published private(set) var audioInputDeviceName: String = "Built-in Mic"
    @Published private(set) var brightnessLevel: Double? = nil
    @Published private(set) var localIPAddress: String = "—"
    @Published private(set) var diskFreeGB: Double = 0.0
    @Published private(set) var diskTotalGB: Double = 0.0
    @Published private(set) var diskUsedFraction: Double = 0.0
    @Published private(set) var networkUpBytesPerSec: Double = 0.0
    @Published private(set) var networkDownBytesPerSec: Double = 0.0
    @Published private(set) var uptimeText: String = "0m"
    @Published private(set) var uptimeShortText: String = "0m"
    @Published private(set) var isDarkMode: Bool = true
    @Published private(set) var clipboardPreview: String = "Empty"

    // Rolling history buffers for live graphs (last 30 samples)
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var ramHistory: [Double] = []
    @Published private(set) var batteryHistory: [Double] = []
    @Published private(set) var netDownHistory: [Double] = []
    @Published private(set) var netUpHistory: [Double] = []

    private var timer: Timer?
    private var powerRunLoopSource: CFRunLoopSource?
    private var powerSettleWorkItem: DispatchWorkItem?
    private var previousCPUTicks: [UInt64] = []
    private var previousNetIn: UInt64 = 0
    private var previousNetOut: UInt64 = 0
    private var previousNetTime: Date?
    private let maxHistoryPoints = 30

    var batteryIcon: String {
        if batteryIsCharging { return "battery.100.bolt" }
        let pct = Int((batteryLevel * 100).rounded())
        switch pct {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    var formattedBrightness: String {
        if let b = brightnessLevel {
            return "\(Int((b * 100).rounded()))%"
        }
        return "Auto"
    }

    var formattedVolume: String {
        "\(Int((volumeLevel * 100).rounded()))%"
    }

    var formattedNetworkUp: String { Self.formatRate(networkUpBytesPerSec) }
    var formattedNetworkDown: String { Self.formatRate(networkDownBytesPerSec) }

    static func formatRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_048_576.0)
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0f KB/s", bytesPerSec / 1024.0)
        } else {
            return String(format: "%.0f B/s", max(0, bytesPerSec))
        }
    }

    func start() {
        registerPowerSourceRunLoop()
        guard timer == nil else { return }
        sample()
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sample()
            }
        }
        t.tolerance = 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        powerSettleWorkItem?.cancel()
        powerSettleWorkItem = nil
        if let src = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            powerRunLoopSource = nil
        }
    }

    private func registerPowerSourceRunLoop() {
        guard powerRunLoopSource == nil else { return }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let unmanagedSource = IOPSNotificationCreateRunLoopSource(widgetPanePowerSourceCallback, ctx) {
            let source = unmanagedSource.takeRetainedValue()
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerRunLoopSource = source
            DiagnosticsLogger.shared.log("POWER", "Registered IOPSNotificationCreateRunLoopSource for instant battery updates")
        }
    }

    /// Invoked immediately (<50ms) when MagSafe/USB-C charger is plugged or unplugged.
    func handlePowerSourceNotification() {
        refreshBatteryImmediately()
        // SMC InstantAmperage settles ~150ms after plug/unplug; run one fast follow-up poll
        powerSettleWorkItem?.cancel()
        let followUp = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshBatteryImmediately()
            }
        }
        powerSettleWorkItem = followUp
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: followUp)
    }

    func refreshBatteryImmediately() {
        let batt = readBatteryTelemetry()
        batteryLevel = batt.level
        hasBattery = batt.present
        batteryIsCharging = batt.isCharging
        batteryExternalConnected = batt.externalConnected
        batteryState = batt.state
        batteryTimeRemaining = batt.timeRemaining
        batteryWattage = batt.wattage
        batteryWattsRaw = batt.wattsRaw
        batteryHealth = batt.health
        batteryCycles = batt.cycles
        if let tempC = batt.temperatureC {
            cpuTemperatureText = String(format: "%.0f°C", tempC)
        }
    }

    func sample() {
        cpuUsage = readCPUUsage()
        let ram = readRAMUsage()
        ramUsage = ram.fraction
        ramUsedGB = ram.usedGB
        ramTotalGB = ram.totalGB

        let gpu = readGPUStats()
        gpuUsage = gpu.usage
        if !gpu.name.isEmpty {
            gpuName = gpu.name
        }

        refreshBatteryImmediately()
        if cpuTemperatureText == "Nominal" || !hasBattery {
            cpuTemperatureText = Self.thermalStateLabel()
        }

        let audio = readSystemAudioState()
        volumeLevel = audio.volume
        isMuted = audio.muted
        audioOutputDeviceName = audio.outputName
        audioInputDeviceName = audio.inputName

        brightnessLevel = readDisplayBrightness()
        localIPAddress = readLocalIPv4()

        let disk = readDiskUsage()
        diskFreeGB = disk.freeGB
        diskTotalGB = disk.totalGB
        diskUsedFraction = disk.usedFraction

        let net = readNetworkRates()
        networkDownBytesPerSec = net.down
        networkUpBytesPerSec = net.up

        let up = ProcessInfo.processInfo.systemUptime
        uptimeText = Self.formatUptime(up)
        uptimeShortText = Self.formatUptimeShort(up)
        isDarkMode = (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
        if let clip = NSPasteboard.general.string(forType: .string)?
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !clip.isEmpty {
            clipboardPreview = clip.count > 48 ? String(clip.prefix(47)) + "…" : clip
        } else {
            clipboardPreview = "Empty"
        }

        appendHistory(&cpuHistory, value: (cpuUsage * 100.0).rounded())
        appendHistory(&gpuHistory, value: (gpuUsage * 100.0).rounded())
        appendHistory(&ramHistory, value: (ramUsage * 100.0).rounded())
        appendHistory(&batteryHistory, value: (batteryLevel * 100.0).rounded())
        appendHistory(&netDownHistory, value: net.down / 1024.0)
        appendHistory(&netUpHistory, value: net.up / 1024.0)
    }

    // MARK: - Live CoreAudio Volume & Mute Control

    func setSystemVolume(_ level: Double) {
        let clamped = Float32(max(0.0, min(1.0, level)))
        volumeLevel = Double(clamped)
        var devID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr,
              devID != kAudioObjectUnknown else { return }

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var val = clamped
        if AudioObjectHasProperty(devID, &volAddr) {
            AudioObjectSetPropertyData(devID, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &val)
        }
    }

    func toggleSystemMute() {
        let nextMuted = !isMuted
        isMuted = nextMuted
        var devID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr,
              devID != kAudioObjectUnknown else { return }

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var muteVal: UInt32 = nextMuted ? 1 : 0
        if AudioObjectHasProperty(devID, &muteAddr) {
            AudioObjectSetPropertyData(devID, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muteVal)
        }
    }

    private func readSystemAudioState() -> (volume: Double, muted: Bool, outputName: String, inputName: String) {
        var outDevID = AudioDeviceID(kAudioObjectUnknown)
        var inDevID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var outAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &outAddr, 0, nil, &size, &outDevID)

        var inAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        size = UInt32(MemoryLayout<AudioDeviceID>.size)
        _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &inAddr, 0, nil, &size, &inDevID)

        var vol: Double = volumeLevel
        var muted: Bool = isMuted
        if outDevID != kAudioObjectUnknown {
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var rawVol: Float32 = 0
            var vSize = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectHasProperty(outDevID, &volAddr),
               AudioObjectGetPropertyData(outDevID, &volAddr, 0, nil, &vSize, &rawVol) == noErr {
                vol = Double(max(0, min(1, rawVol)))
            }

            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var rawMute: UInt32 = 0
            var mSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectHasProperty(outDevID, &muteAddr),
               AudioObjectGetPropertyData(outDevID, &muteAddr, 0, nil, &mSize, &rawMute) == noErr {
                muted = (rawMute != 0)
            }
        }

        let outName = Self.audioDeviceName(outDevID) ?? "Built-in Output"
        let inName = Self.audioDeviceName(inDevID) ?? "Built-in Mic"
        return (vol, muted, outName, inName)
    }

    private static func audioDeviceName(_ devID: AudioDeviceID) -> String? {
        guard devID != kAudioObjectUnknown else { return nil }
        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(devID, &nameAddr, 0, nil, &size, &cfName) == noErr,
              let str = cfName?.takeRetainedValue() as String? else {
            return nil
        }
        return str
    }

    private func readDisplayBrightness() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var level: Float = 0
            if IODisplayGetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, &level) == kIOReturnSuccess {
                return Double(max(0, min(1, level)))
            }
        }
        return nil
    }

    private func readLocalIPv4() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "—" }
        defer { freeifaddrs(ifaddr) }
        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback,
               let addr = cur.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: cur.pointee.ifa_name)
                    if name == "en0" { return ip }
                    if fallback == nil && !ip.hasPrefix("169.254.") { fallback = ip }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return fallback ?? "—"
    }

    private static func thermalStateLabel() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Critical"
        @unknown default: return "Nominal"
        }
    }

    private func appendHistory(_ buffer: inout [Double], value: Double) {
        if buffer.isEmpty {
            // Seed a few baseline points so initial graphs render cleanly right away
            buffer = Array(repeating: value, count: 6)
        } else {
            buffer.append(value)
            if buffer.count > maxHistoryPoints {
                buffer.removeFirst(buffer.count - maxHistoryPoints)
            }
        }
    }

    private func readCPUUsage() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        let err = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard err == KERN_SUCCESS, let cpuInfo else { return cpuUsage }
        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), size)
        }

        let stride = Int(CPU_STATE_MAX)
        var totalUsed: UInt64 = 0
        var totalTicks: UInt64 = 0
        var current = [UInt64]()
        current.reserveCapacity(Int(numCPUs) * stride)

        for i in 0..<Int(numCPUs) {
            let base = i * stride
            let user = UInt64(cpuInfo[base + Int(CPU_STATE_USER)])
            let system = UInt64(cpuInfo[base + Int(CPU_STATE_SYSTEM)])
            let idle = UInt64(cpuInfo[base + Int(CPU_STATE_IDLE)])
            let nice = UInt64(cpuInfo[base + Int(CPU_STATE_NICE)])
            current.append(contentsOf: [user, system, idle, nice])

            if previousCPUTicks.count == Int(numCPUs) * stride {
                let dUser = user &- previousCPUTicks[base]
                let dSys = system &- previousCPUTicks[base + 1]
                let dIdle = idle &- previousCPUTicks[base + 2]
                let dNice = nice &- previousCPUTicks[base + 3]
                totalUsed += dUser + dSys + dNice
                totalTicks += dUser + dSys + dIdle + dNice
            }
        }
        previousCPUTicks = current
        guard totalTicks > 0 else { return cpuUsage }
        return min(1.0, max(0.0, Double(totalUsed) / Double(totalTicks)))
    }

    private func readRAMUsage() -> (fraction: Double, usedGB: Double, totalGB: Double) {
        let total = ProcessInfo.processInfo.physicalMemory
        let totalGB = Double(total) / 1_073_741_824.0
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, total > 0 else { return (ramUsage, ramUsedGB, totalGB) }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let usedBytes = (UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * UInt64(pageSize)
        let usedGB = Double(usedBytes) / 1_073_741_824.0
        return (min(1.0, max(0.0, Double(usedBytes) / Double(total))), usedGB, totalGB)
    }

    private func readGPUStats() -> (usage: Double, name: String) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return (gpuUsage, gpuName)
        }
        defer { IOObjectRelease(iterator) }

        var maxUtil: Double = 0
        var foundUtil = false
        var detectedName = gpuName

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var unmanagedProps: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &unmanagedProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = unmanagedProps?.takeRetainedValue() as? [String: Any] else {
                continue
            }
            if let model = dict["model"] as? String, !model.isEmpty {
                detectedName = model
            }
            if let perf = dict["PerformanceStatistics"] as? [String: Any] {
                let raw = (perf["Device Utilization %"] as? NSNumber)?.doubleValue
                    ?? (perf["Renderer Utilization %"] as? NSNumber)?.doubleValue
                    ?? (perf["GPU Activity(%)"] as? NSNumber)?.doubleValue
                if let raw {
                    maxUtil = max(maxUtil, raw / 100.0)
                    foundUtil = true
                }
            }
        }
        return (foundUtil ? min(1.0, max(0.0, maxUtil)) : gpuUsage, detectedName)
    }

    private struct BatteryTelemetry {
        var level: Double = 1.0
        var present: Bool = false
        var isCharging: Bool = false
        var externalConnected: Bool = false
        var state: String = "Plugged In"
        var timeRemaining: String = "Full"
        var wattage: String = "0.0W"
        var wattsRaw: Double = 0.0
        var health: String = "100%"
        var cycles: Int = 0
        var temperatureC: Double? = nil
    }

    private func readBatteryTelemetry() -> BatteryTelemetry {
        var out = BatteryTelemetry()

        // 1. IOPowerSources for immediate plug/unplug state, level & time estimate
        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let info = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                if let current = info[kIOPSCurrentCapacityKey] as? Int,
                   let maxCap = info[kIOPSMaxCapacityKey] as? Int,
                   maxCap > 0 {
                    out.level = min(1.0, max(0.0, Double(current) / Double(maxCap)))
                    out.present = true
                }
                let isCharging = (info[kIOPSIsChargingKey] as? Bool) ?? false
                let isCharged = (info[kIOPSIsChargedKey] as? Bool) ?? false
                let powerSource = (info[kIOPSPowerSourceStateKey] as? String) ?? ""
                let isAC = (powerSource == kIOPSACPowerValue)
                out.externalConnected = isAC
                out.isCharging = isCharging && isAC
                if out.isCharging {
                    out.state = "Charging"
                } else if isAC {
                    out.state = "Plugged In"
                } else {
                    out.state = "On Battery"
                }

                if isCharged || (out.level >= 0.995 && isAC) {
                    out.timeRemaining = "Full"
                } else if out.isCharging, let mins = info[kIOPSTimeToFullChargeKey] as? Int, mins > 0, mins < 6000 {
                    out.timeRemaining = Self.formatMinutes(mins)
                } else if !isAC, let mins = info[kIOPSTimeToEmptyKey] as? Int, mins > 0, mins < 6000 {
                    out.timeRemaining = Self.formatMinutes(mins)
                } else {
                    let est = IOPSGetTimeRemainingEstimate()
                    if est == kIOPSTimeRemainingUnlimited {
                        out.timeRemaining = isAC ? "Plugged In" : "Calculating…"
                    } else if est == kIOPSTimeRemainingUnknown || est <= 0 {
                        out.timeRemaining = "Calculating…"
                    } else {
                        out.timeRemaining = Self.formatMinutes(Int(est / 60.0))
                    }
                }
            }
        }

        // 2. IOKit AppleSmartBattery for cycles, health %, instant wattage, and temperature
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            var unmanagedProps: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &unmanagedProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = unmanagedProps?.takeRetainedValue() as? [String: Any] {
                let battData = dict["BatteryData"] as? [String: Any]

                // Authoritative instant plug status from AppleSmartBattery
                if let extConn = dict["ExternalConnected"] as? Bool {
                    out.externalConnected = extConn
                    if !extConn {
                        out.isCharging = false
                        out.state = "On Battery"
                    }
                }

                if let cycles = (dict["CycleCount"] as? NSNumber)?.intValue {
                    out.cycles = cycles
                }

                if let rawTemp = (dict["Temperature"] as? NSNumber)?.doubleValue, rawTemp > 2000 {
                    // AppleSmartBattery Temperature is in centi-Kelvin (e.g. 3051 -> 31.95°C)
                    let c = (rawTemp / 100.0) - 273.15
                    if c > 0 && c < 110 {
                        out.temperatureC = c
                    }
                }

                let designCap = (dict["DesignCapacity"] as? NSNumber)?.doubleValue
                    ?? (battData?["DesignCapacity"] as? NSNumber)?.doubleValue
                let maxCap = (dict["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
                    ?? (battData?["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
                    ?? (dict["NominalChargeCapacity"] as? NSNumber)?.doubleValue
                    ?? (battData?["NominalChargeCapacity"] as? NSNumber)?.doubleValue
                if let designCap, let maxCap, designCap > 0 {
                    let pct = Int(min(100.0, max(1.0, (maxCap / designCap) * 100.0)).rounded())
                    out.health = "\(pct)%"
                }

                // Compute live wattage: Voltage (mV) * InstantAmperage (mA) / 1_000_000 -> W
                // CRITICAL: If unplugged (!externalConnected), NEVER show stale positive +60W charge wattage!
                if let voltageMV = (dict["Voltage"] as? NSNumber)?.doubleValue,
                   let ampNum = dict["InstantAmperage"] as? NSNumber {
                    let signedMA = Double(ampNum.int64Value)
                    let rawWatts = (voltageMV * signedMA) / 1_000_000.0
                    if !out.externalConnected {
                        // On Battery: discharge wattage must be <= 0.0W
                        let dischargeW = rawWatts < -0.1 ? rawWatts : 0.0
                        out.wattsRaw = dischargeW
                        out.wattage = dischargeW < -0.1 ? String(format: "%.1fW", dischargeW) : "0.0W"
                    } else if rawWatts >= 0.1 {
                        out.wattsRaw = rawWatts
                        out.wattage = String(format: "+%.1fW", rawWatts)
                    } else if let adapter = dict["AdapterDetails"] as? [String: Any],
                              let adapterW = (adapter["Watts"] as? NSNumber)?.doubleValue,
                              adapterW > 0 {
                        out.wattsRaw = adapterW
                        out.wattage = String(format: "%.0fW AC", adapterW)
                    } else if abs(rawWatts) >= 0.1 {
                        out.wattsRaw = rawWatts
                        out.wattage = String(format: "%+.1fW", rawWatts)
                    } else {
                        out.wattsRaw = 0
                        out.wattage = "0.0W"
                    }
                }

                if out.timeRemaining == "Calculating…",
                   let remMins = (dict["TimeRemaining"] as? NSNumber)?.intValue,
                   remMins > 0, remMins < 6000 {
                    out.timeRemaining = Self.formatMinutes(remMins)
                }
            }
        }

        return out
    }

    private func readDiskUsage() -> (freeGB: Double, totalGB: Double, usedFraction: Double) {
        let rootURL = URL(fileURLWithPath: "/")
        let values = try? rootURL.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let totalBytes = Double(values?.volumeTotalCapacity ?? 0)
        let freeBytes = Double(values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0))
        guard totalBytes > 0 else { return (diskFreeGB, diskTotalGB, diskUsedFraction) }
        let gb = 1_000_000_000.0
        let freeGB = freeBytes / gb
        let totalGB = totalBytes / gb
        let usedFrac = min(1.0, max(0.0, (totalBytes - freeBytes) / totalBytes))
        return (freeGB, totalGB, usedFrac)
    }

    private func readNetworkRates() -> (down: Double, up: Double) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return (networkDownBytesPerSec, networkUpBytesPerSec)
        }
        defer { freeifaddrs(ifaddr) }

        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let data = current.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                totalIn &+= UInt64(data.pointee.ifi_ibytes)
                totalOut &+= UInt64(data.pointee.ifi_obytes)
            }
            ptr = current.pointee.ifa_next
        }

        let now = Date()
        defer {
            previousNetIn = totalIn
            previousNetOut = totalOut
            previousNetTime = now
        }
        guard let prevTime = previousNetTime else { return (0, 0) }
        let dt = now.timeIntervalSince(prevTime)
        guard dt > 0.2 else { return (networkDownBytesPerSec, networkUpBytesPerSec) }
        let dIn = totalIn >= previousNetIn ? Double(totalIn - previousNetIn) : 0
        let dOut = totalOut >= previousNetOut ? Double(totalOut - previousNetOut) : 0
        return (dIn / dt, dOut / dt)
    }

    private static func formatMinutes(_ mins: Int) -> String {
        let h = mins / 60
        let m = mins % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    private static func formatUptime(_ seconds: TimeInterval) -> String {
        let totalMins = max(1, Int(seconds / 60))
        let days = totalMins / (60 * 24)
        let hours = (totalMins % (60 * 24)) / 60
        let mins = totalMins % 60
        if days > 0 { return "\(days)d \(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }

    private static func formatUptimeShort(_ seconds: TimeInterval) -> String {
        let totalMins = max(1, Int(seconds / 60))
        let days = totalMins / (60 * 24)
        let hours = (totalMins % (60 * 24)) / 60
        let mins = totalMins % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}

// MARK: - Unprivileged Shell Token Service ({{shell:<command>}} with Balanced Braces, 2s Timeout & Diagnostics)

struct TokenDiagnostic: Identifiable, Equatable {
    let id: String
    let badge: String
    let detail: String
    let timestamp: Date
}

@MainActor
final class ShellTokenService: ObservableObject {
    static let shared = ShellTokenService()

    struct ShellExecResult: Sendable {
        let stdout: String
        let stderr: String
        let exitCode: Int32
        let timedOut: Bool
    }

    private struct CacheEntry {
        var displayOutput: String
        var diagnostic: TokenDiagnostic?
        var fetchedAt: Date
    }

    @Published private(set) var revision: Int = 0
    @Published private(set) var activeDiagnostics: [TokenDiagnostic] = []
    private var cache: [String: CacheEntry] = [:]
    private var unknownTokenDiagnostics: [String: TokenDiagnostic] = [:]
    private var inFlight = Set<String>()

    func resolve(command: String, ttl: TimeInterval) -> String {
        let cmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return "⚠ Empty shell" }
        let effectiveTTL = max(1.0, ttl)
        let now = Date()

        if let entry = cache[cmd] {
            if now.timeIntervalSince(entry.fetchedAt) >= effectiveTTL {
                triggerExecution(cmd)
            }
            return entry.displayOutput
        } else {
            triggerExecution(cmd)
            return "…"
        }
    }

    func recordUnknownToken(_ token: String) {
        let diag = TokenDiagnostic(
            id: "token:\(token)",
            badge: "⚠ Unknown token",
            detail: "Unrecognized token '\(token)'. Check Schema Docs for supported token names.",
            timestamp: Date()
        )
        if unknownTokenDiagnostics[token]?.detail != diag.detail {
            unknownTokenDiagnostics[token] = diag
            rebuildDiagnosticsList()
        }
    }

    func clearDiagnostics() {
        unknownTokenDiagnostics.removeAll()
        rebuildDiagnosticsList()
    }

    func invalidateAll() {
        cache.removeAll()
        unknownTokenDiagnostics.removeAll()
        activeDiagnostics.removeAll()
        revision &+= 1
    }

    private func rebuildDiagnosticsList() {
        var list: [TokenDiagnostic] = []
        for entry in cache.values {
            if let d = entry.diagnostic { list.append(d) }
        }
        list.append(contentsOf: unknownTokenDiagnostics.values)
        list.sort { $0.timestamp > $1.timestamp }
        activeDiagnostics = Array(list.prefix(8))
    }

    /// Runs an unprivileged command via /bin/zsh -c with a strict 2-second timeout and full stderr capture.
    static func runShellWithTimeout(_ command: String, timeout: TimeInterval = 2.0) async -> ShellExecResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
                proc.arguments = ["-c", command]
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                var env = ProcessInfo.processInfo.environment
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                proc.environment = env

                let lock = NSLock()
                var finished = false
                var didTimeout = false
                let timeoutWork = DispatchWorkItem {
                    lock.lock()
                    let shouldKill = !finished
                    if shouldKill { didTimeout = true }
                    lock.unlock()
                    if shouldKill && proc.isRunning {
                        proc.terminate()
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutWork)

                do {
                    try proc.run()
                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    timeoutWork.cancel()
                    lock.lock()
                    finished = true
                    let timedOut = didTimeout
                    lock.unlock()
                    let stdout = (String(data: outData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let stderr = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: ShellExecResult(
                        stdout: stdout,
                        stderr: stderr,
                        exitCode: proc.terminationStatus,
                        timedOut: timedOut
                    ))
                } catch {
                    timeoutWork.cancel()
                    lock.lock()
                    finished = true
                    lock.unlock()
                    continuation.resume(returning: ShellExecResult(
                        stdout: "",
                        stderr: error.localizedDescription,
                        exitCode: -1,
                        timedOut: false
                    ))
                }
            }
        }
    }

    private func triggerExecution(_ cmd: String) {
        guard !inFlight.contains(cmd) else { return }
        inFlight.insert(cmd)
        Task { [weak self] in
            let res = await Self.runShellWithTimeout(cmd, timeout: 2.0)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.inFlight.remove(cmd)
                let display: String
                let diag: TokenDiagnostic?
                if res.timedOut {
                    display = "⚠ Timeout"
                    diag = TokenDiagnostic(
                        id: "shell:\(cmd)",
                        badge: "⚠ Timeout",
                        detail: "Command timed out after 2.0s: \(cmd)",
                        timestamp: Date()
                    )
                } else if res.exitCode != 0 {
                    display = "⚠ Shell error"
                    let errText = res.stderr.isEmpty ? "Exited with status \(res.exitCode)" : res.stderr
                    diag = TokenDiagnostic(
                        id: "shell:\(cmd)",
                        badge: "⚠ Shell error",
                        detail: "[\(res.exitCode)] \(errText) — cmd: \(cmd)",
                        timestamp: Date()
                    )
                } else if res.stdout.isEmpty && !res.stderr.isEmpty {
                    display = "⚠ Shell error"
                    diag = TokenDiagnostic(
                        id: "shell:\(cmd)",
                        badge: "⚠ Shell error",
                        detail: "\(res.stderr) — cmd: \(cmd)",
                        timestamp: Date()
                    )
                } else {
                    display = res.stdout
                    diag = nil
                }
                self.cache[cmd] = CacheEntry(displayOutput: display, diagnostic: diag, fetchedAt: Date())
                self.rebuildDiagnosticsList()
                self.revision &+= 1
            }
        }
    }
}

// MARK: - Rolling Graph History Store (for Custom/Shell Live Graph Tokens)

@MainActor
final class CustomGraphHistoryStore: ObservableObject {
    static let shared = CustomGraphHistoryStore()
    private var series: [String: [Double]] = [:]
    private var lastSampleTime: [String: Date] = [:]

    func record(key: String, value: Double, minInterval: TimeInterval = 1.0, maxPoints: Int = 30) -> [Double] {
        let now = Date()
        if var existing = series[key] {
            if let last = lastSampleTime[key], now.timeIntervalSince(last) >= max(0.5, minInterval) {
                existing.append(value)
                if existing.count > maxPoints {
                    existing.removeFirst(existing.count - maxPoints)
                }
                series[key] = existing
                lastSampleTime[key] = now
            }
            return series[key] ?? existing
        } else {
            let initial = Array(repeating: value, count: 6)
            series[key] = initial
            lastSampleTime[key] = now
            return initial
        }
    }
}

// MARK: - Universal Token Resolver v2

@MainActor
struct WidgetTokenContext {
    static func dayFraction(_ date: Date) -> Double {
        let cal = Calendar.current
        let minutes = Double(cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date))
        return min(max(minutes / 1440.0, 0), 1)
    }

    static func dayRemainingText(_ date: Date) -> String {
        let cal = Calendar.current
        let minutes = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        let rem = max(0, 1440 - minutes)
        return "\(rem / 60) h \(rem % 60) min left"
    }

    let date: Date
    let mediaService: MediaControlService
    let metrics: SystemMetricsService
    let weatherService: WeatherService
    let systemData: SystemDataService
    let stateStore: WidgetLocalStateStore
    let updateInterval: Double

    private static let hhmmFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    private static let hhmmaFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "h:mm a"; return f
    }()
    private static let hhFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH"; return f
    }()
    private static let mmFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "mm"; return f
    }()
    private static let ssFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "ss"; return f
    }()
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEEE"; return f
    }()
    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MMM d"; return f
    }()
    private static let dayNumFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d"; return f
    }()
    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MMMM"; return f
    }()

    private static func worldTime(_ tzIdentifier: String, date: Date) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: tzIdentifier) ?? .current
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private static func worldDayIcon(_ tzIdentifier: String, date: Date) -> String {
        var cal = Calendar.current
        cal.timeZone = TimeZone(identifier: tzIdentifier) ?? .current
        let hr = cal.component(.hour, from: date)
        return (hr >= 6 && hr < 19) ? "sun.max.fill" : "moon.stars.fill"
    }

    var musicProgress: Double {
        let dur = mediaService.track.duration
        guard dur > 0 else { return 0 }
        return min(max(mediaService.elapsedTime / dur, 0), 1)
    }

    var currentLyric: String {
        if case .synced(let lines) = mediaService.lyricsState,
           let idx = mediaService.activeLyricIndex,
           lines.indices.contains(idx) {
            return lines[idx].text
        }
        if case .plain(let lines) = mediaService.lyricsState, let first = lines.first {
            return first
        }
        if case .instrumental = mediaService.lyricsState { return "Instrumental" }
        return mediaService.track.isEmpty ? "Not Playing" : ""
    }

    var nextLyric: String {
        if case .synced(let lines) = mediaService.lyricsState {
            let nextIdx = (mediaService.activeLyricIndex ?? -1) + 1
            if lines.indices.contains(nextIdx) {
                return lines[nextIdx].text
            }
        }
        return ""
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func resolveString(_ template: String) -> String {
        guard template.contains("{{") else { return template }
        var out = template
        let w = weatherService.snapshot
        let dur = mediaService.track.duration

        var replacements: [(String, String)] = [
            // Time & Date
            ("{{time.hh_mm}}", Self.hhmmFormatter.string(from: date)),
            ("{{time.hh_mm_a}}", Self.hhmmaFormatter.string(from: date)),
            ("{{time.hh}}", Self.hhFormatter.string(from: date)),
            ("{{time.mm}}", Self.mmFormatter.string(from: date)),
            ("{{time.ss}}", Self.ssFormatter.string(from: date)),
            ("{{day.percent}}", "\(Int((Self.dayFraction(date) * 100).rounded())) %"),
            ("{{day.remaining}}", Self.dayRemainingText(date)),
            ("{{date.weekday}}", Self.weekdayFormatter.string(from: date)),
            ("{{date.short}}", Self.shortDateFormatter.string(from: date)),
            ("{{date.day}}", Self.dayNumFormatter.string(from: date)),
            ("{{date.month}}", Self.monthFormatter.string(from: date)),

            // World Clocks
            ("{{worldclock.nyc}}", Self.worldTime("America/New_York", date: date)),
            ("{{worldclock.nyc.icon}}", Self.worldDayIcon("America/New_York", date: date)),
            ("{{worldclock.london}}", Self.worldTime("Europe/London", date: date)),
            ("{{worldclock.london.icon}}", Self.worldDayIcon("Europe/London", date: date)),
            ("{{worldclock.tokyo}}", Self.worldTime("Asia/Tokyo", date: date)),
            ("{{worldclock.tokyo.icon}}", Self.worldDayIcon("Asia/Tokyo", date: date)),
            ("{{worldclock.sydney}}", Self.worldTime("Australia/Sydney", date: date)),
            ("{{worldclock.sydney.icon}}", Self.worldDayIcon("Australia/Sydney", date: date)),
            ("{{worldclock.sf}}", Self.worldTime("America/Los_Angeles", date: date)),
            ("{{worldclock.sf.icon}}", Self.worldDayIcon("America/Los_Angeles", date: date)),

            // System: CPU, GPU, RAM, Battery, Disk, Network, Uptime
            ("{{system.cpu}}", "\(Int((metrics.cpuUsage * 100).rounded()))%"),
            ("{{system.gpu}}", "\(Int((metrics.gpuUsage * 100).rounded()))%"),
            ("{{system.gpu.name}}", metrics.gpuName),
            ("{{system.ram}}", "\(Int((metrics.ramUsage * 100).rounded()))%"),
            ("{{system.ram.usedGB}}", String(format: "%.1f GB", metrics.ramUsedGB)),
            ("{{system.ram.totalGB}}", String(format: "%.0f GB", metrics.ramTotalGB)),
            ("{{system.battery}}", "\(Int((metrics.batteryLevel * 100).rounded()))%"),
            ("{{system.battery.isCharging}}", metrics.batteryIsCharging ? "true" : "false"),
            ("{{system.battery.state}}", metrics.batteryState),
            ("{{system.battery.timeRemaining}}", metrics.batteryTimeRemaining),
            ("{{system.battery.wattage}}", metrics.batteryWattage),
            ("{{system.battery.health}}", metrics.batteryHealth),
            ("{{system.battery.cycles}}", "\(metrics.batteryCycles)"),
            ("{{system.battery.icon}}", metrics.batteryIcon),
            ("{{system.disk.freeGB}}", String(format: "%.0f GB", metrics.diskFreeGB)),
            ("{{system.disk.totalGB}}", String(format: "%.0f GB", metrics.diskTotalGB)),
            ("{{system.disk.used}}", "\(Int((metrics.diskUsedFraction * 100).rounded()))%"),
            ("{{system.network.up}}", metrics.formattedNetworkUp),
            ("{{system.network.down}}", metrics.formattedNetworkDown),
            ("{{system.uptime}}", metrics.uptimeText),
            ("{{system.uptime.short}}", metrics.uptimeShortText),
            ("{{system.brightness}}", metrics.formattedBrightness),
            ("{{system.volume}}", metrics.formattedVolume),
            ("{{system.isMuted}}", metrics.isMuted ? "true" : "false"),
            ("{{system.cpu.temp}}", metrics.cpuTemperatureText),
            ("{{system.darkMode}}", metrics.isDarkMode ? "true" : "false"),
            ("{{system.clipboard.preview}}", metrics.clipboardPreview),
            ("{{system.wifi}}", systemData.wifiEnabled ? "On" : "Off"),
            ("{{system.wifiSSID}}", systemData.wifiSSID.isEmpty ? (systemData.wifiEnabled ? "Connected" : "Off") : systemData.wifiSSID),
            ("{{system.wifi.ssid}}", systemData.wifiSSID.isEmpty ? (systemData.wifiEnabled ? "Connected" : "Off") : systemData.wifiSSID),
            ("{{system.wifi.ip}}", metrics.localIPAddress),
            ("{{system.wifi.rssi}}", systemData.wifiRSSI != 0 ? "\(systemData.wifiRSSI) dBm" : "—"),
            ("{{system.wifiIcon}}", systemData.wifiEnabled ? "wifi" : "wifi.slash"),
            ("{{system.wifiColor}}", systemData.wifiEnabled ? "#0A84FF" : "#6B7280"),
            ("{{system.bluetooth}}", systemData.bluetoothEnabled ? "On" : "Off"),
            ("{{system.bluetooth.connectedCount}}", "\(systemData.connectedBluetoothDevices.count)"),
            ("{{system.bluetooth.device1}}", systemData.connectedBluetoothDevices.first?.name ?? "None"),
            ("{{system.bluetoothIcon}}", systemData.bluetoothEnabled ? "dot.radiowaves.left.and.right" : "bolt.slash.fill"),
            ("{{system.bluetoothColor}}", systemData.bluetoothEnabled ? "#3B82F6" : "#6B7280"),

            // Pomodoro Timer
            ("{{pomodoro.time}}", systemData.pomodoroFormattedTime),
            ("{{pomodoro.label}}", systemData.pomodoroIsBreak ? "SHORT BREAK" : "DEEP FOCUS"),
            ("{{pomodoro.icon}}", systemData.pomodoroRunning ? "pause.fill" : "play.fill"),
            ("{{pomodoro.sessions}}", "\(systemData.pomodoroSessionsCompleted)"),
            ("{{pomodoro.progress}}", "\(Int((systemData.pomodoroProgress * 100).rounded()))%"),

            // Music
            ("{{music.title}}", mediaService.track.isEmpty ? "Not Playing" : mediaService.track.title),
            ("{{music.artist}}", mediaService.track.artist.isEmpty ? "Waiting for media" : mediaService.track.artist),
            ("{{music.album}}", mediaService.track.album),
            ("{{music.lyric}}", currentLyric),
            ("{{music.nextLyric}}", nextLyric),
            ("{{music.elapsed}}", Self.formatTime(mediaService.elapsedTime)),
            ("{{music.duration}}", dur > 0 ? Self.formatTime(dur) : "--:--"),
            ("{{music.progress}}", "\(Int((musicProgress * 100).rounded()))%"),
            ("{{music.isPlaying}}", mediaService.effectiveIsPlaying && !mediaService.track.isEmpty ? "true" : "false"),
            ("{{music.playIcon}}", mediaService.effectiveIsPlaying && !mediaService.track.isEmpty ? "pause.fill" : "play.fill"),

            // Weather (Open-Meteo live)
            ("{{weather.temp}}", w.isLoaded ? weatherService.formattedTemp(w.temperature) : "--°"),
            ("{{weather.feelsLike}}", w.isLoaded ? weatherService.formattedTemp(w.feelsLike) : "--°"),
            ("{{weather.condition}}", w.condition),
            ("{{weather.icon}}", w.icon),
            ("{{weather.high}}", w.isLoaded ? weatherService.formattedTemp(w.high) : "--°"),
            ("{{weather.low}}", w.isLoaded ? weatherService.formattedTemp(w.low) : "--°"),
            ("{{weather.humidity}}", w.isLoaded ? "\(w.humidity)%" : "--%"),
            ("{{weather.wind}}", w.isLoaded ? weatherService.formattedWind(w.windSpeed) : "--"),
            ("{{weather.uv}}", w.isLoaded ? String(format: "%.0f", w.uvIndex) : "--"),
            ("{{weather.city}}", w.city),

            // Calendar
            ("{{calendar.next.title}}", systemData.nextEventTitle),
            ("{{calendar.next.time}}", systemData.nextEventTime),
            ("{{calendar.next.location}}", systemData.nextEventLocation)
        ]

        // Weather day1..day4
        for dayIdx in 1...4 {
            let f = w.days.indices.contains(dayIdx - 1) ? w.days[dayIdx - 1] : nil
            replacements.append(("{{weather.day\(dayIdx).name}}", f?.dayName ?? "—"))
            replacements.append(("{{weather.day\(dayIdx).icon}}", f?.icon ?? "cloud.fill"))
            replacements.append(("{{weather.day\(dayIdx).condition}}", f?.condition ?? "—"))
            replacements.append(("{{weather.day\(dayIdx).high}}", f.map { weatherService.formattedTemp($0.high) } ?? "--°"))
            replacements.append(("{{weather.day\(dayIdx).low}}", f.map { weatherService.formattedTemp($0.low) } ?? "--°"))
        }

        // Weather hour1..hour4
        for hrIdx in 1...4 {
            let h = w.hourly.indices.contains(hrIdx - 1) ? w.hourly[hrIdx - 1] : nil
            replacements.append(("{{weather.hour\(hrIdx).time}}", h?.timeLabel ?? "—"))
            replacements.append(("{{weather.hour\(hrIdx).icon}}", h?.icon ?? "cloud.sun.fill"))
            replacements.append(("{{weather.hour\(hrIdx).temp}}", h.map { weatherService.formattedTemp($0.temperature) } ?? "--°"))
            replacements.append(("{{weather.hour\(hrIdx).uv}}", h.map { String(format: "%.0f", $0.uvIndex) } ?? "—"))
        }

        // News headlines 1..6
        for newsIdx in 1...6 {
            let item = systemData.newsHeadlines.indices.contains(newsIdx - 1) ? systemData.newsHeadlines[newsIdx - 1] : nil
            replacements.append(("{{news.\(newsIdx).title}}", item?.title ?? (newsIdx == 1 ? "Fetching live headlines…" : "")))
            replacements.append(("{{news.\(newsIdx).source}}", item?.source ?? "RSS"))
            replacements.append(("{{news.\(newsIdx).url}}", item?.url ?? "https://news.ycombinator.com"))
        }

        // Frequent apps 1..6
        for appIdx in 1...6 {
            let app = systemData.frequentApp(at: appIdx)
            replacements.append(("{{apps.frequent.\(appIdx).name}}", app?.name ?? "App"))
            replacements.append(("{{apps.frequent.\(appIdx).bundleId}}", app?.bundleId ?? "com.apple.finder"))
        }

        for (token, value) in replacements {
            if out.contains(token) {
                out = out.replacingOccurrences(of: token, with: value)
            }
        }

        // Resolve {{state.<key>}}, {{state.<key>|default}}, and {{state.<key>?trueVal:falseVal}}
        out = resolveStateTokens(in: out)

        // Resolve {{photos.random:/path}}
        if out.contains("{{photos.random:") {
            out = resolvePhotoTokens(in: out)
        }

        // Resolve {{shell:<command>}} using a balanced-brace depth scanner (handles awk '{...}', pipes, quotes)
        if out.contains("{{shell:") {
            out = resolveShellTokens(in: out)
        }

        // Catch any remaining unresolved {{...}} tokens so raw tokens never leak onto the widget face
        if out.contains("{{") && out.contains("}}") {
            out = sanitizeUnresolvedTokens(in: out)
        }

        return out
    }

    /// Depth-counting balanced-brace scanner for `{{shell:<command>}}`.
    /// Properly parses nested `{ ... }` (e.g. `awk '{printf "$%.2f", $1}'`), single/double quotes, and pipes.
    private func resolveShellTokens(in input: String) -> String {
        let chars = Array(input)
        let prefix = Array("{{shell:")
        let ttl = updateInterval > 0 ? updateInterval : 5.0
        var output = ""
        var i = 0

        while i < chars.count {
            if i + prefix.count <= chars.count && Array(chars[i..<(i + prefix.count)]) == prefix {
                var j = i + prefix.count
                var braceDepth = 0
                var foundEnd: Int? = nil

                while j < chars.count {
                    let ch = chars[j]
                    if ch == "{" {
                        braceDepth += 1
                    } else if ch == "}" {
                        if braceDepth == 0 && j + 1 < chars.count && chars[j + 1] == "}" {
                            foundEnd = j
                            break
                        } else if braceDepth > 0 {
                            braceDepth -= 1
                        }
                    }
                    j += 1
                }

                if let endIdx = foundEnd {
                    let cmd = String(chars[(i + prefix.count)..<endIdx])
                    let resolved = ShellTokenService.shared.resolve(command: cmd, ttl: ttl)
                    output.append(resolved)
                    i = endIdx + 2
                    continue
                } else {
                    // Unclosed {{shell:... -> report cleanly instead of leaking raw token
                    let partial = String(chars[i..<chars.count])
                    ShellTokenService.shared.recordUnknownToken(partial)
                    output.append("⚠ Shell error")
                    break
                }
            }
            output.append(chars[i])
            i += 1
        }
        return output
    }

    private func sanitizeUnresolvedTokens(in input: String) -> String {
        let pattern = #"\{\{[^}]+\}\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        var result = input
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let rawToken = ns.substring(with: match.range)
            ShellTokenService.shared.recordUnknownToken(rawToken)
            result = (result as NSString).replacingCharacters(in: match.range, with: "⚠ Token error")
        }
        return result
    }

    private func resolveStateTokens(in input: String) -> String {
        guard input.contains("{{state.") else { return input }
        var result = input
        let pattern = #"\{\{state\.([A-Za-z0-9_.-]+)(?:\?([^:}]*):([^}]*)|\|([^}]*))?\}\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }

        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let key = ns.substring(with: match.range(at: 1))
            let stored = stateStore.get(key)

            let replacement: String
            if match.range(at: 2).location != NSNotFound {
                let trueVal = ns.substring(with: match.range(at: 2))
                let falseVal = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : ""
                let lower = (stored ?? "0").lowercased()
                let isTruthy = (lower == "1" || lower == "true" || lower == "yes")
                replacement = isTruthy ? trueVal : falseVal
            } else if match.range(at: 4).location != NSNotFound {
                let fallback = ns.substring(with: match.range(at: 4))
                if let stored, !stored.isEmpty {
                    replacement = stored
                } else {
                    replacement = fallback
                }
            } else {
                replacement = stored ?? ""
            }

            result = (result as NSString).replacingCharacters(in: match.range, with: replacement)
        }
        return result
    }

    private func resolvePhotoTokens(in input: String) -> String {
        let pattern = #"\{\{photos\.random:([^}]+)\}\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        var result = input
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let folder = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let resolved = systemData.randomPhotoPath(forFolder: folder) ?? ""
            result = (result as NSString).replacingCharacters(in: match.range, with: resolved)
        }
        return result
    }

    func resolveNumeric(_ raw: String?) -> Double {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return 0 }
        switch raw {
        case "{{system.cpu}}": return metrics.cpuUsage
        case "{{system.gpu}}": return metrics.gpuUsage
        case "{{system.ram}}": return metrics.ramUsage
        case "{{system.battery}}": return metrics.batteryLevel
        case "{{system.volume}}": return metrics.volumeLevel
        case "{{system.brightness}}": return metrics.brightnessLevel ?? 0.75
        case "{{system.disk.used}}": return metrics.diskUsedFraction
        case "{{pomodoro.progress}}": return systemData.pomodoroProgress
        case "{{music.progress}}": return musicProgress
        default:
            let resolved = resolveString(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if resolved.hasSuffix("%"), let num = Double(resolved.dropLast()) {
                return min(1.0, max(0.0, num / 100.0))
            }
            if let num = Double(resolved) {
                return min(1.0, max(0.0, num > 1.0 ? num / 100.0 : num))
            }
            return 0
        }
    }

    func resolveGraphSeries(for node: WidgetNode, widgetID: String) -> [Double] {
        if let staticData = node.data, !staticData.isEmpty {
            return staticData
        }
        let token = (node.value ?? node.source ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch token {
        case "{{system.cpu}}":
            return metrics.cpuHistory.isEmpty ? [metrics.cpuUsage * 100] : metrics.cpuHistory
        case "{{system.gpu}}":
            return metrics.gpuHistory.isEmpty ? [metrics.gpuUsage * 100] : metrics.gpuHistory
        case "{{system.ram}}":
            return metrics.ramHistory.isEmpty ? [metrics.ramUsage * 100] : metrics.ramHistory
        case "{{system.battery}}":
            return metrics.batteryHistory.isEmpty ? [metrics.batteryLevel * 100] : metrics.batteryHistory
        case "{{system.network.down}}":
            return metrics.netDownHistory.isEmpty ? [metrics.networkDownBytesPerSec / 1024.0] : metrics.netDownHistory
        case "{{system.network.up}}":
            return metrics.netUpHistory.isEmpty ? [metrics.networkUpBytesPerSec / 1024.0] : metrics.netUpHistory
        default:
            let resolved = resolveString(token)
            // Comma-separated numbers support (e.g. from shell script)
            if resolved.contains(",") {
                let parsed = resolved.split(separator: ",").compactMap {
                    Double($0.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                if !parsed.isEmpty { return parsed }
            }
            let cleaned = resolved.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let number = Double(cleaned) ?? 0
            return CustomGraphHistoryStore.shared.record(
                key: "\(widgetID):\(token)",
                value: number,
                minInterval: max(1.0, updateInterval)
            )
        }
    }

    func resolveFrequentAppIcon(from token: String) -> NSImage? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^\{\{apps\.frequent\.([1-6])\.icon\}\}$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)),
              let idx = Int((trimmed as NSString).substring(with: match.range(at: 1))) else {
            return nil
        }
        return systemData.frequentApp(at: idx)?.icon
    }
}

// MARK: - Auto-Sizing Height Preference Key

private struct AutoSizedHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

// MARK: - Declarative Custom Widget Renderer v2

struct CustomWidgetRendererView: View {
    let definition: CustomWidgetDefinition
    @ObservedObject var mediaService: MediaControlService
    @ObservedObject var audioAnalyzer: AudioAnalyzerService
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var stateStore: WidgetLocalStateStore
    @ObservedObject private var glassTheme = GlassThemeStore.shared
    @ObservedObject private var shellService = ShellTokenService.shared
    let aiService: AIService
    var showShadowPadding: Bool = true
    var scaleFactor: CGFloat = 1.0
    var onActionExecuted: (() -> Void)? = nil
    var onAutoHeightChanged: ((CGFloat) -> Void)? = nil

    private var paddingInset: CGFloat {
        showShadowPadding ? 18 : 0
    }

    var body: some View {
        let interval = definition.effectiveUpdateInterval
        let glass = definition.effectiveGlass
        let corner = CGFloat(glassTheme.cornerRadius)
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        let cardW = max(60, definition.size.width)
        let cardH = definition.isAutoSized ? max(80, definition.size.height > 0 ? definition.size.height : 260) : max(40, definition.size.height)
        let cardSize = CGSize(width: cardW, height: cardH)

        ZStack {
            // Glass surface lives OUTSIDE the TimelineView so theme changes re-render instantly.
            glassBackground(glass: glass, shape: shape)
                .frame(width: cardSize.width, height: cardSize.height)

            Group {
                if interval < 0 {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                        cardBody(date: context.date, glass: glass, shape: shape, cardSize: cardSize)
                    }
                } else {
                    TimelineView(.periodic(from: .now, by: max(0.5, interval))) { context in
                        cardBody(date: context.date, glass: glass, shape: shape, cardSize: cardSize)
                    }
                }
            }
        }
        .id(glassTheme.surfaceRevision)
        .scaleEffect(scaleFactor)
        .frame(
            width: cardSize.width * scaleFactor + paddingInset * 2,
            height: cardSize.height * scaleFactor + paddingInset * 2
        )
    }

    @ViewBuilder
    private func cardBody(date: Date, glass: GlassStyle, shape: RoundedRectangle, cardSize: CGSize) -> some View {
        let _ = shellService.revision
        let ctx = WidgetTokenContext(
            date: date,
            mediaService: mediaService,
            metrics: metrics,
            weatherService: weatherService,
            systemData: systemData,
            stateStore: stateStore,
            updateInterval: definition.effectiveUpdateInterval
        )

        Group {
            if definition.isAutoSized {
                renderNode(definition.root, context: ctx, scale: 1.0, scaleX: 1.0, scaleY: 1.0)
                    .frame(width: cardSize.width, alignment: .topLeading)
                    .background(
                        GeometryReader { contentGeo in
                            Color.clear.preference(key: AutoSizedHeightKey.self, value: contentGeo.size.height)
                        }
                    )
                    .onPreferenceChange(AutoSizedHeightKey.self) { measuredH in
                        if measuredH >= 60 {
                            onAutoHeightChanged?(ceil(measuredH))
                        }
                    }
            } else {
                // Custom JSON widgets strictly render at their exact declared JSON width × height
                renderNode(definition.root, context: ctx, scale: 1.0, scaleX: 1.0, scaleY: 1.0)
                    .frame(width: cardSize.width, height: cardSize.height, alignment: .center)
            }
        }
        .clipShape(shape)
        .frame(width: cardSize.width, height: cardSize.height)
        .foregroundStyle(glassTheme.adaptiveForegroundColor)
        .tint(glassTheme.adaptiveForegroundColor)
        .environment(\.glassAdaptiveForeground, glassTheme.adaptiveForegroundColor)
        .environment(\.glassAdaptiveSecondary, glassTheme.adaptiveSecondaryColor)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: glassTheme.cornerRadius)
    }

    @ViewBuilder
    private func glassBackground(glass: GlassStyle, shape: RoundedRectangle) -> some View {
        UniversalGlassSurface(shape: shape).environment(\.colorScheme, glassTheme.preferredColorScheme)
    }

    private func renderNode(
        _ node: WidgetNode,
        context: WidgetTokenContext,
        scale: CGFloat,
        scaleX: CGFloat,
        scaleY: CGFloat
    ) -> AnyView {
        let base: AnyView

        switch node.type {
        case "vstack":
            let vAlign = parseHorizontalAlignment(node.alignment)
            let spacing = CGFloat(node.spacing ?? 6) * scale
            let kids = node.children ?? []
            base = AnyView(
                VStack(alignment: vAlign, spacing: spacing) {
                    ForEach(Array(kids.enumerated()), id: \.offset) { _, child in
                        renderNode(child, context: context, scale: scale, scaleX: scaleX, scaleY: scaleY)
                    }
                }
            )

        case "hstack":
            let hAlign = parseVerticalAlignment(node.alignment)
            let spacing = CGFloat(node.spacing ?? 8) * scale
            let kids = node.children ?? []
            base = AnyView(
                HStack(alignment: hAlign, spacing: spacing) {
                    ForEach(Array(kids.enumerated()), id: \.offset) { _, child in
                        renderNode(child, context: context, scale: scale, scaleX: scaleX, scaleY: scaleY)
                    }
                }
            )

        case "zstack":
            let zAlign = parseZAlignment(node.alignment)
            let kids = node.children ?? []
            base = AnyView(
                ZStack(alignment: zAlign) {
                    ForEach(Array(kids.enumerated()), id: \.offset) { _, child in
                        renderNode(child, context: context, scale: scale, scaleX: scaleX, scaleY: scaleY)
                    }
                }
            )

        case "spacer":
            base = AnyView(Spacer(minLength: CGFloat(node.minLength ?? 0) * scale))

        case "divider":
            let col = Color.fromToken(node.color, fallback: glassTheme.adaptiveForegroundColor)
            let op = node.opacity ?? 0.14
            let thick = max(0.5, CGFloat(node.thickness ?? 0.75) * min(1.5, scale))
            base = AnyView(
                Rectangle()
                    .fill(col.opacity(op))
                    .frame(height: thick)
            )

        case "text":
            let resolved = context.resolveString(node.value ?? node.text ?? "")
            let fontSize = max(8, CGFloat(node.fontSize ?? node.size ?? 14) * scale)
            let weight = parseFontWeight(node.boldness ?? node.weight)
            let colorToken = node.color.map { context.resolveString($0) }
            let col = Color.fromToken(colorToken, fallback: glassTheme.adaptiveForegroundColor).opacity(node.opacity ?? 1.0)
            let font: Font = (node.monospaced == true)
                ? .system(size: fontSize, weight: weight).monospacedDigit()
                : .system(size: fontSize, weight: weight)

            if resolved.contains("⚠ ") {
                base = AnyView(
                    HStack(spacing: 4) {
                        Text(resolved)
                            .font(.system(size: min(11.5, max(9.5, fontSize * 0.85)), weight: .semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.32))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.orange.opacity(0.22))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.orange.opacity(0.50), lineWidth: 0.75))
                    )
                )
            } else if node.marquee == true {
                base = AnyView(
                    MarqueeText(
                        text: resolved,
                        font: font,
                        color: col,
                        height: fontSize + 6 * scale
                    )
                )
            } else {
                base = AnyView(
                    Text(resolved)
                        .font(font)
                        .foregroundStyle(col)
                        .multilineTextAlignment(parseTextAlignment(node.alignment))
                        .lineLimit(node.lineLimit)
                        .minimumScaleFactor(node.lineLimit == 1 ? 0.72 : 0.85)
                )
            }

        case "icon":
            let rawName = node.name ?? node.symbol ?? "sparkles"
            if let appIcon = context.resolveFrequentAppIcon(from: rawName) {
                let sz = CGFloat(node.size ?? 28) * scale
                base = AnyView(
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: sz, height: sz)
                )
            } else {
                let symbolName = context.resolveString(rawName)
                let fontSize = max(8, CGFloat(node.size ?? 16) * scale)
                let weight = parseFontWeight(node.weight)
                let colorToken = node.color.map { context.resolveString($0) }
                let col = Color.fromToken(colorToken, fallback: glassTheme.adaptiveForegroundColor).opacity(node.opacity ?? 1.0)
                base = AnyView(
                    Image(systemName: symbolName.isEmpty ? "sparkles" : symbolName)
                        .font(.system(size: fontSize, weight: weight))
                        .foregroundStyle(col)
                )
            }

        case "image":
            let rawSrc = (node.source ?? node.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let corner = CGFloat(node.cornerRadius ?? 10) * scale
            let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
            let isFit = (node.contentMode ?? "fill").lowercased() == "fit"
            let imgSize = node.size.map { CGFloat($0) * scale }

            let imageView: AnyView
            if rawSrc == "{{music.artwork}}" {
                if let art = mediaService.artworkImage {
                    imageView = AnyView(
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: isFit ? .fit : .fill)
                    )
                } else {
                    imageView = AnyView(
                        ZStack {
                            glassTheme.adaptiveForegroundColor.opacity(0.10)
                            Image(systemName: "music.note")
                                .font(.system(size: 16 * scale))
                                .foregroundStyle(glassTheme.adaptiveSecondaryColor)
                        }
                    )
                }
            } else if let appIcon = context.resolveFrequentAppIcon(from: rawSrc) {
                imageView = AnyView(
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                )
            } else {
                let src = context.resolveString(rawSrc)
                if src.hasPrefix("http://") || src.hasPrefix("https://") {
                    let refreshTick: Int = {
                        let iv = max(10.0, definition.effectiveUpdateInterval)
                        return Int(context.date.timeIntervalSince1970 / iv)
                    }()
                    imageView = AnyView(
                        LiveWebImageView(
                            urlString: src,
                            contentMode: isFit ? .fit : .fill,
                            refreshTick: refreshTick
                        )
                    )
                } else if !src.isEmpty, let nsImg = NSImage(contentsOfFile: (src as NSString).expandingTildeInPath) {
                    imageView = AnyView(
                        Image(nsImage: nsImg)
                            .resizable()
                            .aspectRatio(contentMode: isFit ? .fit : .fill)
                    )
                } else {
                    imageView = AnyView(
                        ZStack {
                            LinearGradient(
                                colors: [Color(red: 0.16, green: 0.24, blue: 0.42), Color(red: 0.28, green: 0.16, blue: 0.36)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            VStack(spacing: 6 * scale) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 24 * scale))
                                    .foregroundStyle(glassTheme.adaptiveForegroundColor.opacity(0.75))
                                Text("Add photos to ~/Pictures or set URL")
                                    .font(.system(size: 10.5 * scale, weight: .medium))
                                    .foregroundStyle(glassTheme.adaptiveSecondaryColor)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 8)
                            }
                        }
                    )
                }
            }

            if let imgSize {
                base = AnyView(imageView.frame(width: imgSize, height: imgSize).clipShape(shape))
            } else {
                base = AnyView(imageView.clipShape(shape))
            }

        case "graph":
            let series = context.resolveGraphSeries(for: node, widgetID: definition.id)
            let styleStr = (node.style ?? "area").lowercased()
            let colorToken = node.color.map { context.resolveString($0) }
            let accent = Color.fromToken(colorToken, fallback: glassTheme.accentColor)
            let showMinMax = node.showMinMax ?? true
            let graphH = CGFloat(node.height ?? 64) * scale
            base = AnyView(
                CustomWidgetGraphNodeView(
                    values: series,
                    style: styleStr,
                    accentColor: accent,
                    showMinMax: showMinMax,
                    unit: node.unit ?? "",
                    unitPosition: node.unitPosition,
                    fixedMin: node.minValue,
                    fixedMax: node.maxValue,
                    scale: scale
                )
                .frame(maxWidth: .infinity)
                .frame(height: graphH)
            )

        case "bar":
            let progress = context.resolveNumeric(node.value)
            let colorToken = node.color.map { context.resolveString($0) }
            let fill = Color.fromToken(colorToken, fallback: glassTheme.adaptiveForegroundColor).opacity(node.opacity ?? 0.92)
            let track = Color.fromToken(node.trackColor, fallback: glassTheme.adaptiveForegroundColor).opacity(node.trackColor == nil ? 0.18 : 1.0)
            let h = max(3, CGFloat(node.height ?? 6) * scale)
            base = AnyView(
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(track)
                            .frame(height: h)
                        Capsule(style: .continuous)
                            .fill(fill)
                            .frame(width: max(h, geo.size.width * progress), height: h)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
                .frame(height: h)
            )

        case "ring":
            let progress = context.resolveNumeric(node.value)
            let colorToken = node.color.map { context.resolveString($0) }
            let fill = Color.fromToken(colorToken, fallback: glassTheme.adaptiveForegroundColor)
            let track = Color.fromToken(node.trackColor, fallback: glassTheme.adaptiveForegroundColor).opacity(node.trackColor == nil ? 0.16 : 1.0)
            let ringSize = CGFloat(node.size ?? 54) * scale
            let lineW = max(2.5, CGFloat(node.lineWidth ?? 6) * scale)
            let labelRaw = node.label ?? node.text ?? ""
            let labelText = context.resolveString(labelRaw)

            base = AnyView(
                ZStack {
                    Circle()
                        .stroke(track, lineWidth: lineW)
                    Circle()
                        .trim(from: 0, to: CGFloat(progress))
                        .stroke(fill, style: StrokeStyle(lineWidth: lineW, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: progress)

                    if !labelText.isEmpty {
                        Text(labelText)
                            .font(.system(size: max(9, ringSize * 0.22), weight: .bold).monospacedDigit())
                            .foregroundStyle(glassTheme.adaptiveForegroundColor.opacity(0.94))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(width: ringSize, height: ringSize)
            )

        case "analogclock":
            let clockSize = CGFloat(node.size ?? 96) * scale
            let accent = Color.fromToken(node.color.map { context.resolveString($0) }, fallback: Color(red: 0.55, green: 0.70, blue: 1.0))
            let cal = Calendar.current
            let hr = Double(cal.component(.hour, from: context.date) % 12)
            let mn = Double(cal.component(.minute, from: context.date))
            let sc = Double(cal.component(.second, from: context.date))
            base = AnyView(
                ZStack {
                    Circle().strokeBorder(glassTheme.adaptiveForegroundColor.opacity(0.26), lineWidth: max(0.8, 0.9 * scale))
                    ForEach(0..<12, id: \.self) { i in
                        Capsule()
                            .fill(glassTheme.adaptiveForegroundColor.opacity(i % 3 == 0 ? 0.92 : 0.42))
                            .frame(width: (i % 3 == 0 ? 2.2 : 1.2) * scale, height: clockSize * (i % 3 == 0 ? 0.08 : 0.05))
                            .offset(y: -clockSize * 0.42)
                            .rotationEffect(.degrees(Double(i) * 30))
                    }
                    Capsule().fill(glassTheme.adaptiveForegroundColor)
                        .frame(width: 3 * scale, height: clockSize * 0.26)
                        .offset(y: -clockSize * 0.13)
                        .rotationEffect(.degrees((hr + mn / 60) * 30))
                    Capsule().fill(glassTheme.adaptiveForegroundColor.opacity(0.92))
                        .frame(width: 2.2 * scale, height: clockSize * 0.38)
                        .offset(y: -clockSize * 0.19)
                        .rotationEffect(.degrees((mn + sc / 60) * 6))
                    Capsule().fill(accent)
                        .frame(width: max(1.0, 1.1 * scale), height: clockSize * 0.42)
                        .offset(y: -clockSize * 0.17)
                        .rotationEffect(.degrees(sc * 6))
                    Circle().fill(accent).frame(width: 6 * scale, height: 6 * scale)
                }
                .frame(width: clockSize, height: clockSize)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: Int(sc))
            )

        case "sunarc":
            let arcH = CGFloat(node.height ?? 64) * scale
            let t = CGFloat(WidgetTokenContext.dayFraction(context.date))
            base = AnyView(
                GeometryReader { geo in
                    let arcW = max(40, geo.size.width)
                    let h = max(24, geo.size.height)
                    let start = CGPoint(x: 6 * scale, y: h - 4 * scale)
                    let end = CGPoint(x: arcW - 6 * scale, y: h - 4 * scale)
                    let ctrl = CGPoint(x: arcW / 2, y: -h * 0.55)
                    let inv = 1 - t
                    let sx = inv * inv * start.x + 2 * inv * t * ctrl.x + t * t * end.x
                    let sy = inv * inv * start.y + 2 * inv * t * ctrl.y + t * t * end.y
                    ZStack {
                        Path { p in
                            p.move(to: start)
                            p.addQuadCurve(to: end, control: ctrl)
                        }
                        .stroke(glassTheme.adaptiveForegroundColor.opacity(0.32), style: StrokeStyle(lineWidth: 1.5 * scale, dash: [3 * scale, 4 * scale]))
                        Circle()
                            .fill(Color(red: 1.0, green: 0.86, blue: 0.25))
                            .frame(width: 13 * scale, height: 13 * scale)
                            .shadow(color: Color(red: 1.0, green: 0.82, blue: 0.15).opacity(0.95), radius: 8 * scale)
                            .position(x: sx, y: sy)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: arcH)
            )

        case "visualizer":
            let playing = mediaService.effectiveIsPlaying && !mediaService.track.isEmpty
            let tint = Color.fromToken(node.color, fallback: glassTheme.adaptiveForegroundColor)
            let vizW = CGFloat(node.width ?? 28) * scale
            let vizH = CGFloat(node.height ?? 18) * scale
            base = AnyView(
                MusicVisualizerView(
                    audioAnalyzer: audioAnalyzer,
                    isPlaying: playing,
                    barCount: node.barCount ?? 5,
                    barWidth: max(2.0, 2.7 * scale),
                    barSpacing: max(1.5, 2.2 * scale),
                    maxHeight: max(10, vizH - 2),
                    glowIntensity: 0.28,
                    tintColor: tint
                )
                .frame(width: vizW, height: vizH)
            )

        case "lyrics":
            let fSize = CGFloat(node.fontSize ?? node.size ?? 17) * scale
            let spacing = CGFloat(node.lineSpacing ?? 10) * scale
            let allowSeek = node.tapToSeek ?? true
            let weight = parseFontWeight(node.boldness ?? node.weight ?? "semibold")
            base = AnyView(
                CustomWidgetLyricsNodeView(
                    mediaService: mediaService,
                    fontSize: fSize,
                    lineSpacing: spacing,
                    inactiveWeight: weight,
                    tapToSeek: allowSeek
                )
            )

        case "scrubber":
            let tint = Color.fromToken(node.color, fallback: glassTheme.adaptiveForegroundColor)
            let track = Color.fromToken(node.trackColor, fallback: glassTheme.adaptiveForegroundColor.opacity(0.18))
            let barH = max(3, CGFloat(node.height ?? 5) * scale)
            let showTimes = node.showTimes ?? true
            base = AnyView(
                CustomWidgetScrubberNodeView(
                    mediaService: mediaService,
                    fillColor: tint,
                    trackColor: track,
                    barHeight: barH,
                    showTimes: showTimes
                )
            )

        case "input", "textfield":
            let key = node.stateKey ?? "input"
            let ph = node.placeholder ?? "Ask anything…"
            let fSize = max(10, CGFloat(node.fontSize ?? node.size ?? 12.5) * scale)
            let isMultiline = node.multiline ?? false
            let onSubmitAction = node.onSubmit
            base = AnyView(
                CustomWidgetInputNodeView(
                    stateStore: stateStore,
                    stateKey: key,
                    placeholder: ph,
                    fontSize: fSize,
                    multiline: isMultiline,
                    onSubmit: {
                        if let action = onSubmitAction, !action.isEmpty {
                            executeActionChain(action, context: context)
                            onActionExecuted?()
                        }
                    }
                )
            )

        case "button":
            let labelStr = context.resolveString(node.label ?? node.text ?? node.value ?? "")
            let iconStr = node.symbol ?? node.name
            let fSize = max(9, CGFloat(node.fontSize ?? node.size ?? 12.5) * scale)
            let weight = parseFontWeight(node.boldness ?? node.weight ?? "semibold")
            let fg = Color.fromToken(node.color.map { context.resolveString($0) }, fallback: glassTheme.adaptiveForegroundColor)
            base = AnyView(
                HStack(spacing: 5 * scale) {
                    if let iconStr {
                        Image(systemName: context.resolveString(iconStr))
                            .font(.system(size: fSize, weight: weight))
                    }
                    if !labelStr.isEmpty {
                        Text(labelStr)
                            .font(.system(size: fSize, weight: weight))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .foregroundStyle(fg)
            )

        default:
            base = AnyView(EmptyView())
        }

        // Apply common layout / decoration / tap modifiers (proportionally scaled)
        var styled = base

        if let pad = node.padding {
            let scaledInsets = EdgeInsets(
                top: pad.top * scale,
                leading: pad.leading * scale,
                bottom: pad.bottom * scale,
                trailing: pad.trailing * scale
            )
            styled = AnyView(styled.padding(scaledInsets))
        }

        if node.maxWidth?.lowercased() == "infinity" || node.maxHeight?.lowercased() == "infinity" {
            styled = AnyView(
                styled.frame(
                    maxWidth: node.maxWidth?.lowercased() == "infinity" ? .infinity : nil,
                    maxHeight: node.maxHeight?.lowercased() == "infinity" ? .infinity : nil
                )
            )
        }

        if node.width != nil || node.height != nil {
            // Skip explicit height re-application for graph/sunarc/bar which already sized themselves
            let skipHeight = (node.type == "graph" || node.type == "sunarc" || node.type == "bar")
            let skipWidth = (node.type == "sunarc")
            let w = skipWidth ? nil : node.width.map { CGFloat($0) * scale }
            let h = skipHeight ? nil : node.height.map { CGFloat($0) * scale }
            if w != nil || h != nil {
                styled = AnyView(styled.frame(width: w, height: h))
            }
        }

        if let bg = node.background {
            let resolvedBG = context.resolveString(bg)
            let bgColor = Color.fromToken(resolvedBG, fallback: .clear).opacity(node.backgroundOpacity ?? 1.0)
            let rad = CGFloat(node.cornerRadius ?? 10) * scale
            styled = AnyView(
                styled.background(
                    RoundedRectangle(cornerRadius: rad, style: .continuous)
                        .fill(bgColor)
                )
            )
        }

        if let borderColor = node.borderColor {
            let rad = CGFloat(node.cornerRadius ?? 10) * scale
            let resolvedBorder = context.resolveString(borderColor)
            let bColor = Color.fromToken(resolvedBorder, fallback: glassTheme.adaptiveForegroundColor).opacity(0.28)
            styled = AnyView(
                styled.overlay(
                    RoundedRectangle(cornerRadius: rad, style: .continuous)
                        .strokeBorder(bColor, lineWidth: CGFloat(node.borderWidth ?? 0.75))
                )
            )
        }

        if let onTap = node.onTap, !onTap.isEmpty {
            styled = AnyView(
                styled
                    .contentShape(Rectangle())
                    .onTapGesture {
                        executeActionChain(onTap, context: context)
                        onActionExecuted?()
                    }
            )
        }

        return styled
    }

    private func executeActionChain(_ raw: String, context: WidgetTokenContext) {
        let parts = raw.split(separator: ";").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        for part in parts where !part.isEmpty {
            executeSingleAction(part, context: context)
        }
    }

    private func executeSingleAction(_ trimmed: String, context: WidgetTokenContext) {
        switch trimmed {
        case "media.toggle":
            mediaService.perform(.togglePlayPause)
        case "media.next":
            mediaService.perform(.nextTrack)
        case "media.prev":
            mediaService.perform(.previousTrack)
        case "wifi.toggle":
            systemData.toggleWiFi()
        case "bluetooth.toggle":
            systemData.toggleBluetooth()
        case "photos.next":
            systemData.cycleNextPhoto()
        case "weather.refresh":
            weatherService.refresh(force: true)
        case "pomodoro.toggle":
            systemData.togglePomodoro()
        case "pomodoro.reset":
            systemData.resetPomodoro()
        case "pomodoro.mode":
            systemData.switchPomodoroMode()
        case "news.refresh":
            systemData.refreshNews()
        default:
            if trimmed.hasPrefix("url:") {
                let urlStr = context.resolveString(String(trimmed.dropFirst(4))).trimmingCharacters(in: .whitespaces)
                if let url = URL(string: urlStr) {
                    NSWorkspace.shared.open(url)
                }
            } else if trimmed.hasPrefix("clipboard.copy:") {
                let txt = context.resolveString(String(trimmed.dropFirst(15)))
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(txt, forType: .string)
            } else if trimmed.hasPrefix("app:") {
                let target = context.resolveString(String(trimmed.dropFirst(4))).trimmingCharacters(in: .whitespaces)
                if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target) {
                    NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
                } else {
                    let candidates = [
                        "/Applications/\(target).app",
                        "/System/Applications/\(target).app",
                        "/System/Applications/Utilities/\(target).app"
                    ]
                    if let match = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
                        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: match), configuration: .init())
                    }
                }
            } else if trimmed.hasPrefix("shortcut:") {
                let name = context.resolveString(String(trimmed.dropFirst(9))).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    Task.detached(priority: .userInitiated) {
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                        proc.arguments = ["run", name]
                        proc.standardOutput = FileHandle.nullDevice
                        proc.standardError = FileHandle.nullDevice
                        try? proc.run()
                    }
                }
            } else if trimmed.hasPrefix("shell:") {
                let cmd = context.resolveString(String(trimmed.dropFirst(6))).trimmingCharacters(in: .whitespaces)
                if !cmd.isEmpty {
                    Task {
                        _ = await ShellTokenService.runShellWithTimeout(cmd, timeout: 2.0)
                        await MainActor.run {
                            ShellTokenService.shared.invalidateAll()
                        }
                    }
                }
            } else if trimmed.hasPrefix("state.set:") {
                let rest = String(trimmed.dropFirst(10))
                if let eq = rest.firstIndex(of: "=") {
                    let key = String(rest[..<eq]).trimmingCharacters(in: .whitespaces)
                    let val = context.resolveString(String(rest[rest.index(after: eq)...]))
                    stateStore.set(key, value: val)
                }
            } else if trimmed.hasPrefix("state.toggle:") {
                let key = String(trimmed.dropFirst(13)).trimmingCharacters(in: .whitespaces)
                stateStore.toggle(key)
            } else if trimmed.hasPrefix("state.append:") {
                let rest = String(trimmed.dropFirst(13))
                if let eq = rest.firstIndex(of: "=") {
                    let key = String(rest[..<eq]).trimmingCharacters(in: .whitespaces)
                    let ch = context.resolveString(String(rest[rest.index(after: eq)...]))
                    stateStore.append(key, text: ch)
                }
            } else if trimmed.hasPrefix("state.backspace:") {
                let key = String(trimmed.dropFirst(16)).trimmingCharacters(in: .whitespaces)
                stateStore.backspace(key)
            } else if trimmed.hasPrefix("state.clear:") {
                let key = String(trimmed.dropFirst(12)).trimmingCharacters(in: .whitespaces)
                stateStore.clear(key)
            } else if trimmed.hasPrefix("state.eval:") {
                let key = String(trimmed.dropFirst(11)).trimmingCharacters(in: .whitespaces)
                stateStore.evaluateMath(key)
            } else if trimmed.hasPrefix("ai.prompt:") {
                let rest = String(trimmed.dropFirst(10))
                if let colon = rest.firstIndex(of: ":") {
                    let key = String(rest[..<colon]).trimmingCharacters(in: .whitespaces)
                    let rawPrompt = String(rest[rest.index(after: colon)...])
                    let prompt = context.resolveString(rawPrompt)
                    stateStore.set(key, value: "Thinking…")
                    let ai = self.aiService
                    let store = self.stateStore
                    Task { @MainActor in
                        let reply = await ai.query(prompt: prompt)
                        store.set(key, value: reply)
                    }
                }
            }
        }
    }
}

// MARK: - Live Async Web Image Node (Cache-Busting on updateInterval + Fill/Fit)

private final class LiveWebImageLoader: ObservableObject {
    @Published var image: NSImage?
    private var lastKey: String = ""
    private var task: Task<Void, Never>?

    func load(urlString: String, refreshTick: Int) {
        let key = "\(urlString)#\(refreshTick)"
        guard key != lastKey else { return }
        lastKey = key
        task?.cancel()

        guard var comps = URLComponents(string: urlString) else { return }
        var items = comps.queryItems ?? []
        items.removeAll { $0.name == "_gw_t" }
        items.append(URLQueryItem(name: "_gw_t", value: "\(refreshTick)"))
        comps.queryItems = items
        guard let url = comps.url ?? URL(string: urlString) else { return }

        task = Task.detached(priority: .utility) { [weak self] in
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            req.setValue("WidgetPane/2.1 (macOS)", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let nsImg = NSImage(data: data) {
                await MainActor.run { [weak self] in
                    self?.image = nsImg
                }
            }
        }
    }
}

private struct LiveWebImageView: View {
    let urlString: String
    let contentMode: ContentMode
    let refreshTick: Int
    @StateObject private var loader = LiveWebImageLoader()

    var body: some View {
        Group {
            if let img = loader.image {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color.blue.opacity(0.24), Color.purple.opacity(0.24)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .onAppear {
            loader.load(urlString: urlString, refreshTick: refreshTick)
        }
        .onChange(of: refreshTick) { _, newTick in
            loader.load(urlString: urlString, refreshTick: newTick)
        }
        .onChange(of: urlString) { _, newURL in
            loader.load(urlString: newURL, refreshTick: refreshTick)
        }
    }
}

// MARK: - Live Graph Node ("line" | "area" | "bar" with Gradient Fill & Min/Max Labels)

private struct CustomWidgetGraphNodeView: View {
    let values: [Double]
    let style: String
    let accentColor: Color
    let showMinMax: Bool
    let unit: String
    let unitPosition: String?
    let fixedMin: Double?
    let fixedMax: Double?
    let scale: CGFloat
    @ObservedObject private var glassTheme = GlassThemeStore.shared

    private static let groupedIntFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    private static let groupedDecFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return f
    }()

    private var isPrefixUnit: Bool {
        if let explicit = unitPosition?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if explicit == "prefix" { return true }
            if explicit == "suffix" { return false }
        }
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        let currencyPrefixes = ["$", "€", "£", "¥", "₹", "₩", "A$", "US$", "CA$"]
        return currencyPrefixes.contains { u.hasPrefix($0) }
    }

    var body: some View {
        let pts = values.isEmpty ? [0.0, 0.0] : (values.count == 1 ? [values[0], values[0]] : values)
        let rawMin = fixedMin ?? (pts.min() ?? 0)
        let rawMax = fixedMax ?? (pts.max() ?? 100)
        let lo = min(rawMin, rawMax)
        let hi = max(lo + 1.0, rawMax)

        HStack(spacing: 6 * scale) {
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let h = max(1, geo.size.height)
                let padY: CGFloat = 4 * scale
                let plotH = max(4, h - padY * 2)

                ZStack {
                    // Subtle horizontal grid lines
                    Path { p in
                        for frac in [0.0, 0.5, 1.0] {
                            let y = padY + plotH * CGFloat(frac)
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                    }
                    .stroke(glassTheme.adaptiveForegroundColor.opacity(0.10), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))

                    if style == "bar" {
                        let count = pts.count
                        let gap: CGFloat = max(1.5, 2.5 * scale)
                        let barW = max(2, (w - gap * CGFloat(max(0, count - 1))) / CGFloat(max(1, count)))
                        HStack(alignment: .bottom, spacing: gap) {
                            ForEach(Array(pts.enumerated()), id: \.offset) { _, val in
                                let norm = CGFloat(min(1, max(0, (val - lo) / (hi - lo))))
                                RoundedRectangle(cornerRadius: max(1.5, barW * 0.35), style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [accentColor, accentColor.opacity(0.35)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: barW, height: max(3 * scale, plotH * norm))
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.vertical, padY)
                    } else {
                        let coords: [CGPoint] = pts.enumerated().map { idx, val in
                            let x = w * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
                            let norm = CGFloat(min(1, max(0, (val - lo) / (hi - lo))))
                            let y = padY + plotH * (1.0 - norm)
                            return CGPoint(x: x, y: y)
                        }

                        if style == "area" {
                            Path { p in
                                guard let first = coords.first, let last = coords.last else { return }
                                p.move(to: CGPoint(x: first.x, y: h - padY))
                                p.addLine(to: first)
                                for pt in coords.dropFirst() {
                                    p.addLine(to: pt)
                                }
                                p.addLine(to: CGPoint(x: last.x, y: h - padY))
                                p.closeSubpath()
                            }
                            .fill(
                                LinearGradient(
                                    colors: [accentColor.opacity(0.42), accentColor.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }

                        Path { p in
                            guard let first = coords.first else { return }
                            p.move(to: first)
                            for pt in coords.dropFirst() {
                                p.addLine(to: pt)
                            }
                        }
                        .stroke(
                            accentColor,
                            style: StrokeStyle(lineWidth: max(1.5, 2.0 * scale), lineCap: .round, lineJoin: .round)
                        )

                        if let last = coords.last {
                            Circle()
                                .fill(accentColor)
                                .frame(width: 5.5 * scale, height: 5.5 * scale)
                                .shadow(color: accentColor.opacity(0.85), radius: 4 * scale)
                                .position(last)
                        }
                    }
                }
            }

            if showMinMax {
                VStack(alignment: .trailing) {
                    Text(formatVal(hi))
                        .font(.system(size: max(8, 9 * scale), weight: .semibold).monospacedDigit())
                        .foregroundStyle(glassTheme.adaptiveSecondaryColor)
                    Spacer(minLength: 0)
                    Text(formatVal(lo))
                        .font(.system(size: max(8, 9 * scale), weight: .semibold).monospacedDigit())
                        .foregroundStyle(glassTheme.adaptiveSecondaryColor.opacity(0.75))
                }
                .frame(minWidth: 26 * scale, alignment: .trailing)
            }
        }
    }

    private func formatVal(_ v: Double) -> String {
        let useInt = abs(v) >= 10 || abs(v.rounded() - v) < 0.05
        let num: String
        if useInt {
            num = Self.groupedIntFormatter.string(from: NSNumber(value: v.rounded())) ?? String(format: "%.0f", v.rounded())
        } else {
            num = Self.groupedDecFormatter.string(from: NSNumber(value: v)) ?? String(format: "%.1f", v)
        }
        guard !unit.isEmpty else { return num }
        return isPrefixUnit ? "\(unit)\(num)" : "\(num)\(unit)"
    }
}

// MARK: - Custom Widget Inline Lyrics Node (Full WidgetPane Synced Lyrics Engine)

private struct CustomWidgetLyricsNodeView: View {
    @ObservedObject var mediaService: MediaControlService
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    let inactiveWeight: Font.Weight
    let tapToSeek: Bool

    private static let appleSpring = Animation.spring(response: 0.35, dampingFraction: 0.86)

    var body: some View {
        Group {
            if mediaService.track.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.45))
                    Text("Play music for live lyrics")
                        .font(.system(size: max(11, fontSize * 0.72), weight: .medium))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.55))
                }
            } else {
                switch mediaService.lyricsState {
                case .idle:
                    Text("Listening…")
                        .font(.system(size: max(12, fontSize * 0.78), weight: .medium))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.45))
                case .loading:
                    ProgressView().controlSize(.small).colorScheme(.dark)
                case .instrumental:
                    Text("Instrumental")
                        .font(.system(size: max(12, fontSize * 0.8), weight: .semibold))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.58))
                case .notFound:
                    Text("No lyrics available")
                        .font(.system(size: max(12, fontSize * 0.78), weight: .medium))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.5))
                case .plain(let lines):
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: lineSpacing) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: max(11, fontSize * 0.78), weight: inactiveWeight))
                                    .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.84))
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.vertical, 12)
                    }
                case .synced(let lines):
                    GeometryReader { geo in
                        let vPad = max(14, geo.size.height * 0.36)
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: false) {
                                LazyVStack(spacing: lineSpacing) {
                                    ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                                        let isActive = mediaService.activeLyricIndex == idx
                                        let distance = mediaService.activeLyricIndex.map { abs(idx - $0) } ?? idx
                                        Group {
                                            if isActive {
                                                ActiveLyricLineView(text: line.text, baseFontSize: fontSize)
                                            } else {
                                                Text(line.text)
                                                    .font(.system(size: max(11, fontSize * (distance == 1 ? 0.80 : 0.72)), weight: inactiveWeight))
                                                    .foregroundStyle(GlassThemeStore.shared.primaryTextColor)
                                                    .multilineTextAlignment(.center)
                                            }
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .frame(maxWidth: .infinity)
                                        .opacity(isActive ? 1.0 : (distance == 1 ? 0.48 : 0.28))
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            if tapToSeek {
                                                mediaService.seekToLyricLine(at: line.time, lineIndex: line.id)
                                            }
                                        }
                                        .id(line.id)
                                    }
                                }
                                .padding(.vertical, vPad)
                            }
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: .black, location: 0.16),
                                        .init(color: .black, location: 0.84),
                                        .init(color: .clear, location: 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .onAppear {
                                let target = mediaService.activeLyricIndex ?? 0
                                if lines.indices.contains(target) {
                                    proxy.scrollTo(lines[target].id, anchor: .center)
                                }
                            }
                            .onChange(of: mediaService.activeLyricIndex) { _, newIdx in
                                guard let newIdx, lines.indices.contains(newIdx) else { return }
                                withAnimation(Self.appleSpring) {
                                    proxy.scrollTo(lines[newIdx].id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Custom Widget Interactive Scrubber Node

private final class ScrubberDragState: ObservableObject {
    @Published var dragFrac: Double?
}

private struct CustomWidgetScrubberNodeView: View {
    @ObservedObject var mediaService: MediaControlService
    let fillColor: Color
    let trackColor: Color
    let barHeight: CGFloat
    let showTimes: Bool

    @StateObject private var dragState = ScrubberDragState()

    private var isPlaying: Bool {
        mediaService.effectiveIsPlaying && !mediaService.track.isEmpty
    }

    private func resolvedElapsed(at date: Date) -> TimeInterval {
        if let dragFrac = dragState.dragFrac, mediaService.track.duration > 0 {
            return dragFrac * mediaService.track.duration
        }
        return mediaService.liveInterpolatedElapsed(at: date)
    }

    private func resolvedProgress(at date: Date) -> Double {
        if let dragFrac = dragState.dragFrac { return dragFrac }
        guard mediaService.track.duration > 0 else { return 0 }
        return min(max(mediaService.liveInterpolatedElapsed(at: date) / mediaService.track.duration, 0), 1)
    }

    var body: some View {
        let _ = mediaService.seekRevision
        HStack(spacing: 8) {
            if showTimes {
                TimelineView(.periodic(from: .now, by: (isPlaying || dragState.dragFrac != nil) ? 0.25 : 3600.0)) { context in
                    Text(WidgetTokenContext.formatTime(resolvedElapsed(at: context.date)))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.60))
                        .frame(minWidth: 28, alignment: .trailing)
                }
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying && dragState.dragFrac == nil)) { context in
                    let p = resolvedProgress(at: context.date)
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(trackColor)
                            .frame(height: barHeight)
                        Capsule(style: .continuous)
                            .fill(fillColor)
                            .frame(width: max(barHeight, w * p), height: barHeight)
                    }
                    .drawingGroup()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            guard mediaService.track.duration > 0 else { return }
                            dragState.dragFrac = min(max(val.location.x / w, 0), 1)
                        }
                        .onEnded { val in
                            guard mediaService.track.duration > 0 else { return }
                            let f = min(max(val.location.x / w, 0), 1)
                            dragState.dragFrac = nil
                            mediaService.seek(to: f * mediaService.track.duration)
                        }
                )
            }
            .frame(height: max(12, barHeight + 8))

            if showTimes {
                Text(mediaService.track.duration > 0 ? WidgetTokenContext.formatTime(mediaService.track.duration) : "--:--")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.60))
                    .frame(minWidth: 28, alignment: .leading)
            }
        }
    }
}

// MARK: - Custom Widget Inline Input Node (Ask AI / Notes)

private struct CustomWidgetInputNodeView: View {
    @ObservedObject var stateStore: WidgetLocalStateStore
    @ObservedObject private var glassTheme = GlassThemeStore.shared
    let stateKey: String
    let placeholder: String
    let fontSize: CGFloat
    let multiline: Bool
    let onSubmit: () -> Void

    var body: some View {
        let binding = Binding<String>(
            get: { stateStore.get(stateKey) ?? "" },
            set: { stateStore.set(stateKey, value: $0) }
        )
        if multiline {
            ZStack(alignment: .topLeading) {
                if binding.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(.system(size: fontSize, weight: .regular))
                        .foregroundStyle(glassTheme.adaptiveSecondaryColor.opacity(0.65))
                        .padding(.top, 2)
                        .padding(.leading, 4)
                        .allowsHitTesting(false)
                }
                TextEditor(text: binding)
                    .font(.system(size: fontSize, weight: .regular))
                    .foregroundStyle(glassTheme.adaptiveForegroundColor)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                    .focusEffectDisabled(true)
            }
        } else {
            TextField(placeholder, text: binding)
                .textFieldStyle(.plain)
                .font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(glassTheme.adaptiveForegroundColor)
                .focusEffectDisabled(true)
                .onSubmit(onSubmit)
        }
    }
}

// MARK: - Custom Widget Desktop Panel Controller (with Grid Snapping & Quick-Action Pill)

@MainActor
final class CustomWidgetWindowController: NSObject, NSWindowDelegate {
    let id: String
    var definition: CustomWidgetDefinition
    let panel: DesktopWidgetWindow
    let stateStore: WidgetLocalStateStore

    private let mediaService: MediaControlService
    private let audioAnalyzer: AudioAnalyzerService
    private let metrics: SystemMetricsService
    private let weatherService: WeatherService
    private let systemData: SystemDataService
    private let aiService: AIService
    private let gridEngine: DesktopGridEngine
    private let pillController = WidgetQuickActionPillController()
    private let onOriginChanged: (String, CGPoint) -> Void
    private let onContextAction: (CustomWidgetContextAction, String) -> Void
    private let onResizePreset: (String, QuickPillSize) -> Void
    private var isProgrammaticMove = false
    private var isLockedState = false
    private var dragCheckTimer: Timer?
    private var isTrackingDrag = false
    private var saveWorkItem: DispatchWorkItem?
    private let shadowInset: CGFloat = 18
    private var layerObservers: DesktopLayer.ObserverTokens?

    enum CustomWidgetContextAction {
        case toggleLock
        case editInStudio
        case resetPosition
        case hide
        case delete
    }

    init(
        definition: CustomWidgetDefinition,
        mediaService: MediaControlService,
        audioAnalyzer: AudioAnalyzerService,
        metrics: SystemMetricsService,
        weatherService: WeatherService,
        systemData: SystemDataService,
        aiService: AIService,
        gridEngine: DesktopGridEngine,
        initialOrigin: CGPoint,
        isLocked: Bool,
        onOriginChanged: @escaping (String, CGPoint) -> Void,
        onContextAction: @escaping (CustomWidgetContextAction, String) -> Void,
        onResizePreset: @escaping (String, QuickPillSize) -> Void
    ) {
        self.id = definition.id
        self.definition = definition
        self.mediaService = mediaService
        self.audioAnalyzer = audioAnalyzer
        self.metrics = metrics
        self.weatherService = weatherService
        self.systemData = systemData
        self.aiService = aiService
        self.gridEngine = gridEngine
        self.isLockedState = isLocked
        self.stateStore = WidgetLocalStateStore(widgetID: definition.id, initial: definition.initialState)
        self.onOriginChanged = onOriginChanged
        self.onContextAction = onContextAction
        self.onResizePreset = onResizePreset

        let winSize = CGSize(
            width: max(60, definition.size.width) + 36,
            height: max(40, definition.size.height) + 36
        )
        let desktopLevel = DesktopLayer.level

        // Allow input widgets (like Ask AI) to accept typing while keeping normal widgets non-activating
        let hasInput = Self.containsInputNode(definition.root)
        let p: DesktopWidgetWindow = hasInput
            ? KeyableDesktopWindow(
                contentRect: NSRect(origin: initialOrigin, size: winSize),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            : DesktopWidgetWindow(
                contentRect: NSRect(origin: initialOrigin, size: winSize),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
        p.pinStrictlyToDesktop = true
        p.level = desktopLevel
        p.collectionBehavior = DesktopLayer.collectionBehavior
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.canHide = false
        p.isExcludedFromWindowsMenu = true
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.acceptsMouseMovedEvents = true
        self.panel = p

        super.init()
        p.delegate = self

        layerObservers = DesktopLayer.observeLayerEvents { [weak self] in
            self?.sendToDesktopLayer()
        }

        applyContent(definition, isLocked: isLocked)
        registerFrameInGrid()
    }

    deinit {
        layerObservers?.invalidate()
    }

    /// Re-pin to the desktop layer strictly behind every normal app window.
    func sendToDesktopLayer() {
        DesktopLayer.pinToDesktop(panel)
        DiagnosticsLogger.shared.logWindowState("Widget(\(id))(pin)", window: panel)
    }

    func diagnosticSummary() -> String {
        let f = panel.frame
        let belowNormal = panel.level.rawValue < NSWindow.Level.normal.rawValue
        return "Widget(\(id) / \(definition.name)): class=\(type(of: panel)) visible=\(panel.isVisible) level=\(panel.level.rawValue) belowNormal=\(belowNormal) isFloating=\(panel.isFloatingPanel) isKeyWindow=\(panel.isKeyWindow) hasKeyAppearance=\(panel.hasKeyAppearance) canBecomeKey=\(panel.canBecomeKey) frame=(\(Int(f.origin.x)),\(Int(f.origin.y)),\(Int(f.width))x\(Int(f.height)))"
    }

    private static func containsInputNode(_ node: WidgetNode) -> Bool {
        if node.type == "input" || node.type == "textfield" { return true }
        return node.children?.contains(where: containsInputNode) ?? false
    }

    func applyContent(_ def: CustomWidgetDefinition, isLocked: Bool) {
        self.definition = def
        self.isLockedState = isLocked
        if let initState = def.initialState {
            for (k, v) in initState where stateStore.get(k) == nil {
                stateStore.set(k, value: v)
            }
        }
        let winSize = CGSize(
            width: max(60, def.size.width) + shadowInset * 2,
            height: max(40, def.size.height) + shadowInset * 2
        )
        let view = CustomWidgetRendererView(
            definition: def,
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            metrics: metrics,
            weatherService: weatherService,
            systemData: systemData,
            stateStore: stateStore,
            aiService: aiService,
            showShadowPadding: true,
            onAutoHeightChanged: { [weak self] newHeight in
                guard let self, self.definition.isAutoSized else { return }
                let clampedH = min(max(newHeight, 80), 900)
                if abs(self.definition.size.height - clampedH) > 4 {
                    self.definition.size.height = Double(clampedH)
                    let targetWinH = clampedH + self.shadowInset * 2
                    let f = self.panel.frame
                    let newFrame = NSRect(x: f.minX, y: f.maxY - targetWinH, width: f.width, height: targetWinH)
                    self.isProgrammaticMove = true
                    self.panel.setFrame(newFrame, display: true, animate: false)
                    self.isProgrammaticMove = false
                    self.registerFrameInGrid()
                    self.pillController.updatePosition()
                }
            }
        )
        .contextMenu {
            Button("Edit JSON in Studio…") { [weak self] in
                guard let self else { return }
                self.onContextAction(.editInStudio, self.id)
            }
            Divider()
            Button(isLocked ? "Unlock Position" : "Lock Position") { [weak self] in
                guard let self else { return }
                self.onContextAction(.toggleLock, self.id)
            }
            Button("Reset Position") { [weak self] in
                guard let self else { return }
                self.onContextAction(.resetPosition, self.id)
            }
            Divider()
            Button("Hide Widget") { [weak self] in
                guard let self else { return }
                self.onContextAction(.hide, self.id)
            }
            Button("Remove Widget") { [weak self] in
                guard let self else { return }
                self.onContextAction(.delete, self.id)
            }
        }

        let host = HoverableWidgetHostingView(rootView: view.focusEffectDisabled(true))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.autoresizingMask = [.width, .height]
        host.frame = NSRect(origin: .zero, size: winSize)
        host.onHoverChange = { [weak self] hovering in
            guard let self else { return }
            if hovering {
                self.showPillIfUnlocked()
            } else {
                self.pillController.scheduleHide()
            }
        }
        host.onMouseDown = { [weak self] in
            self?.showPillIfUnlocked()
        }
        host.canDragWindow = { [weak self] in
            !(self?.isLockedState ?? true)
        }
        host.snapOrigin = { [weak self] raw in
            guard let self else { return raw }
            let result = self.gridEngine.snap(
                widgetID: self.id,
                proposedWindowOrigin: raw,
                windowSize: self.panel.frame.size,
                shadowInset: self.shadowInset
            )
            self.gridEngine.showGuides(result.guides, on: self.panel.screen)
            return result.origin
        }
        host.onDragEnd = { [weak self] in
            self?.finishDragWithSpringSnap()
        }
        panel.contentView = host

        // Keep the top-left corner fixed when the footprint changes.
        let oldFrame = panel.frame
        if abs(oldFrame.width - winSize.width) > 0.5 || abs(oldFrame.height - winSize.height) > 0.5 {
            var newFrame = NSRect(
                x: oldFrame.minX,
                y: oldFrame.maxY - winSize.height,
                width: winSize.width,
                height: winSize.height
            )
            if let vis = (panel.screen ?? NSScreen.main)?.visibleFrame {
                newFrame.origin.x = min(max(newFrame.origin.x, vis.minX - shadowInset), max(vis.minX - shadowInset, vis.maxX - newFrame.width + shadowInset))
                newFrame.origin.y = min(max(newFrame.origin.y, vis.minY - shadowInset), max(vis.minY - shadowInset, vis.maxY - newFrame.height + shadowInset))
            }
            isProgrammaticMove = true
            panel.setFrame(newFrame, display: true, animate: false)
            isProgrammaticMove = false
            onOriginChanged(id, newFrame.origin)
        }

        applyLock(isLocked)
        registerFrameInGrid()
        pillController.updatePosition()
    }

    func applyLock(_ locked: Bool) {
        isLockedState = locked
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = false
        if locked {
            pillController.hideImmediately()
        }
    }

    func setOrigin(_ origin: CGPoint) {
        isProgrammaticMove = true
        panel.setFrameOrigin(origin)
        isProgrammaticMove = false
        registerFrameInGrid()
        pillController.updatePosition()
    }

    func show() {
        panel.pinStrictlyToDesktop = true
        DesktopLayer.pinToDesktop(panel, forceOrderBack: false)
        panel.orderBack(nil)
        registerFrameInGrid()
        DesktopLayer.verifyBelowNormal(panel, context: "CustomWidget(\(id)).show")
        DiagnosticsLogger.shared.logWindowState("Widget(\(id))(show)", window: panel)
    }

    func hide() {
        pillController.hideImmediately()
        gridEngine.unregister(id: id)
        panel.orderOut(nil)
    }

    private func registerFrameInGrid() {
        let cardFrame = panel.frame.insetBy(dx: shadowInset, dy: shadowInset)
        gridEngine.register(id: id, visualFrame: cardFrame)
    }

    private func showPillIfUnlocked() {
        guard !isLockedState, panel.isVisible else { return }
        pillController.show(
            attachedTo: panel,
            shadowInset: shadowInset,
            actions: QuickActionPillActions(
                currentSize: .size2x2,
                showSizePresets: false,
                showEditButton: true,
                showEditJSON: true,
                editLabel: "Edit JSON in Studio",
                onSelectSize: nil,
                onEdit: { [weak self] in
                    guard let self else { return }
                    self.onContextAction(.editInStudio, self.id)
                },
                onLock: { [weak self] in
                    guard let self else { return }
                    self.onContextAction(.toggleLock, self.id)
                },
                onRemove: { [weak self] in
                    guard let self else { return }
                    self.onContextAction(.delete, self.id)
                }
            )
        )
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove else { return }
        let origin = panel.frame.origin
        registerFrameInGrid()
        pillController.updatePosition()
        startDragMonitor()

        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.onOriginChanged(self.id, origin)
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func startDragMonitor() {
        guard !isTrackingDrag else { return }
        isTrackingDrag = true
        dragCheckTimer?.invalidate()
        dragCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] t in
            Task { @MainActor [weak self] in
                guard let self else { t.invalidate(); return }
                if (NSEvent.pressedMouseButtons & 1) == 0 {
                    t.invalidate()
                    self.dragCheckTimer = nil
                    self.isTrackingDrag = false
                    self.finishDragWithSpringSnap()
                }
            }
        }
    }

    private func finishDragWithSpringSnap() {
        defer { gridEngine.endDrag(widgetID: id) }
        let result = gridEngine.snap(
            widgetID: id,
            proposedWindowOrigin: panel.frame.origin,
            windowSize: panel.frame.size,
            shadowInset: shadowInset
        )
        gridEngine.showGuides(result.guides, on: panel.screen)
        isProgrammaticMove = true
        gridEngine.animateSpringSettle(window: panel, to: result.origin) { [weak self] in
            guard let self else { return }
            self.isProgrammaticMove = false
            self.onOriginChanged(self.id, self.panel.frame.origin)
            self.registerFrameInGrid()
            self.pillController.updatePosition()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                self?.gridEngine.hideGuides()
            }
        }
    }
}

final class KeyableDesktopWindow: DesktopWidgetWindow {
    private var checkingRealKeyForActivation = false

    override var canBecomeKey: Bool { true }

    /// Always report true to macOS 26 glass rendering while allowing genuine makeKey() on click.
    override var isKeyWindow: Bool {
        if checkingRealKeyForActivation {
            return super.isKeyWindow
        }
        return true
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            checkingRealKeyForActivation = true
            if !super.isKeyWindow {
                makeKey()
                level = DesktopLayer.level
                orderBack(nil)
            }
            checkingRealKeyForActivation = false
        }
        super.sendEvent(event)
    }
}

final class HoverableWidgetHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChange: ((Bool) -> Void)?
    var onMouseDown: (() -> Void)?
    var canDragWindow: (() -> Bool)?
    var snapOrigin: ((CGPoint) -> CGPoint)?
    var onDragEnd: (() -> Void)?
    private var hoverArea: NSTrackingArea?
    private var dragStartMouse: CGPoint = .zero
    private var dragStartOrigin: CGPoint = .zero
    private var isDraggingWindow = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set { }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, canDragWindow?() ?? false else {
            super.mouseDragged(with: event)
            return
        }
        let current = NSEvent.mouseLocation
        if !isDraggingWindow {
            if hypot(current.x - dragStartMouse.x, current.y - dragStartMouse.y) > 4 {
                isDraggingWindow = true
                dragStartOrigin = window.frame.origin
            } else {
                super.mouseDragged(with: event)
                return
            }
        }
        let raw = CGPoint(
            x: dragStartOrigin.x + current.x - dragStartMouse.x,
            y: dragStartOrigin.y + current.y - dragStartMouse.y
        )
        window.setFrameOrigin(snapOrigin?(raw) ?? raw)
    }

    override func mouseUp(with event: NSEvent) {
        if isDraggingWindow {
            isDraggingWindow = false
            onDragEnd?()
            return
        }
        super.mouseUp(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
        super.mouseEntered(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
        super.mouseExited(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartMouse = NSEvent.mouseLocation
        isDraggingWindow = false
        onMouseDown?()
        super.mouseDown(with: event)
    }
}

// MARK: - Custom Widget Manager (Persistence + Lifecycle)

@MainActor
final class CustomWidgetManager: ObservableObject {
    @Published private(set) var definitions: [CustomWidgetDefinition] = []
    @Published private(set) var rawJSONByID: [String: String] = [:]

    var onWidgetsChanged: (() -> Void)?
    var onOpenStudioRequested: ((String?) -> Void)?

    let mediaService: MediaControlService
    let audioAnalyzer: AudioAnalyzerService
    let metrics = SystemMetricsService()
    let weatherService: WeatherService
    let systemData: SystemDataService
    let aiService: AIService
    let gridEngine: DesktopGridEngine

    private let defaults: UserDefaults
    private var controllers: [String: CustomWidgetWindowController] = [:]
    private var previewStateStores: [String: WidgetLocalStateStore] = [:]
    private let userCustomIDsKey = "customWidget.userCreatedIDs"
    @Published private(set) var userCustomIDs: Set<String> = []
    let storageDirectory: URL

    /// Only the user's own custom widgets (excludes unmodified built-in gallery templates).
    var userCustomDefinitions: [CustomWidgetDefinition] {
        definitions.filter { def in
            userCustomIDs.contains(def.id) || !CustomWidgetTemplates.builtInIDs.contains(def.id)
        }
    }

    var allWidgetsHidden: Bool {
        definitions.allSatisfy { !isVisible($0.id) }
    }

    var allWidgetsLocked: Bool {
        !definitions.isEmpty && definitions.allSatisfy { isLocked($0.id) }
    }

    func setAllVisible(_ visible: Bool) {
        for def in definitions {
            setVisible(visible, for: def.id)
        }
    }

    func setAllLocked(_ locked: Bool) {
        for def in definitions {
            setLocked(locked, for: def.id)
        }
    }

    func diagnosticWindowSnapshots() -> [String] {
        controllers.values
            .sorted { $0.id < $1.id }
            .map { $0.diagnosticSummary() }
    }

    init(
        mediaService: MediaControlService,
        audioAnalyzer: AudioAnalyzerService,
        weatherService: WeatherService,
        systemData: SystemDataService,
        aiService: AIService,
        gridEngine: DesktopGridEngine,
        defaults: UserDefaults = .standard
    ) {
        self.mediaService = mediaService
        self.audioAnalyzer = audioAnalyzer
        self.weatherService = weatherService
        self.systemData = systemData
        self.aiService = aiService
        self.gridEngine = gridEngine
        self.defaults = defaults

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let newDir = appSupport
            .appendingPathComponent("WidgetPane", isDirectory: true)
            .appendingPathComponent("CustomWidgets", isDirectory: true)
        let legacyDir = appSupport
            .appendingPathComponent("GlassWall", isDirectory: true)
            .appendingPathComponent("CustomWidgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: newDir, withIntermediateDirectories: true)
        // One-time seamless migration of any legacy GlassWall custom widgets
        if let legacyFiles = try? FileManager.default.contentsOfDirectory(at: legacyDir, includingPropertiesForKeys: nil) {
            for file in legacyFiles where file.pathExtension.lowercased() == "json" {
                let dst = newDir.appendingPathComponent(file.lastPathComponent)
                if !FileManager.default.fileExists(atPath: dst.path) {
                    try? FileManager.default.copyItem(at: file, to: dst)
                }
            }
        }
        self.storageDirectory = newDir
        if let savedIDs = defaults.stringArray(forKey: userCustomIDsKey) {
            self.userCustomIDs = Set(savedIDs)
        }
    }

    func start() {
        metrics.start()
        loadAllFromDisk()
    }

    func shutdown() {
        metrics.stop()
        controllers.values.forEach { $0.hide() }
        controllers.removeAll()
    }

    func repinAllToDesktopLayer() {
        controllers.values.forEach { $0.sendToDesktopLayer() }
    }

    func stateStore(for id: String, initial: [String: String]? = nil) -> WidgetLocalStateStore {
        if let ctrl = controllers[id] {
            return ctrl.stateStore
        }
        if let existing = previewStateStores[id] {
            return existing
        }
        let store = WidgetLocalStateStore(widgetID: id, initial: initial, defaults: defaults)
        previewStateStores[id] = store
        return store
    }

    // MARK: - Persistence Keys

    private func visibleKey(_ id: String) -> String { "customWidget.\(id).visible" }
    private func lockedKey(_ id: String) -> String { "customWidget.\(id).locked" }
    private func hasPosKey(_ id: String) -> String { "customWidget.\(id).hasPosition" }
    private func originXKey(_ id: String) -> String { "customWidget.\(id).originX" }
    private func originYKey(_ id: String) -> String { "customWidget.\(id).originY" }

    func isVisible(_ id: String) -> Bool {
        if defaults.object(forKey: visibleKey(id)) == nil { return true }
        return defaults.bool(forKey: visibleKey(id))
    }

    func isLocked(_ id: String) -> Bool {
        defaults.bool(forKey: lockedKey(id))
    }

    func savedOrigin(_ id: String) -> CGPoint? {
        guard defaults.bool(forKey: hasPosKey(id)) else { return nil }
        return CGPoint(
            x: defaults.double(forKey: originXKey(id)),
            y: defaults.double(forKey: originYKey(id))
        )
    }

    func controllerFrame(for id: String) -> CGRect? {
        controllers[id]?.panel.frame.insetBy(dx: 18, dy: 18)
    }

    func setOriginFromCanvas(id: String, origin: CGPoint) {
        saveOrigin(id, origin: origin)
        controllers[id]?.setOrigin(origin)
    }

    private func defaultOrigin(index: Int, size: WidgetDimensions) -> CGPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let offset = CGFloat(index % 6) * 32
        let x = visible.minX + 32 + offset
        let y = visible.maxY - CGFloat(size.height) - 72 - offset
        return CGPoint(x: round(x), y: round(y))
    }

    private func saveOrigin(_ id: String, origin: CGPoint) {
        defaults.set(true, forKey: hasPosKey(id))
        defaults.set(origin.x, forKey: originXKey(id))
        defaults.set(origin.y, forKey: originYKey(id))
    }

    // MARK: - CRUD

    func loadAllFromDisk() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: storageDirectory, includingPropertiesForKeys: nil) else {
            return
        }

        var loadedDefs: [CustomWidgetDefinition] = []
        var loadedRaw: [String: String] = [:]
        let decoder = JSONDecoder()

        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let def = try? decoder.decode(CustomWidgetDefinition.self, from: data),
                  let raw = String(data: data, encoding: .utf8) else {
                continue
            }
            loadedDefs.append(def.normalizedToGrid())
            loadedRaw[def.id] = raw
        }

        loadedDefs.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        self.definitions = loadedDefs
        self.rawJSONByID = loadedRaw

        for (idx, def) in loadedDefs.enumerated() {
            spawnOrUpdate(def, indexHint: idx)
        }
        onWidgetsChanged?()
    }

    @discardableResult
    func saveAndSpawn(jsonString: String, markAsUserCustom: Bool = false) throws -> CustomWidgetDefinition {
        guard let data = jsonString.data(using: .utf8) else {
            throw NSError(domain: "CustomWidget", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 text."])
        }
        let def = try JSONDecoder().decode(CustomWidgetDefinition.self, from: data)
        guard !def.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "CustomWidget", code: 2, userInfo: [NSLocalizedDescriptionKey: "Widget 'id' cannot be empty."])
        }

        let safeID = def.id.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        var sanitized = def.normalizedToGrid()
        sanitized.id = safeID

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let prettyData = try encoder.encode(sanitized)
        let fileURL = storageDirectory.appendingPathComponent("\(safeID).json")
        try prettyData.write(to: fileURL, options: .atomic)

        if let idx = definitions.firstIndex(where: { $0.id == safeID }) {
            definitions[idx] = sanitized
        } else {
            definitions.append(sanitized)
            definitions.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        rawJSONByID[safeID] = String(data: prettyData, encoding: .utf8) ?? jsonString
        defaults.set(true, forKey: visibleKey(safeID))

        if markAsUserCustom || !CustomWidgetTemplates.builtInIDs.contains(safeID) {
            userCustomIDs.insert(safeID)
            defaults.set(Array(userCustomIDs), forKey: userCustomIDsKey)
        }

        spawnOrUpdate(sanitized, indexHint: definitions.count - 1)
        DiagnosticsLogger.shared.log("WIDGET", "Spawned '\(sanitized.name)' (id=\(safeID), userCustom=\(markAsUserCustom), size=\(Int(sanitized.size.width))x\(Int(sanitized.size.height)))")
        onWidgetsChanged?()
        return sanitized
    }

    func resizePreset(for id: String, preset: QuickPillSize) {
        // Custom JSON widgets strictly use their JSON width & height (no preset resizing).
        _ = (id, preset)
    }

    func deleteWidget(id: String) {
        if let ctrl = controllers.removeValue(forKey: id) {
            ctrl.hide()
        }
        gridEngine.unregister(id: id)
        let fileURL = storageDirectory.appendingPathComponent("\(id).json")
        try? FileManager.default.removeItem(at: fileURL)
        definitions.removeAll { $0.id == id }
        rawJSONByID.removeValue(forKey: id)
        if userCustomIDs.remove(id) != nil {
            defaults.set(Array(userCustomIDs), forKey: userCustomIDsKey)
        }
        DiagnosticsLogger.shared.log("WIDGET", "Deleted widget id=\(id)")
        defaults.removeObject(forKey: visibleKey(id))
        defaults.removeObject(forKey: lockedKey(id))
        defaults.removeObject(forKey: hasPosKey(id))
        defaults.removeObject(forKey: originXKey(id))
        defaults.removeObject(forKey: originYKey(id))
        onWidgetsChanged?()
    }

    func setVisible(_ visible: Bool, for id: String) {
        defaults.set(visible, forKey: visibleKey(id))
        if visible {
            if let def = definitions.first(where: { $0.id == id }) {
                spawnOrUpdate(def, indexHint: 0)
            }
        } else {
            controllers[id]?.hide()
        }
        onWidgetsChanged?()
    }

    func setLocked(_ locked: Bool, for id: String) {
        defaults.set(locked, forKey: lockedKey(id))
        controllers[id]?.applyLock(locked)
        onWidgetsChanged?()
    }

    func resetPosition(for id: String) {
        guard let idx = definitions.firstIndex(where: { $0.id == id }) else { return }
        let def = definitions[idx]
        let origin = defaultOrigin(index: idx, size: def.size)
        saveOrigin(id, origin: origin)
        controllers[id]?.setOrigin(origin)
    }

    func openStudio(editing widgetID: String? = nil) {
        onOpenStudioRequested?(widgetID)
    }

    private func spawnOrUpdate(_ def: CustomWidgetDefinition, indexHint: Int) {
        let locked = isLocked(def.id)
        let visible = isVisible(def.id)

        if let existing = controllers[def.id] {
            existing.applyContent(def, isLocked: locked)
            if visible {
                existing.show()
            } else {
                existing.hide()
            }
            return
        }

        let origin = savedOrigin(def.id) ?? defaultOrigin(index: indexHint, size: def.size)
        let ctrl = CustomWidgetWindowController(
            definition: def,
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            metrics: metrics,
            weatherService: weatherService,
            systemData: systemData,
            aiService: aiService,
            gridEngine: gridEngine,
            initialOrigin: origin,
            isLocked: locked,
            onOriginChanged: { [weak self] id, pt in
                self?.saveOrigin(id, origin: pt)
            },
            onContextAction: { [weak self] action, id in
                guard let self else { return }
                switch action {
                case .toggleLock:
                    self.setLocked(!self.isLocked(id), for: id)
                case .editInStudio:
                    self.openStudio(editing: id)
                case .resetPosition:
                    self.resetPosition(for: id)
                case .hide:
                    self.setVisible(false, for: id)
                case .delete:
                    self.deleteWidget(id: id)
                }
            },
            onResizePreset: { [weak self] id, preset in
                self?.resizePreset(for: id, preset: preset)
            }
        )
        controllers[def.id] = ctrl
        if visible {
            ctrl.show()
        }
    }
}
