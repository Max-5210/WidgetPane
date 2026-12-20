import Foundation
import SwiftUI
import AppKit
import Combine

// MARK: - Built-In Stock Widget Catalog (31 Native 7-Size Widgets + Native Music Lyrics = 32 Total)

enum StockWidgetKind: String, CaseIterable, Identifiable, Codable, Sendable {
    // Music
    case miniNowPlaying = "mini-now-playing-pill"

    // Weather & Clocks
    case liveWeather = "live-weather"
    case hourlyWeather = "hourly-weather-uv-wind"
    case analogDigitalClock = "analog-digital-clock"
    case minimalDeskClock = "minimal-desk-clock"
    case worldClock = "world-clock-3-cities"
    case sunArcProgress = "day-progress-sun-arc"
    case photoFrame = "photo-frame"

    // System & Controls
    case gpuCpuGraphs = "gpu-cpu-telemetry-graphs"
    case batteryPower = "battery-power-monitor"
    case systemVitals = "system-vitals-rings"
    case networkDisk = "network-disk-monitor"
    case wifiBluetooth = "wifi-bluetooth-controls"
    case frequentApps = "frequent-apps-dock"
    case screenTimeTracker = "screen-time-tracker"
    case audioVolumeMixer = "audio-volume-mixer"
    case bluetoothDevicesHub = "bluetooth-devices-hub"
    case wifiSignalPing = "wifi-signal-ping"

