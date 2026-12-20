import Foundation
import AppKit
import Combine

@MainActor
final class SettingsStore: ObservableObject {
    static let musicWidgetID = "music_lyrics"

    private enum Keys {
        static let visible = "widget.music_lyrics.visible"
        static let hideWhenIdle = "widget.music_lyrics.hideWhenNoMusicPlaying"
        static let size = "widget.music_lyrics.size"
        static let locked = "widget.music_lyrics.locked"
        static let visualizer = "widget.music_lyrics.showVisualizer"
        static let visualizerSensitivity = "widget.music_lyrics.visualizerSensitivity"
        static let visualizerBarCount = "widget.music_lyrics.visualizerBarCount"
        static let smartLyricsFinder = "widget.music_lyrics.smartLyricsFinderEnabled"
        static let originX = "widget.music_lyrics.originX"
        static let originY = "widget.music_lyrics.originY"
        static let hasPosition = "widget.music_lyrics.hasPosition"
        static let weatherManualCity = "weather.manualCity"
        static let weatherUseCelsius = "weather.useCelsius"
        static let gridSnapEnabled = "desktop.gridSnapEnabled"
        static let openAIAPIKey = "ai.openAIAPIKey"
        static let openAIModel = "ai.openAIModel"
        static let canvasUseWallpaper = "app.canvasUseWallpaper"
        static let photoFolderPath = "photos.defaultFolder"
        static let hiddenModeHideDockIcon = "app.hiddenMode.hideDockIcon"
        static let launchAtLoginEnabled = "app.launchAtLogin.enabled"
        static let startInBackgroundAtLogin = "app.launchAtLogin.startInBackground"
    }

    private let defaults: UserDefaults

    @Published var isMusicWidgetVisible: Bool {
        didSet {
            defaults.set(isMusicWidgetVisible, forKey: Keys.visible)
            onVisibilityChanged?(isMusicWidgetVisible)
        }
    }

    @Published var hideMusicWidgetWhenIdle: Bool {
        didSet {
            defaults.set(hideMusicWidgetWhenIdle, forKey: Keys.hideWhenIdle)
            onHideWhenIdleChanged?(hideMusicWidgetWhenIdle)
        }
    }

    /// Runtime-only status indicating whether the Music & Lyrics widget is currently auto-hidden
    /// because `hideMusicWidgetWhenIdle` is enabled and no song is playing.
    @Published var isMusicWidgetAutoHiddenForIdle: Bool = false

    @Published var musicWidgetSize: WidgetSize {
        didSet {
            defaults.set(musicWidgetSize.rawValue, forKey: Keys.size)
            onSizeChanged?(musicWidgetSize)
        }
    }

    @Published var isPositionLocked: Bool {
        didSet {
            defaults.set(isPositionLocked, forKey: Keys.locked)
            onLockChanged?(isPositionLocked)
        }
    }

    @Published var showVisualizer: Bool {
        didSet {
            defaults.set(showVisualizer, forKey: Keys.visualizer)
            onVisualizerSettingsChanged?()
        }
    }

    @Published var visualizerSensitivity: VisualizerSensitivity {
        didSet {
            defaults.set(visualizerSensitivity.rawValue, forKey: Keys.visualizerSensitivity)
            onVisualizerSettingsChanged?()
        }
    }

    @Published var visualizerBarCount: VisualizerBarCount {
        didSet {
            defaults.set(visualizerBarCount.rawValue, forKey: Keys.visualizerBarCount)
            onVisualizerSettingsChanged?()
        }
    }

    @Published var smartLyricsFinderEnabled: Bool {
        didSet {
            defaults.set(smartLyricsFinderEnabled, forKey: Keys.smartLyricsFinder)
            onSmartLyricsFinderChanged?(smartLyricsFinderEnabled)
        }
    }

    @Published var weatherManualCity: String {
        didSet {
            defaults.set(weatherManualCity, forKey: Keys.weatherManualCity)
            onWeatherSettingsChanged?()
        }
    }

