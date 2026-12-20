import Foundation
import AppKit

enum WidgetSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case size1x1 = "1x1"
    case size2x1 = "2x1"
    case size2x2 = "2x2"
    case size3x1 = "3x1"
    case size3x2 = "3x2"
    case size3x3 = "3x3"
    case size4x3 = "4x3"

    var id: String { rawValue }

    /// Backward-compatible aliases for legacy references.
    static let small: WidgetSize = .size2x1
    static let medium: WidgetSize = .size2x2
    static let large: WidgetSize = .size3x2
    static let extraLarge: WidgetSize = .size4x3

    static func fromStored(_ raw: String) -> WidgetSize {
        if let direct = WidgetSize(rawValue: raw) { return direct }
        switch raw {
        case "small": return .size2x1
        case "medium": return .size2x2
        case "large": return .size3x2
        case "extraLarge": return .size4x3
        default: return .size3x2
        }
    }

    var displayName: String { gridLabel }

    var gridLabel: String {
        switch self {
        case .size1x1: return "1×1"
        case .size2x1: return "2×1"
        case .size2x2: return "2×2"
        case .size3x1: return "3×1"
        case .size3x2: return "3×2"
        case .size3x3: return "3×3"
        case .size4x3: return "4×3"
        }
    }

    var menuLabel: String {
        let s = cardSize
        return "\(gridLabel) (\(Int(s.width))×\(Int(s.height)))"
    }

    /// Card content size (excluding transparent shadow padding).
    var cardSize: CGSize {
        switch self {
        case .size1x1: return GridFootprint.size1x1 // 160 x 160
        case .size2x1: return GridFootprint.size2x1 // 336 x 160
        case .size2x2: return GridFootprint.size2x2 // 336 x 336
        case .size3x1: return GridFootprint.size3x1 // 512 x 160
        case .size3x2: return GridFootprint.size3x2 // 512 x 336
        case .size3x3: return GridFootprint.size3x3 // 512 x 512
        case .size4x3: return GridFootprint.size4x3 // 688 x 512
        }
    }

    static let windowShadowInset: CGFloat = 24

    var windowSize: CGSize {
        let inset = Self.windowShadowInset * 2
        return CGSize(width: cardSize.width + inset, height: cardSize.height + inset)
    }

    var cornerRadius: CGFloat {
        switch self {
        case .size1x1: return 24
        case .size2x1, .size3x1: return 26
        case .size2x2, .size3x2: return 28
        case .size3x3, .size4x3: return 30
        }
    }

    var visibleLyricLines: Int {
        switch self {
        case .size1x1, .size2x1: return 0
        case .size3x1: return 1
        case .size2x2: return 4
        case .size3x2: return 5
        case .size3x3: return 7
        case .size4x3: return 9
        }
    }
}

enum VisualizerSensitivity: String, CaseIterable, Identifiable, Sendable {
    case calm
    case balanced
    case reactive
    case hyper

    var id: String { rawValue }

    var menuLabel: String {
        switch self {
        case .calm: return "Calm (0.6×)"
        case .balanced: return "Balanced (1.0×)"
        case .reactive: return "Reactive (1.5×)"
        case .hyper: return "Hyper (2.2×)"
        }
    }

    var gain: Float {
        switch self {
        case .calm: return 0.6
        case .balanced: return 1.0
        case .reactive: return 1.5
        case .hyper: return 2.2
        }
    }

    /// Faster attack gives punchier kicks; decay controls smoothness.
    var attackRate: Float {
        switch self {
        case .calm: return 0.30
        case .balanced: return 0.52
        case .reactive: return 0.74
        case .hyper: return 0.90
        }
    }

    var decayRate: Float {
        switch self {
        case .calm: return 0.13
        case .balanced: return 0.21
        case .reactive: return 0.28
        case .hyper: return 0.38
        }
    }
}

enum VisualizerBarCount: Int, CaseIterable, Identifiable, Sendable {
    case compact = 8
    case standard = 14
    case wide = 22
    case ultra = 32

    var id: Int { rawValue }

    var menuLabel: String {
        switch self {
        case .compact: return "Compact (8)"
        case .standard: return "Default (14)"
        case .wide: return "Wide (22)"
        case .ultra: return "Ultra (32)"
        }
    }
}

struct NowPlayingTrack: Equatable, Sendable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var duration: TimeInterval = 0
    var elapsedTime: TimeInterval = 0
    var playbackRate: Double = 0
    var isPlaying: Bool = false
    var bundleIdentifier: String?
    var parentBundleIdentifier: String?
    var artworkData: Data?
    var artworkMimeType: String?

    var isEmpty: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var songKey: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let al = album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(t)|\(a)|\(al)"
    }

    var effectiveBundleIdentifier: String? {
        if let parent = parentBundleIdentifier, !parent.isEmpty {
            return parent
        }
        if let id = bundleIdentifier, !id.isEmpty {
            return id
        }
        return nil
    }
}

struct LyricLine: Identifiable, Equatable, Sendable {
    let id: Int
    let time: TimeInterval
    let text: String
}

enum LyricsState: Equatable, Sendable {
    case idle
    case loading
    case synced([LyricLine])
    case plain([String])
    case instrumental
    case notFound
}

struct LyricsLookupResult: Equatable, Sendable {
    let state: LyricsState
    let officialDuration: TimeInterval?
    let matchedViaAI: Bool
}

struct ControlButtonFrame: Equatable {
    let id: String
    let rect: CGRect
}

struct LyricLineFrame: Equatable, Sendable {
    let id: Int
    let time: TimeInterval
    let rect: CGRect
}

enum MediaControlAction: String, Sendable {
    case togglePlayPause = "toggle-play-pause"
    case nextTrack = "next-track"
    case previousTrack = "previous-track"
}