    // Productivity, Finance, Wellness & AI
    case upNextCalendar = "up-next-calendar"
    case todoChecklist = "interactive-todo-list"
    case pomodoroTimer = "pomodoro-focus-timer"
    case calculator = "desktop-calculator"
    case newsFeed = "news-headlines-feed"
    case quickNote = "quick-note-scratchpad"
    case askAI = "ask-ai-mini"
    case clipboardHistory = "clipboard-history-card"
    case habitStreakTracker = "habit-streak-tracker"
    case eventCountdown = "event-countdown-card"
    case marketsCryptoTicker = "markets-crypto-ticker"
    case quoteWordOfDay = "quote-word-of-day"
    case breathingWindDown = "breathing-wind-down"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .miniNowPlaying: return "Mini Now Playing Pill"
        case .liveWeather: return "Live Weather & 4-Day Forecast"
        case .hourlyWeather: return "Hourly Weather & UV/Wind"
        case .analogDigitalClock: return "Analog + Digital Hybrid Clock"
        case .minimalDeskClock: return "Minimal Flip Desk Clock"
        case .worldClock: return "World Clock (3 Cities)"
        case .sunArcProgress: return "Daylight Sun Arc Progress"
        case .photoFrame: return "Live Photo Frame"
        case .gpuCpuGraphs: return "GPU & CPU Telemetry Graphs"
        case .batteryPower: return "Battery & Power Wattage"
        case .systemVitals: return "System Vitals Rings"
        case .networkDisk: return "Network Speed & Disk Storage"
        case .wifiBluetooth: return "Wi-Fi & Bluetooth Toggles"
        case .frequentApps: return "Frequent Apps Launcher Dock"
        case .screenTimeTracker: return "Screen Time & App Usage"
        case .audioVolumeMixer: return "Audio Output & Volume Mixer"
        case .bluetoothDevicesHub: return "Bluetooth & AirPods Battery Hub"
        case .wifiSignalPing: return "Wi-Fi Signal, IP & Ping Monitor"
        case .upNextCalendar: return "Up Next Calendar Events"
        case .todoChecklist: return "Interactive To-Do Checklist"
        case .pomodoroTimer: return "Pomodoro Focus Timer"
        case .calculator: return "Desktop Calculator"
        case .newsFeed: return "Tech & World News Feed"
        case .quickNote: return "Quick Note & Scratchpad"
        case .askAI: return "Ask AI Mini-Assistant"
        case .clipboardHistory: return "Clipboard History Quick-Paste"
        case .habitStreakTracker: return "Habit & Daily Streak Tracker"
        case .eventCountdown: return "Countdown & Days-Until Card"
        case .marketsCryptoTicker: return "World Markets & Crypto Ticker"
        case .quoteWordOfDay: return "Quote & Word of the Day"
        case .breathingWindDown: return "Focus Wind-Down & Breathing"
        }
    }

    var subtitle: String {
        switch self {
        case .miniNowPlaying: return "Artwork, live track marquee, equalizer & playback controls"
        case .liveWeather: return "Open-Meteo + CoreLocation live temp, hi/lo & 4-day outlook"
        case .hourlyWeather: return "Upcoming hourly forecast with UV index, wind & humidity"
        case .analogDigitalClock: return "Sweeping Liquid Glass analog dial with digital time & date"
        case .minimalDeskClock: return "Split-tile retro desk clock with live seconds & date"
        case .worldClock: return "Live New York, London & Tokyo time zones with day/night"
        case .sunArcProgress: return "Solar arc progress across the day with remaining time"
        case .photoFrame: return "Cycles ~/Pictures slideshow — tap to skip to next photo"
        case .gpuCpuGraphs: return "Real-time IOAccelerator GPU & CPU rolling area graphs"
        case .batteryPower: return "Instant IOPowerSources charging state, wattage, health & ETA"
        case .systemVitals: return "Live CPU, GPU, RAM & Battery Liquid Glass activity rings"
        case .networkDisk: return "Live download/upload throughput graph & SSD capacity bar"
        case .wifiBluetooth: return "One-click Wi-Fi & Bluetooth toggles with live status"
        case .frequentApps: return "Most-used & running macOS apps — 1-click launcher"
        case .screenTimeTracker: return "Live daily app usage tracker with per-app bar breakdown"
        case .audioVolumeMixer: return "CoreAudio output device, volume slider & 1-click mute"
        case .bluetoothDevicesHub: return "Connected Bluetooth devices & AirPods / HID battery hub"
        case .wifiSignalPing: return "CoreWLAN RSSI bars, local LAN IP, public IP & live ping"
        case .upNextCalendar: return "Live EventKit upcoming schedule & crisp calendar badge"
        case .todoChecklist: return "Interactive desktop checklist with persistent completion"
        case .pomodoroTimer: return "25m Focus / 5m Break countdown ring with completion chime"
        case .calculator: return "Interactive desktop keypad with live expression math"
        case .newsFeed: return "Live RSS tech & world headlines — click any story to read"
        case .quickNote: return "Persistent desktop scratchpad with 1-click copy & clear"
        case .askAI: return "OpenAI API or on-device Apple Intelligence on your desktop"
        case .clipboardHistory: return "Recent copied text snippets — tap any item to re-copy"
        case .habitStreakTracker: return "Daily habit checkboxes with persisted streak counters"
        case .eventCountdown: return "Live days, hours & minutes countdown to your milestone"
        case .marketsCryptoTicker: return "Live BTC, ETH, SOL, S&P 500 & AAPL prices & sparklines"
        case .quoteWordOfDay: return "Daily curated inspiration quote & vocabulary Word of the Day"
        case .breathingWindDown: return "Animated 4-4-4-4 box breathing orb & bedtime wind-down"
        }
    }

    var icon: String {
        switch self {
        case .miniNowPlaying: return "play.circle.fill"
        case .liveWeather: return "cloud.sun.fill"
        case .hourlyWeather: return "sun.haze.fill"
        case .analogDigitalClock: return "clock.fill"
        case .minimalDeskClock: return "deskclock.fill"
        case .worldClock: return "globe.americas.fill"
        case .sunArcProgress: return "sun.max.fill"
        case .photoFrame: return "photo.on.rectangle.angled"
        case .gpuCpuGraphs: return "chart.xyaxis.line"
        case .batteryPower: return "bolt.batteryblock.fill"
        case .systemVitals: return "cpu"
        case .networkDisk: return "network"
        case .wifiBluetooth: return "wifi"
        case .frequentApps: return "square.grid.3x2.fill"
        case .screenTimeTracker: return "hourglass.bottomhalf.filled"
        case .audioVolumeMixer: return "speaker.wave.3.fill"
        case .bluetoothDevicesHub: return "airpodspro"
        case .wifiSignalPing: return "antenna.radiowaves.left.and.right"
        case .upNextCalendar: return "calendar"
        case .todoChecklist: return "checklist"
        case .pomodoroTimer: return "timer"
        case .calculator: return "plus.forwardslash.minus"
        case .newsFeed: return "newspaper.fill"
        case .quickNote: return "note.text"
        case .askAI: return "sparkles"
        case .clipboardHistory: return "doc.on.clipboard.fill"
        case .habitStreakTracker: return "flame.fill"
        case .eventCountdown: return "calendar.badge.clock"
        case .marketsCryptoTicker: return "chart.line.uptrend.xyaxis"
        case .quoteWordOfDay: return "quote.bubble.fill"
        case .breathingWindDown: return "wind"
        }
    }

    var accentHex: String {
        switch self {
        case .miniNowPlaying: return "#FB7185"
        case .liveWeather: return "#38BDF8"
        case .hourlyWeather: return "#F59E0B"
        case .analogDigitalClock: return "#8B9CFF"
        case .minimalDeskClock: return "#94A3B8"
        case .worldClock: return "#6366F1"
        case .sunArcProgress: return "#FBBF24"
        case .photoFrame: return "#F472B6"
        case .gpuCpuGraphs: return "#34D399"
        case .batteryPower: return "#4ADE80"
        case .systemVitals: return "#60A5FA"
        case .networkDisk: return "#38BDF8"
        case .wifiBluetooth: return "#0A84FF"
        case .frequentApps: return "#64D2FF"
        case .screenTimeTracker: return "#A78BFA"
        case .audioVolumeMixer: return "#EC4899"
        case .bluetoothDevicesHub: return "#3B82F6"
        case .wifiSignalPing: return "#14B8A6"
        case .upNextCalendar: return "#FF453A"
        case .todoChecklist: return "#30D158"
        case .pomodoroTimer: return "#F43F5E"
        case .calculator: return "#FF9F0A"
        case .newsFeed: return "#F97316"
        case .quickNote: return "#FACC15"
        case .askAI: return "#BF5AF2"
        case .clipboardHistory: return "#06B6D4"
        case .habitStreakTracker: return "#FB923C"
        case .eventCountdown: return "#E879F9"
        case .marketsCryptoTicker: return "#10B981"
        case .quoteWordOfDay: return "#818CF8"
        case .breathingWindDown: return "#2DD4BF"
        }
    }

    var category: WidgetGalleryCategory {
        switch self {
        case .miniNowPlaying:
            return .music
        case .liveWeather, .hourlyWeather, .analogDigitalClock, .minimalDeskClock, .worldClock, .sunArcProgress, .photoFrame:
            return .weather
        case .gpuCpuGraphs, .batteryPower, .systemVitals, .networkDisk, .wifiBluetooth, .frequentApps, .screenTimeTracker, .audioVolumeMixer, .bluetoothDevicesHub, .wifiSignalPing:
            return .system
        case .upNextCalendar, .todoChecklist, .pomodoroTimer, .calculator, .newsFeed, .quickNote, .askAI, .clipboardHistory, .habitStreakTracker, .eventCountdown, .marketsCryptoTicker, .quoteWordOfDay, .breathingWindDown:
            return .productivity
        }
    }

    var defaultSize: WidgetSize {
        switch self {
        case .miniNowPlaying, .hourlyWeather, .analogDigitalClock, .minimalDeskClock, .worldClock, .sunArcProgress, .batteryPower, .networkDisk, .wifiBluetooth, .frequentApps, .upNextCalendar, .audioVolumeMixer, .bluetoothDevicesHub, .eventCountdown, .quoteWordOfDay, .wifiSignalPing:
            return .size2x1
        case .liveWeather, .gpuCpuGraphs, .systemVitals, .todoChecklist, .pomodoroTimer, .calculator, .photoFrame, .newsFeed, .quickNote, .askAI, .screenTimeTracker, .clipboardHistory, .habitStreakTracker, .marketsCryptoTicker, .breathingWindDown:
            return .size2x2
        }
    }

    var needsKeyboardInput: Bool {
        switch self {
        case .quickNote, .askAI, .todoChecklist: return true
        default: return false
        }
    }
}