    @Published var weatherUseCelsius: Bool {
        didSet {
            defaults.set(weatherUseCelsius, forKey: Keys.weatherUseCelsius)
            onWeatherSettingsChanged?()
        }
    }

    @Published var gridSnapEnabled: Bool {
        didSet {
            defaults.set(gridSnapEnabled, forKey: Keys.gridSnapEnabled)
        }
    }

    @Published var openAIAPIKey: String {
        didSet {
            defaults.set(openAIAPIKey, forKey: Keys.openAIAPIKey)
        }
    }

    @Published var openAIModel: String {
        didSet {
            defaults.set(openAIModel, forKey: Keys.openAIModel)
        }
    }

    @Published var canvasUseWallpaper: Bool {
        didSet {
            defaults.set(canvasUseWallpaper, forKey: Keys.canvasUseWallpaper)
        }
    }

    @Published var photoFolderPath: String {
        didSet {
            defaults.set(photoFolderPath, forKey: Keys.photoFolderPath)
        }
    }

    @Published var isHiddenModeEnabled: Bool {
        didSet {
            defaults.set(isHiddenModeEnabled, forKey: Keys.hiddenModeHideDockIcon)
            onHiddenModeChanged?(isHiddenModeEnabled)
        }
    }

    @Published var launchAtLoginEnabled: Bool {
        didSet {
            defaults.set(launchAtLoginEnabled, forKey: Keys.launchAtLoginEnabled)
            onLaunchAtLoginSettingsChanged?()
        }
    }

    @Published var startInBackgroundAtLogin: Bool {
        didSet {
            defaults.set(startInBackgroundAtLogin, forKey: Keys.startInBackgroundAtLogin)
            onLaunchAtLoginSettingsChanged?()
        }
    }

    var onVisibilityChanged: ((Bool) -> Void)?
    var onHideWhenIdleChanged: ((Bool) -> Void)?
    var onHiddenModeChanged: ((Bool) -> Void)?
    var onLaunchAtLoginSettingsChanged: (() -> Void)?
    var onSizeChanged: ((WidgetSize) -> Void)?
    var onLockChanged: ((Bool) -> Void)?
    var onVisualizerSettingsChanged: (() -> Void)?
    var onSmartLyricsFinderChanged: ((Bool) -> Void)?
    var onWeatherSettingsChanged: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.object(forKey: Keys.visible) == nil {
            self.isMusicWidgetVisible = true
        } else {
            self.isMusicWidgetVisible = defaults.bool(forKey: Keys.visible)
        }

        self.hideMusicWidgetWhenIdle = defaults.bool(forKey: Keys.hideWhenIdle)

        if let rawSize = defaults.string(forKey: Keys.size) {
            self.musicWidgetSize = WidgetSize.fromStored(rawSize)
        } else {
            self.musicWidgetSize = .size3x2
        }

        self.isPositionLocked = defaults.bool(forKey: Keys.locked)

        if defaults.object(forKey: Keys.visualizer) == nil {
            self.showVisualizer = true
        } else {
            self.showVisualizer = defaults.bool(forKey: Keys.visualizer)
        }

        if let rawSens = defaults.string(forKey: Keys.visualizerSensitivity),
           let parsedSens = VisualizerSensitivity(rawValue: rawSens) {
            self.visualizerSensitivity = parsedSens
        } else {
            self.visualizerSensitivity = .balanced
        }

        if defaults.object(forKey: Keys.visualizerBarCount) != nil,
           let parsedBars = VisualizerBarCount(rawValue: defaults.integer(forKey: Keys.visualizerBarCount)) {
            self.visualizerBarCount = parsedBars
        } else {
            self.visualizerBarCount = .standard
        }

        if defaults.object(forKey: Keys.smartLyricsFinder) == nil {
            self.smartLyricsFinderEnabled = true
        } else {
            self.smartLyricsFinderEnabled = defaults.bool(forKey: Keys.smartLyricsFinder)
        }

        self.weatherManualCity = defaults.string(forKey: Keys.weatherManualCity) ?? "Sydney"

        if defaults.object(forKey: Keys.weatherUseCelsius) == nil {
            self.weatherUseCelsius = Locale.current.measurementSystem != .us
        } else {
            self.weatherUseCelsius = defaults.bool(forKey: Keys.weatherUseCelsius)
        }

        if defaults.object(forKey: Keys.gridSnapEnabled) == nil {
            self.gridSnapEnabled = true
        } else {
            self.gridSnapEnabled = defaults.bool(forKey: Keys.gridSnapEnabled)
        }

        self.openAIAPIKey = defaults.string(forKey: Keys.openAIAPIKey) ?? ""
        self.openAIModel = defaults.string(forKey: Keys.openAIModel) ?? "gpt-4o-mini"

        if defaults.object(forKey: Keys.canvasUseWallpaper) == nil {
            self.canvasUseWallpaper = true
        } else {
            self.canvasUseWallpaper = defaults.bool(forKey: Keys.canvasUseWallpaper)
        }

        self.photoFolderPath = defaults.string(forKey: Keys.photoFolderPath) ?? "~/Pictures"
        self.isHiddenModeEnabled = defaults.bool(forKey: Keys.hiddenModeHideDockIcon)

        if defaults.object(forKey: Keys.launchAtLoginEnabled) == nil {
            self.launchAtLoginEnabled = true
        } else {
            self.launchAtLoginEnabled = defaults.bool(forKey: Keys.launchAtLoginEnabled)
        }

        if defaults.object(forKey: Keys.startInBackgroundAtLogin) == nil {
            self.startInBackgroundAtLogin = true
        } else {
            self.startInBackgroundAtLogin = defaults.bool(forKey: Keys.startInBackgroundAtLogin)
        }
    }

    var savedOrigin: CGPoint? {
        guard defaults.bool(forKey: Keys.hasPosition) else { return nil }
        return CGPoint(
            x: defaults.double(forKey: Keys.originX),
            y: defaults.double(forKey: Keys.originY)
        )
    }

    func saveOrigin(_ origin: CGPoint) {
        defaults.set(origin.x, forKey: Keys.originX)
        defaults.set(origin.y, forKey: Keys.originY)
        defaults.set(true, forKey: Keys.hasPosition)
    }

    func clearSavedOrigin() {
        defaults.set(false, forKey: Keys.hasPosition)
        defaults.removeObject(forKey: Keys.originX)
        defaults.removeObject(forKey: Keys.originY)
    }

    func defaultOrigin(for size: WidgetSize) -> CGPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let winSize = size.windowSize
        let margin: CGFloat = 28
        let x = visibleFrame.maxX - winSize.width - margin + WidgetSize.windowShadowInset
        let y = visibleFrame.maxY - winSize.height - margin + WidgetSize.windowShadowInset
        return CGPoint(x: round(x), y: round(y))
    }

    func clampedOrigin(_ origin: CGPoint, for size: WidgetSize) -> CGPoint {
        let winSize = size.windowSize
        let candidateRect = NSRect(origin: origin, size: winSize)

        let targetScreen = NSScreen.screens.first(where: { $0.frame.intersects(candidateRect) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screenFrame = targetScreen?.frame else { return origin }

        let inset = WidgetSize.windowShadowInset
        let minX = screenFrame.minX - inset
        let maxX = screenFrame.maxX - winSize.width + inset
        let minY = screenFrame.minY - inset
        let maxY = screenFrame.maxY - winSize.height + inset

        let clampedX = min(max(origin.x, minX), max(minX, maxX))
        let clampedY = min(max(origin.y, minY), max(minY, maxY))
        return CGPoint(x: round(clampedX), y: round(clampedY))
    }
}