// MARK: - Stock Widget Desktop Panel Controller

@MainActor
final class StockWidgetWindowController: NSObject, NSWindowDelegate {
    let kind: StockWidgetKind
    var gridSize: WidgetSize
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
    private let onOriginChanged: (StockWidgetKind, CGPoint) -> Void
    private let onSizeChanged: (StockWidgetKind, WidgetSize) -> Void
    private let onToggleLock: (StockWidgetKind) -> Void
    private let onResetPosition: (StockWidgetKind) -> Void
    private let onHide: (StockWidgetKind) -> Void
    private let onRemove: (StockWidgetKind) -> Void
    private let onInteracted: (StockWidgetKind) -> Void

    private let shadowInset: CGFloat = 18
    private var isProgrammaticMove = false
    private var isLockedState = false
    private var dragCheckTimer: Timer?
    private var isTrackingDrag = false
    private var saveWorkItem: DispatchWorkItem?
    private var layerObservers: DesktopLayer.ObserverTokens?

    var gridID: String { "stock.\(kind.rawValue)" }

    init(
        kind: StockWidgetKind,
        gridSize: WidgetSize,
        mediaService: MediaControlService,
        audioAnalyzer: AudioAnalyzerService,
        metrics: SystemMetricsService,
        weatherService: WeatherService,
        systemData: SystemDataService,
        aiService: AIService,
        gridEngine: DesktopGridEngine,
        initialOrigin: CGPoint,
        isLocked: Bool,
        onOriginChanged: @escaping (StockWidgetKind, CGPoint) -> Void,
        onSizeChanged: @escaping (StockWidgetKind, WidgetSize) -> Void,
        onToggleLock: @escaping (StockWidgetKind) -> Void,
        onResetPosition: @escaping (StockWidgetKind) -> Void,
        onHide: @escaping (StockWidgetKind) -> Void,
        onRemove: @escaping (StockWidgetKind) -> Void,
        onInteracted: @escaping (StockWidgetKind) -> Void
    ) {
        self.kind = kind
        self.gridSize = gridSize
        self.mediaService = mediaService
        self.audioAnalyzer = audioAnalyzer
        self.metrics = metrics
        self.weatherService = weatherService
        self.systemData = systemData
        self.aiService = aiService
        self.gridEngine = gridEngine
        self.isLockedState = isLocked
        self.stateStore = WidgetLocalStateStore(widgetID: "stock.\(kind.rawValue)")
        self.onOriginChanged = onOriginChanged
        self.onSizeChanged = onSizeChanged
        self.onToggleLock = onToggleLock
        self.onResetPosition = onResetPosition
        self.onHide = onHide
        self.onRemove = onRemove
        self.onInteracted = onInteracted

        let card = gridSize.cardSize
        let winSize = CGSize(width: card.width + 36, height: card.height + 36)
        let p: DesktopWidgetWindow = kind.needsKeyboardInput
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
        p.level = DesktopLayer.level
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

        applyContent(gridSize: gridSize, isLocked: isLocked)
        registerFrameInGrid()
    }

    deinit {
        layerObservers?.invalidate()
    }

    func sendToDesktopLayer() {
        DesktopLayer.pinToDesktop(panel)
        DiagnosticsLogger.shared.logWindowState("StockWidget(\(kind.rawValue))(pin)", window: panel)
    }

    func diagnosticSummary() -> String {
        let f = panel.frame
        let belowNormal = panel.level.rawValue < NSWindow.Level.normal.rawValue
        return "StockWidget(\(kind.rawValue) / \(gridSize.gridLabel)): class=\(type(of: panel)) visible=\(panel.isVisible) level=\(panel.level.rawValue) belowNormal=\(belowNormal) isFloating=\(panel.isFloatingPanel) isKeyWindow=\(panel.isKeyWindow) hasKeyAppearance=\(panel.hasKeyAppearance) canBecomeKey=\(panel.canBecomeKey) frame=(\(Int(f.origin.x)),\(Int(f.origin.y)),\(Int(f.width))x\(Int(f.height)))"
    }

    func applyContent(gridSize: WidgetSize, isLocked: Bool) {
        self.gridSize = gridSize
        self.isLockedState = isLocked
        let card = gridSize.cardSize
        let winSize = CGSize(width: card.width + shadowInset * 2, height: card.height + shadowInset * 2)

        let rootView = StockWidgetRootView(
            kind: kind,
            gridSize: gridSize,
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            metrics: metrics,
            weatherService: weatherService,
            systemData: systemData,
            stateStore: stateStore,
            aiService: aiService,
            showShadowPadding: true
        )
        .contextMenu {
            Menu("Switch Size") {
                ForEach(WidgetSize.allCases) { [weak self] sz in
                    Button {
                        guard let self else { return }
                        self.onSizeChanged(self.kind, sz)
                    } label: {
                        if sz == gridSize {
                            Label(sz.menuLabel, systemImage: "checkmark")
                        } else {
                            Text(sz.menuLabel)
                        }
                    }
                }
            }
            Divider()
            Button(isLocked ? "Unlock Position" : "Lock Position") { [weak self] in
                guard let self else { return }
                self.onToggleLock(self.kind)
            }
            Button("Reset Position") { [weak self] in
                guard let self else { return }
                self.onResetPosition(self.kind)
            }
            Divider()
            Button("Hide Widget") { [weak self] in
                guard let self else { return }
                self.onHide(self.kind)
            }
            Button("Remove Widget") { [weak self] in
                guard let self else { return }
                self.onRemove(self.kind)
            }
        }

        let host = HoverableWidgetHostingView(rootView: rootView.focusEffectDisabled(true))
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
            guard let self else { return }
            self.onInteracted(self.kind)
            self.showPillIfUnlocked()
        }
        host.canDragWindow = { [weak self] in
            !(self?.isLockedState ?? true)
        }
        host.snapOrigin = { [weak self] raw in
            guard let self else { return raw }
            let result = self.gridEngine.snap(
                widgetID: self.gridID,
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
            onOriginChanged(kind, newFrame.origin)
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
        DesktopLayer.verifyBelowNormal(panel, context: "StockWidget(\(kind.rawValue)).show")
        DiagnosticsLogger.shared.logWindowState("StockWidget(\(kind.rawValue))(show)", window: panel)
    }

    func hide() {
        pillController.hideImmediately()
        gridEngine.unregister(id: gridID)
        panel.orderOut(nil)
    }

    private func registerFrameInGrid() {
        let cardFrame = panel.frame.insetBy(dx: shadowInset, dy: shadowInset)
        gridEngine.register(id: gridID, visualFrame: cardFrame)
    }

    private func showPillIfUnlocked() {
        guard !isLockedState, panel.isVisible else { return }
        pillController.show(
            attachedTo: panel,
            shadowInset: shadowInset,
            actions: QuickActionPillActions(
                currentSize: gridSize,
                showSizePresets: true,
                showEditButton: false,
                showEditJSON: false,
                editLabel: "",
                onSelectSize: { [weak self] sz in
                    guard let self else { return }
                    self.onSizeChanged(self.kind, sz)
                    self.showPillIfUnlocked()
                },
                onEdit: nil,
                onLock: { [weak self] in
                    guard let self else { return }
                    self.onToggleLock(self.kind)
                },
                onRemove: { [weak self] in
                    guard let self else { return }
                    self.onRemove(self.kind)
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
            self.onOriginChanged(self.kind, origin)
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
        defer { gridEngine.endDrag(widgetID: gridID) }
        let result = gridEngine.snap(
            widgetID: gridID,
            proposedWindowOrigin: panel.frame.origin,
            windowSize: panel.frame.size,
            shadowInset: shadowInset
        )
        gridEngine.showGuides(result.guides, on: panel.screen)
        isProgrammaticMove = true
        gridEngine.animateSpringSettle(window: panel, to: result.origin) { [weak self] in
            guard let self else { return }
            self.isProgrammaticMove = false
            self.onOriginChanged(self.kind, self.panel.frame.origin)
            self.registerFrameInGrid()
            self.pillController.updatePosition()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                self?.gridEngine.hideGuides()
            }
        }
    }
}

// MARK: - Stock Widget Lifecycle Manager

@MainActor
final class StockWidgetManager: ObservableObject {
    @Published private(set) var installedKinds: [StockWidgetKind] = []
    @Published private(set) var revision: Int = 0
    @Published private(set) var lastInteractedKind: StockWidgetKind?
    @Published private(set) var interactionSequence: Int = 0

    var onWidgetsChanged: (() -> Void)?

    let mediaService: MediaControlService
    let audioAnalyzer: AudioAnalyzerService
    let metrics: SystemMetricsService
    let weatherService: WeatherService
    let systemData: SystemDataService
    let aiService: AIService
    let gridEngine: DesktopGridEngine

    private let defaults: UserDefaults
    private var controllers: [StockWidgetKind: StockWidgetWindowController] = [:]
    private var previewStateStores: [StockWidgetKind: WidgetLocalStateStore] = [:]
    private let installedKey = "stockWidgets.installedKinds.v2"

    init(
        mediaService: MediaControlService,
        audioAnalyzer: AudioAnalyzerService,
        metrics: SystemMetricsService,
        weatherService: WeatherService,
        systemData: SystemDataService,
        aiService: AIService,
        gridEngine: DesktopGridEngine,
        defaults: UserDefaults = .standard
    ) {
        self.mediaService = mediaService
        self.audioAnalyzer = audioAnalyzer
        self.metrics = metrics
        self.weatherService = weatherService
        self.systemData = systemData
        self.aiService = aiService
        self.gridEngine = gridEngine
        self.defaults = defaults
    }

    func start() {
        let rawList = defaults.stringArray(forKey: installedKey) ?? []
        let parsed = rawList.compactMap { StockWidgetKind(rawValue: $0) }
        installedKinds = parsed
        for (idx, kind) in parsed.enumerated() {
            spawnOrUpdate(kind, indexHint: idx)
        }
        onWidgetsChanged?()
    }

    func shutdown() {
        controllers.values.forEach { $0.hide() }
        controllers.removeAll()
    }

    func repinAllToDesktopLayer() {
        controllers.values.forEach { $0.sendToDesktopLayer() }
    }

    func stateStore(for kind: StockWidgetKind) -> WidgetLocalStateStore {
        if let ctrl = controllers[kind] { return ctrl.stateStore }
        if let existing = previewStateStores[kind] { return existing }
        let s = WidgetLocalStateStore(widgetID: "stock.\(kind.rawValue)", defaults: defaults)
        previewStateStores[kind] = s
        return s
    }

    private func sizeKey(_ kind: StockWidgetKind) -> String { "stockWidget.\(kind.rawValue).size" }
    private func visibleKey(_ kind: StockWidgetKind) -> String { "stockWidget.\(kind.rawValue).visible" }
    private func lockedKey(_ kind: StockWidgetKind) -> String { "stockWidget.\(kind.rawValue).locked" }
    private func hasPosKey(_ kind: StockWidgetKind) -> String { "stockWidget.\(kind.rawValue).hasPos" }
    private func originXKey(_ kind: StockWidgetKind) -> String { "stockWidget.\(kind.rawValue).originX" }
    private func originYKey(_ kind: StockWidgetKind) -> String { "stockWidget.\(kind.rawValue).originY" }

    func isInstalled(_ kind: StockWidgetKind) -> Bool {
        installedKinds.contains(kind)
    }

    func size(for kind: StockWidgetKind) -> WidgetSize {
        if let raw = defaults.string(forKey: sizeKey(kind)) {
            return WidgetSize.fromStored(raw)
        }
        return kind.defaultSize
    }

    func isVisible(_ kind: StockWidgetKind) -> Bool {
        guard isInstalled(kind) else { return false }
        if defaults.object(forKey: visibleKey(kind)) == nil { return true }
        return defaults.bool(forKey: visibleKey(kind))
    }

    func isLocked(_ kind: StockWidgetKind) -> Bool {
        defaults.bool(forKey: lockedKey(kind))
    }

    var allWidgetsHidden: Bool {
        installedKinds.allSatisfy { !isVisible($0) }
    }

    var allWidgetsLocked: Bool {
        !installedKinds.isEmpty && installedKinds.allSatisfy { isLocked($0) }
    }

    func setAllVisible(_ visible: Bool) {
        for k in installedKinds { setVisible(visible, for: k) }
    }

    func setAllLocked(_ locked: Bool) {
        for k in installedKinds { setLocked(locked, for: k) }
    }

    func controllerFrame(for kind: StockWidgetKind) -> CGRect? {
        controllers[kind]?.panel.frame.insetBy(dx: 18, dy: 18)
    }

    func diagnosticWindowSnapshots() -> [String] {
        controllers.values
            .sorted { $0.kind.rawValue < $1.kind.rawValue }
            .map { $0.diagnosticSummary() }
    }

    func spawn(_ kind: StockWidgetKind, size preset: WidgetSize? = nil) {
        if let preset {
            defaults.set(preset.rawValue, forKey: sizeKey(kind))
        }
        if !installedKinds.contains(kind) {
            installedKinds.append(kind)
            defaults.set(installedKinds.map(\.rawValue), forKey: installedKey)
        }
        defaults.set(true, forKey: visibleKey(kind))
        spawnOrUpdate(kind, indexHint: installedKinds.count - 1)
        DiagnosticsLogger.shared.log("STOCK", "Spawned stock widget '\(kind.name)' at \(size(for: kind).gridLabel)")
        revision &+= 1
        onWidgetsChanged?()
    }

    func setSize(_ newSize: WidgetSize, for kind: StockWidgetKind) {
        defaults.set(newSize.rawValue, forKey: sizeKey(kind))
        if let ctrl = controllers[kind] {
            ctrl.applyContent(gridSize: newSize, isLocked: isLocked(kind))
            if isVisible(kind) { ctrl.show() }
        }
        DiagnosticsLogger.shared.log("STOCK", "Resized '\(kind.name)' to dedicated \(newSize.gridLabel) layout")
        revision &+= 1
        onWidgetsChanged?()
    }

    func setVisible(_ visible: Bool, for kind: StockWidgetKind) {
        defaults.set(visible, forKey: visibleKey(kind))
        if visible {
            spawnOrUpdate(kind, indexHint: 0)
        } else {
            controllers[kind]?.hide()
        }
        revision &+= 1
        onWidgetsChanged?()
    }

    func setLocked(_ locked: Bool, for kind: StockWidgetKind) {
        defaults.set(locked, forKey: lockedKey(kind))
        controllers[kind]?.applyLock(locked)
        revision &+= 1
        onWidgetsChanged?()
    }

    func setOriginFromCanvas(kind: StockWidgetKind, origin: CGPoint) {
        saveOrigin(kind, origin: origin)
        controllers[kind]?.setOrigin(origin)
        revision &+= 1
    }

    func resetPosition(for kind: StockWidgetKind) {
        let idx = installedKinds.firstIndex(of: kind) ?? 0
        let origin = defaultOrigin(index: idx, size: size(for: kind).cardSize)
        saveOrigin(kind, origin: origin)
        controllers[kind]?.setOrigin(origin)
        revision &+= 1
    }

    func remove(_ kind: StockWidgetKind) {
        if let ctrl = controllers.removeValue(forKey: kind) {
            ctrl.hide()
        }
        installedKinds.removeAll { $0 == kind }
        defaults.set(installedKinds.map(\.rawValue), forKey: installedKey)
        defaults.removeObject(forKey: visibleKey(kind))
        defaults.removeObject(forKey: lockedKey(kind))
        defaults.removeObject(forKey: hasPosKey(kind))
        defaults.removeObject(forKey: originXKey(kind))
        defaults.removeObject(forKey: originYKey(kind))
        DiagnosticsLogger.shared.log("STOCK", "Removed stock widget '\(kind.name)'")
        revision &+= 1
        onWidgetsChanged?()
    }

    func savedOrigin(_ kind: StockWidgetKind) -> CGPoint? {
        guard defaults.bool(forKey: hasPosKey(kind)) else { return nil }
        return CGPoint(x: defaults.double(forKey: originXKey(kind)), y: defaults.double(forKey: originYKey(kind)))
    }

    private func saveOrigin(_ kind: StockWidgetKind, origin: CGPoint) {
        defaults.set(true, forKey: hasPosKey(kind))
        defaults.set(origin.x, forKey: originXKey(kind))
        defaults.set(origin.y, forKey: originYKey(kind))
    }

    private func defaultOrigin(index: Int, size: CGSize) -> CGPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let offset = CGFloat(index % 6) * 32
        let x = visible.minX + 36 + offset
        let y = visible.maxY - size.height - 72 - offset
        return CGPoint(x: round(x), y: round(y))
    }

    private func spawnOrUpdate(_ kind: StockWidgetKind, indexHint: Int) {
        let sz = size(for: kind)
        let locked = isLocked(kind)
        let visible = isVisible(kind)

        if let existing = controllers[kind] {
            existing.applyContent(gridSize: sz, isLocked: locked)
            if visible { existing.show() } else { existing.hide() }
            return
        }

        let origin = savedOrigin(kind) ?? defaultOrigin(index: indexHint, size: sz.cardSize)
        let ctrl = StockWidgetWindowController(
            kind: kind,
            gridSize: sz,
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            metrics: metrics,
            weatherService: weatherService,
            systemData: systemData,
            aiService: aiService,
            gridEngine: gridEngine,
            initialOrigin: origin,
            isLocked: locked,
            onOriginChanged: { [weak self] k, pt in self?.saveOrigin(k, origin: pt) },
            onSizeChanged: { [weak self] k, newSz in self?.setSize(newSz, for: k) },
            onToggleLock: { [weak self] k in
                guard let self else { return }
                self.setLocked(!self.isLocked(k), for: k)
            },
            onResetPosition: { [weak self] k in self?.resetPosition(for: k) },
            onHide: { [weak self] k in self?.setVisible(false, for: k) },
            onRemove: { [weak self] k in self?.remove(k) },
            onInteracted: { [weak self] k in
                self?.lastInteractedKind = k
                self?.interactionSequence &+= 1
            }
        )
        controllers[kind] = ctrl
        if visible { ctrl.show() }
    }
}

// MARK: - Shared Stock Widget Shell & Bespoke Reusable Primitives

struct StockWidgetRootView: View {
    let kind: StockWidgetKind
    let gridSize: WidgetSize
    @ObservedObject var mediaService: MediaControlService
    @ObservedObject var audioAnalyzer: AudioAnalyzerService
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var stateStore: WidgetLocalStateStore
    @ObservedObject private var glassTheme = GlassThemeStore.shared
    let aiService: AIService
    var showShadowPadding: Bool = true
    var scaleFactor: CGFloat = 1.0

    private var paddingInset: CGFloat { showShadowPadding ? 18 : 0 }

    var body: some View {
        let cardSize = gridSize.cardSize
        let shape = RoundedRectangle(cornerRadius: CGFloat(glassTheme.cornerRadius), style: .continuous)

        ZStack {
            UniversalGlassSurface(shape: shape)
                .environment(\.colorScheme, glassTheme.preferredColorScheme)
                .frame(width: cardSize.width, height: cardSize.height)

            StockWidgetContentRouter(
                kind: kind,
                gridSize: gridSize,
                mediaService: mediaService,
                audioAnalyzer: audioAnalyzer,
                metrics: metrics,
                weatherService: weatherService,
                systemData: systemData,
                stateStore: stateStore,
                aiService: aiService
            )
            .truncationMode(.tail)
            .minimumScaleFactor(0.8)
            .frame(width: cardSize.width, height: cardSize.height)
            .clipShape(shape)
        }
        .foregroundStyle(glassTheme.adaptiveForegroundColor)
        .tint(glassTheme.adaptiveForegroundColor)
        .environment(\.glassAdaptiveForeground, glassTheme.adaptiveForegroundColor)
        .environment(\.glassAdaptiveSecondary, glassTheme.adaptiveSecondaryColor)
        .id(glassTheme.surfaceRevision + "|" + gridSize.rawValue)
        .scaleEffect(scaleFactor)
        .frame(
            width: cardSize.width * scaleFactor + paddingInset * 2,
            height: cardSize.height * scaleFactor + paddingInset * 2
        )
    }
}

struct StockRingView: View {
    let progress: Double
    let color: Color
    let diameter: CGFloat
    let lineWidth: CGFloat
    let centerLabel: String
    var subLabel: String? = nil
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.adaptiveForegroundColor.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, progress))))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: progress)

            VStack(spacing: 1) {
                Text(centerLabel)
                    .font(.system(size: max(10, diameter * 0.23), weight: .bold).monospacedDigit())
                    .foregroundStyle(theme.adaptiveForegroundColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let subLabel, !subLabel.isEmpty {
                    Text(subLabel)
                        .font(.system(size: max(8, diameter * 0.12), weight: .semibold))
                        .foregroundStyle(theme.adaptiveSecondaryColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, lineWidth)
        }
        .frame(width: diameter, height: diameter)
    }
}

struct StockSparklineView: View {
    let values: [Double]
    let color: Color
    var style: String = "area"
    var unit: String = ""
    var prefixUnit: Bool = false
    var fixedMin: Double? = nil
    var fixedMax: Double? = nil
    var showMinMax: Bool = true
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let pts = values.isEmpty ? [0.0, 0.0] : (values.count == 1 ? [values[0], values[0]] : values)
        let lo = fixedMin ?? (pts.min() ?? 0)
        let hi = max(lo + 1.0, fixedMax ?? (pts.max() ?? 100))

        HStack(spacing: 6) {
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let h = max(1, geo.size.height)
                let pad: CGFloat = 4
                let plotH = max(4, h - pad * 2)

                ZStack {
                    Path { p in
                        for frac in [0.0, 0.5, 1.0] {
                            let y = pad + plotH * CGFloat(frac)
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                    }
                    .stroke(theme.adaptiveForegroundColor.opacity(0.10), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))

                    if style == "bar" {
                        let gap: CGFloat = 2
                        let barW = max(2, (w - gap * CGFloat(max(0, pts.count - 1))) / CGFloat(max(1, pts.count)))
                        HStack(alignment: .bottom, spacing: gap) {
                            ForEach(Array(pts.enumerated()), id: \.offset) { _, val in
                                let norm = CGFloat(min(1, max(0, (val - lo) / (hi - lo))))
                                RoundedRectangle(cornerRadius: max(1.5, barW * 0.35), style: .continuous)
                                    .fill(LinearGradient(colors: [color, color.opacity(0.32)], startPoint: .top, endPoint: .bottom))
                                    .frame(width: barW, height: max(3, plotH * norm))
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.vertical, pad)
                    } else {
                        let coords: [CGPoint] = pts.enumerated().map { idx, val in
                            let x = w * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
                            let norm = CGFloat(min(1, max(0, (val - lo) / (hi - lo))))
                            return CGPoint(x: x, y: pad + plotH * (1 - norm))
                        }

                        if style == "area" {
                            Path { p in
                                guard let first = coords.first, let last = coords.last else { return }
                                p.move(to: CGPoint(x: first.x, y: h - pad))
                                p.addLine(to: first)
                                for pt in coords.dropFirst() { p.addLine(to: pt) }
                                p.addLine(to: CGPoint(x: last.x, y: h - pad))
                                p.closeSubpath()
                            }
                            .fill(LinearGradient(colors: [color.opacity(0.38), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        }

                        Path { p in
                            guard let first = coords.first else { return }
                            p.move(to: first)
                            for pt in coords.dropFirst() { p.addLine(to: pt) }
                        }
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                        if let last = coords.last {
                            Circle()
                                .fill(color)
                                .frame(width: 5.5, height: 5.5)
                                .shadow(color: color.opacity(0.8), radius: 4)
                                .position(last)
                        }
                    }
                }
            }

            if showMinMax {
                VStack(alignment: .trailing) {
                    Text(fmt(hi))
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.adaptiveSecondaryColor)
                    Spacer(minLength: 0)
                    Text(fmt(lo))
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.adaptiveSecondaryColor.opacity(0.72))
                }
                .frame(minWidth: 28, alignment: .trailing)
            }
        }
    }

    private func fmt(_ v: Double) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = abs(v) >= 10 ? 0 : 1
        let num = nf.string(from: NSNumber(value: v)) ?? String(format: "%.0f", v)
        guard !unit.isEmpty else { return num }
        return prefixUnit ? "\(unit)\(num)" : "\(num)\(unit)"
    }
}

struct StockAnalogDialView: View {
    let date: Date
    let diameter: CGFloat
    let accent: Color
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let cal = Calendar.current
        let hr = Double(cal.component(.hour, from: date) % 12)
        let mn = Double(cal.component(.minute, from: date))
        let sc = Double(cal.component(.second, from: date))

        ZStack {
            Circle()
                .fill(theme.adaptiveForegroundColor.opacity(0.05))
                .overlay(Circle().strokeBorder(theme.adaptiveForegroundColor.opacity(0.24), lineWidth: 1))
            ForEach(0..<12, id: \.self) { i in
                Capsule()
                    .fill(theme.adaptiveForegroundColor.opacity(i % 3 == 0 ? 0.90 : 0.38))
                    .frame(width: i % 3 == 0 ? 2.2 : 1.2, height: diameter * (i % 3 == 0 ? 0.08 : 0.045))
                    .offset(y: -diameter * 0.42)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            Capsule().fill(theme.adaptiveForegroundColor)
                .frame(width: max(2.2, diameter * 0.028), height: diameter * 0.25)
                .offset(y: -diameter * 0.125)
                .rotationEffect(.degrees((hr + mn / 60) * 30))
            Capsule().fill(theme.adaptiveForegroundColor.opacity(0.9))
                .frame(width: max(1.8, diameter * 0.02), height: diameter * 0.36)
                .offset(y: -diameter * 0.18)
                .rotationEffect(.degrees((mn + sc / 60) * 6))
            Capsule().fill(accent)
                .frame(width: 1.2, height: diameter * 0.40)
                .offset(y: -diameter * 0.16)
                .rotationEffect(.degrees(sc * 6))
            Circle().fill(accent).frame(width: max(4.5, diameter * 0.055), height: max(4.5, diameter * 0.055))
        }
        .frame(width: diameter, height: diameter)
    }
}

struct StockSunArcView: View {
    let fraction: Double
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        GeometryReader { geo in
            let w = max(40, geo.size.width)
            let h = max(24, geo.size.height)
            let start = CGPoint(x: 6, y: h - 4)
            let end = CGPoint(x: w - 6, y: h - 4)
            let ctrl = CGPoint(x: w * 0.5, y: -h * 0.55)
            let t = CGFloat(min(1, max(0, fraction)))
            let inv = 1 - t
            let sx = inv * inv * start.x + 2 * inv * t * ctrl.x + t * t * end.x
            let sy = inv * inv * start.y + 2 * inv * t * ctrl.y + t * t * end.y
            ZStack {
                Path { p in
                    p.move(to: start)
                    p.addQuadCurve(to: end, control: ctrl)
                }
                .stroke(theme.adaptiveForegroundColor.opacity(0.32), style: StrokeStyle(lineWidth: 1.6, dash: [4, 4]))
                Circle()
                    .fill(Color(red: 1.0, green: 0.86, blue: 0.25))
                    .frame(width: 13, height: 13)
                    .shadow(color: Color(red: 1.0, green: 0.82, blue: 0.15).opacity(0.95), radius: 8)
                    .position(x: sx, y: sy)
            }
        }
    }
}
