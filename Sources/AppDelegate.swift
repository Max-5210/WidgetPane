import AppKit
import Carbon
import Combine
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = SettingsStore()
    private let mediaService = MediaControlService()
    private let audioAnalyzer = AudioAnalyzerService()
    private let gridEngine = DesktopGridEngine()
    private let systemData = SystemDataService()
    private let permissionsService = PermissionsService()
    private var weatherService: WeatherService!
    private var aiService: AIService!
    private var customWidgetManager: CustomWidgetManager?
    private var stockWidgetManager: StockWidgetManager?
    private var widgetController: DesktopWidgetWindowController?
    private var mainWindowController: MainWindowController?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()
    private var idleHideGraceWorkItem: DispatchWorkItem?
    private var lastActivePlaybackDate: Date?
    private var didFinishLaunching = false
    private var isBackgroundLaunch = false
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedOpenObserver: NSObjectProtocol?

    private let menu = NSMenu()
    private var toggleAllWidgetsItem = NSMenuItem()
    private var lockAllWidgetsItem = NSMenuItem()
    private var launchAtLoginItem = NSMenuItem()
    private var hiddenModeItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let backgroundLaunch = LaunchAtLoginManager.detectBackgroundLaunch(
            startInBackgroundPreference: settings.startInBackgroundAtLogin
        )

        // Single-instance guard: if WidgetPane is already running in the background (e.g. started
        // by launchd at login) and the user opens WidgetPane.app manually, wake the existing instance
        // to show its Control App window instead of running duplicate widget windows.
        if LaunchAtLoginManager.handleDuplicateInstanceIfNeeded(isBackgroundLaunch: backgroundLaunch) {
            NSApp.terminate(nil)
            return
        }

        self.isBackgroundLaunch = backgroundLaunch

        // Info.plist sets LSUIElement=true so login background startup has zero Dock icon flash.
        // Only switch to .regular when launched manually with Hidden Mode disabled.
        if !backgroundLaunch && !settings.isHiddenModeEnabled {
            NSApp.setActivationPolicy(.regular)
        } else if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }

        // Keep Aqua LaunchAgent + macOS Resume policy in sync with preferences
        LaunchAtLoginManager.shared.sync(
            enabled: settings.launchAtLoginEnabled,
            startInBackground: settings.startInBackgroundAtLogin
        )

        gridEngine.settings = settings

        let ws = WeatherService(settings: settings)
        self.weatherService = ws

        let ai = AIService(settings: settings)
        self.aiService = ai

        permissionsService.attachServices(
            audioAnalyzer: audioAnalyzer,
            weatherService: ws,
            systemDataService: systemData
        )

        audioAnalyzer.configure(
            sensitivity: settings.visualizerSensitivity,
            barCount: settings.visualizerBarCount
        )

        let controller = DesktopWidgetWindowController(
            settings: settings,
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            gridEngine: gridEngine
        )
        controller.onOpenMusicSettings = { [weak self] in
            self?.presentMainControlWindow(selecting: .musicLyrics)
        }
        self.widgetController = controller

        let cwManager = CustomWidgetManager(
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            weatherService: ws,
            systemData: systemData,
            aiService: ai,
            gridEngine: gridEngine
        )
        cwManager.onWidgetsChanged = { [weak self] in
            self?.refreshMenuState()
        }
        cwManager.onOpenStudioRequested = { [weak self] editingID in
            self?.presentMainControlWindow(selecting: .customWidgets, editingWidgetID: editingID)
        }
        self.customWidgetManager = cwManager

        let swManager = StockWidgetManager(
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            metrics: cwManager.metrics,
            weatherService: ws,
            systemData: systemData,
            aiService: ai,
            gridEngine: gridEngine
        )
        swManager.onWidgetsChanged = { [weak self] in
            self?.refreshMenuState()
        }
        self.stockWidgetManager = swManager

        let mainWC = MainWindowController(
            settings: settings,
            mediaService: mediaService,
            audioAnalyzer: audioAnalyzer,
            weatherService: ws,
            systemData: systemData,
            aiService: ai,
            permissionsService: permissionsService,
            gridEngine: gridEngine,
            customWidgetManager: cwManager,
            stockWidgetManager: swManager,
            getMusicWidgetFrame: { [weak controller] in
                controller?.panel.frame.insetBy(dx: WidgetSize.windowShadowInset, dy: WidgetSize.windowShadowInset)
            },
            getDiagnosticWindowSnapshots: { [weak controller, weak swManager, weak cwManager] in
                var snaps: [String] = []
                if let m = controller?.diagnosticSummary() {
                    snaps.append(m)
                }
                if let stocks = swManager?.diagnosticWindowSnapshots() {
                    snaps.append(contentsOf: stocks)
                }
                if let customs = cwManager?.diagnosticWindowSnapshots() {
                    snaps.append(contentsOf: customs)
                }
                return snaps
            },
            onMusicWidgetMoveFromCanvas: { [weak controller] origin in
                controller?.setOriginFromCanvas(origin)
            },
            onMusicWidgetReset: { [weak controller] in
                controller?.resetPosition()
            }
        )
        self.mainWindowController = mainWC

        settings.onVisibilityChanged = { [weak self] _ in
            self?.syncMusicWidgetVisibility(animated: true, immediateIdleHide: true)
            self?.syncAudioAnalyzerState()
            self?.refreshMenuState()
        }
        settings.onHideWhenIdleChanged = { [weak self] _ in
            self?.syncMusicWidgetVisibility(animated: true, immediateIdleHide: false)
            self?.syncAudioAnalyzerState()
            self?.refreshMenuState()
        }
        settings.onHiddenModeChanged = { [weak self] hidden in
            self?.applyHiddenMode(hidden)
        }
        settings.onLaunchAtLoginSettingsChanged = { [weak self] in
            guard let self else { return }
            LaunchAtLoginManager.shared.sync(
                enabled: self.settings.launchAtLoginEnabled,
                startInBackground: self.settings.startInBackgroundAtLogin
            )
            self.refreshMenuState()
        }
        settings.onSizeChanged = { [weak controller] newSize in
            controller?.applySize(newSize)
        }
        settings.onLockChanged = { [weak self, weak controller] locked in
            controller?.applyLock(locked)
            self?.refreshMenuState()
        }
        settings.onVisualizerSettingsChanged = { [weak self] in
            guard let self else { return }
            self.audioAnalyzer.configure(
                sensitivity: self.settings.visualizerSensitivity,
                barCount: self.settings.visualizerBarCount
            )
            self.syncAudioAnalyzerState()
        }
        settings.onSmartLyricsFinderChanged = { [weak self] enabled in
            self?.mediaService.setSmartLyricsFinderEnabled(enabled)
        }
        settings.onWeatherSettingsChanged = { [weak ws] in
            ws?.refresh(force: true)
        }

        mediaService.setSmartLyricsFinderEnabled(settings.smartLyricsFinderEnabled)
        systemData.photoSourcePath = settings.photoFolderPath

        setupStatusBar()
        observeStateUpdates()
        observeSystemSessionEvents()
        registerReopenAppleEventHandlers()

        // Render all desktop widgets IMMEDIATELY before heavy background services warm up so
        // widgets are already visible on the wallpaper before the macOS Desktop finishes fading in.
        syncMusicWidgetVisibility(animated: false, immediateIdleHide: true)
        swManager.start()
        cwManager.start()

        // Start live data pollers on the very next runloop turn so first-frame widget composition is instant
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.mediaService.start()
            self.systemData.start()
            GoogleIntegrationService.shared.start()
            ws.start()
            self.syncAudioAnalyzerState()
        }

        didFinishLaunching = true

        if backgroundLaunch {
            DiagnosticsLogger.shared.log("APP", "WidgetPane started silently in background at login (widgets ready on desktop)")
            // Gentle post-login desktop-layer verification in case WidgetPane started before Finder/displays settled
            for delay in [0.8, 2.5, 5.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.repinAllWidgetsToDesktop()
                }
            }
        } else {
            DiagnosticsLogger.shared.log("APP", "WidgetPane finished launching interactively")
            presentMainControlWindow(selecting: .allWidgets)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Always open & bring the main control window to the front when clicking the Dock icon
        // or reopening from Spotlight/Finder — even when desktop widget windows make `flag == true`
        // and even if the user previously closed the main window with the red X button.
        presentMainControlWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard didFinishLaunching else { return }
        // If the user clicked directly on a desktop widget (e.g. Play/Pause or Calculator),
        // don't pop open a closed main control window over their workspace.
        if isActivatingFromDesktopWidgetClick() {
            return
        }
        // Otherwise (Dock icon click, Spotlight/Finder launch, Cmd+Tab), always bring the
        // main control window to the front even if previously closed with the red X button.
        presentMainControlWindow()
    }

    private func isActivatingFromDesktopWidgetClick() -> Bool {
        if let eventWindow = NSApp.currentEvent?.window, eventWindow is DesktopWidgetWindow {
            return true
        }
        if ProcessInfo.processInfo.systemUptime - DesktopWidgetWindow.lastMouseDownUptime < 0.35 {
            return true
        }
        if (NSEvent.pressedMouseButtons & 3) != 0 {
            let mouseLoc = NSEvent.mouseLocation
            let hitWidget = NSApp.windows.contains { win in
                guard win is DesktopWidgetWindow, win.isVisible else { return false }
                return win.frame.contains(mouseLoc)
            }
            if hitWidget {
                return true
            }
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        for token in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            NotificationCenter.default.removeObserver(token)
        }
        workspaceObservers.removeAll()
        if let distributedOpenObserver {
            DistributedNotificationCenter.default().removeObserver(distributedOpenObserver)
            self.distributedOpenObserver = nil
        }
        GoogleIntegrationService.shared.stop()
        stockWidgetManager?.shutdown()
        customWidgetManager?.shutdown()
        weatherService?.stop()
        systemData.stop()
        audioAnalyzer.shutdown()
        mediaService.shutdown()
    }

    private func observeSystemSessionEvents() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let sessionObs = wsCenter.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.repinAllWidgetsToDesktop()
            }
        }
        let wakeObs = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.repinAllWidgetsToDesktop()
            }
        }
        let screenObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.repinAllWidgetsToDesktop()
            }
        }
        workspaceObservers = [sessionObs, wakeObs, screenObs]

        distributedOpenObserver = DistributedNotificationCenter.default().addObserver(
            forName: LaunchAtLoginManager.openMainWindowNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.presentMainControlWindow()
            }
        }
    }

    private func registerReopenAppleEventHandlers() {
        let mgr = NSAppleEventManager.shared()
        mgr.setEventHandler(
            self,
            andSelector: #selector(handleReopenAppleEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEReopenApplication)
        )
        mgr.setEventHandler(
            self,
            andSelector: #selector(handleReopenAppleEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEOpenApplication)
        )
    }

    @objc private func handleReopenAppleEvent(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard didFinishLaunching else { return }
        if event.eventID == AEEventID(kAEOpenApplication),
           let prop = event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData)),
           prop.enumCodeValue == DescType(keyAELaunchedAsLogInItem),
           settings.startInBackgroundAtLogin {
            return
        }
        presentMainControlWindow()
    }

    private func repinAllWidgetsToDesktop() {
        widgetController?.sendToDesktopLayer()
        stockWidgetManager?.repinAllToDesktopLayer()
        customWidgetManager?.repinAllToDesktopLayer()
    }

    private func presentMainControlWindow(
        selecting item: ControlSidebarItem? = nil,
        editingWidgetID: String? = nil
    ) {
        if !settings.isHiddenModeEnabled && NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            DispatchQueue.main.async { [weak self] in
                self?.repinAllWidgetsToDesktop()
            }
        }
        mainWindowController?.show(selecting: item, editingWidgetID: editingWidgetID)
    }

    // MARK: - Minimal Launcher Menu Bar

    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let symbol = NSImage(
                systemSymbolName: "sparkles.rectangle.stack",
                accessibilityDescription: "WidgetPane"
            )
            symbol?.isTemplate = true
            button.image = symbol
            button.toolTip = "WidgetPane"
        }

        menu.delegate = self

        let openAppItem = NSMenuItem(
            title: "Open WidgetPane…",
            action: #selector(openMainWindow),
            keyEquivalent: ","
        )
        openAppItem.target = self
        menu.addItem(openAppItem)

        menu.addItem(.separator())

        toggleAllWidgetsItem = NSMenuItem(
            title: "Hide All Widgets",
            action: #selector(toggleAllWidgets),
            keyEquivalent: ""
        )
        toggleAllWidgetsItem.target = self
        menu.addItem(toggleAllWidgetsItem)

        lockAllWidgetsItem = NSMenuItem(
            title: "Lock All Widgets",
            action: #selector(toggleLockAllWidgets),
            keyEquivalent: ""
        )
        lockAllWidgetsItem.target = self
        menu.addItem(lockAllWidgetsItem)

        launchAtLoginItem = NSMenuItem(
            title: "Launch at Login (Background)",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        hiddenModeItem = NSMenuItem(
            title: "Hidden Mode (Hide from Dock)",
            action: #selector(toggleHiddenMode),
            keyEquivalent: ""
        )
        hiddenModeItem.target = self
        menu.addItem(hiddenModeItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit WidgetPane",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
        refreshMenuState()
    }

    private func observeStateUpdates() {
        mediaService.$track
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncMusicWidgetVisibility(animated: true, immediateIdleHide: false)
                self?.syncAudioAnalyzerState()
            }
            .store(in: &cancellables)

        mediaService.$optimisticIsPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncMusicWidgetVisibility(animated: true, immediateIdleHide: false)
                self?.syncAudioAnalyzerState()
            }
            .store(in: &cancellables)
    }

    /// Coordinates the Music & Lyrics widget visibility with the "Hide When No Music Is Playing"
    /// preference, applying a 2-second grace delay when playback stops so track skips never flicker,
    /// while re-showing the widget immediately the instant playback resumes.
    private func syncMusicWidgetVisibility(animated: Bool, immediateIdleHide: Bool) {
        guard let controller = widgetController else { return }

        let userWantsVisible = settings.isMusicWidgetVisible
        let hideWhenIdle = settings.hideMusicWidgetWhenIdle
        let hasActivePlayback = mediaService.effectiveIsPlaying && !mediaService.track.isEmpty

        if hasActivePlayback {
            lastActivePlaybackDate = Date()
        }

        // User explicitly hid the Music widget
        guard userWantsVisible else {
            idleHideGraceWorkItem?.cancel()
            idleHideGraceWorkItem = nil
            settings.isMusicWidgetAutoHiddenForIdle = false
            controller.applyVisibility(false, animated: animated)
            return
        }

        // Auto-hide is disabled OR music is actively playing -> show immediately!
        if !hideWhenIdle || hasActivePlayback {
            idleHideGraceWorkItem?.cancel()
            idleHideGraceWorkItem = nil
            let wasAutoHidden = settings.isMusicWidgetAutoHiddenForIdle
            settings.isMusicWidgetAutoHiddenForIdle = false
            controller.applyVisibility(true, animated: animated && wasAutoHidden)
            return
        }

        // User wants visible + hideWhenIdle is ON + no music is currently playing
        if settings.isMusicWidgetAutoHiddenForIdle {
            return
        }

        let graceDuration: TimeInterval = 2.0
        let remainingGrace: TimeInterval = {
            if immediateIdleHide { return 0 }
            guard let lastPlayed = lastActivePlaybackDate else { return 0 }
            let elapsed = Date().timeIntervalSince(lastPlayed)
            return max(0, graceDuration - elapsed)
        }()

        if remainingGrace <= 0.05 {
            idleHideGraceWorkItem?.cancel()
            idleHideGraceWorkItem = nil
            settings.isMusicWidgetAutoHiddenForIdle = true
            controller.applyVisibility(false, animated: animated)
            DiagnosticsLogger.shared.log("MUSIC", "Auto-hid Music & Lyrics widget (no music playing)")
            return
        }

        // Already waiting on the grace timer; let it complete unless playback resumes
        guard idleHideGraceWorkItem == nil else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.idleHideGraceWorkItem = nil
            let stillIdle = !(self.mediaService.effectiveIsPlaying && !self.mediaService.track.isEmpty)
            if self.settings.isMusicWidgetVisible && self.settings.hideMusicWidgetWhenIdle && stillIdle {
                self.settings.isMusicWidgetAutoHiddenForIdle = true
                self.widgetController?.applyVisibility(false, animated: true)
                self.syncAudioAnalyzerState()
                DiagnosticsLogger.shared.log("MUSIC", "Auto-hid Music & Lyrics widget after 2s idle grace period")
            }
        }
        idleHideGraceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + remainingGrace, execute: work)
    }

    private func syncAudioAnalyzerState() {
        let widgetEffectivelyVisible = settings.isMusicWidgetVisible && !settings.isMusicWidgetAutoHiddenForIdle
        let shouldCapture = widgetEffectivelyVisible
            && settings.showVisualizer
            && mediaService.effectiveIsPlaying
            && !mediaService.track.isEmpty
        audioAnalyzer.updateDesiredState(
            enabled: widgetEffectivelyVisible && settings.showVisualizer,
            isPlaying: shouldCapture
        )
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshMenuState()
    }

    private var areAnyWidgetsVisible: Bool {
        if settings.isMusicWidgetVisible { return true }
        if let sw = stockWidgetManager, !sw.allWidgetsHidden { return true }
        if let cw = customWidgetManager, !cw.allWidgetsHidden { return true }
        return false
    }

    private var areAllWidgetsLocked: Bool {
        let musicLocked = settings.isPositionLocked
        let stockLocked = (stockWidgetManager?.installedKinds.isEmpty ?? true) ? true : (stockWidgetManager?.allWidgetsLocked ?? true)
        let customLocked = (customWidgetManager?.definitions.isEmpty ?? true) ? true : (customWidgetManager?.allWidgetsLocked ?? true)
        return musicLocked && stockLocked && customLocked
    }

    private func refreshMenuState() {
        toggleAllWidgetsItem.title = areAnyWidgetsVisible ? "Hide All Widgets" : "Show All Widgets"
        lockAllWidgetsItem.title = areAllWidgetsLocked ? "Unlock All Widgets" : "Lock All Widgets"
        lockAllWidgetsItem.state = areAllWidgetsLocked ? .on : .off
        launchAtLoginItem.state = settings.launchAtLoginEnabled ? .on : .off
        hiddenModeItem.state = settings.isHiddenModeEnabled ? .on : .off
    }

    private func applyHiddenMode(_ hidden: Bool) {
        let targetPolicy: NSApplication.ActivationPolicy = hidden ? .accessory : .regular
        if NSApp.activationPolicy() != targetPolicy {
            NSApp.setActivationPolicy(targetPolicy)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.repinAllWidgetsToDesktop()
            if !hidden {
                NSApp.activate(ignoringOtherApps: false)
            }
        }
        DiagnosticsLogger.shared.log(
            "APP",
            "Hidden Mode (Hide from Dock) -> \(hidden ? "ON (.accessory)" : "OFF (.regular)")"
        )
        refreshMenuState()
    }

    // MARK: - Actions

    @objc private func openMainWindow() {
        presentMainControlWindow()
    }

    @objc private func toggleLaunchAtLogin() {
        settings.launchAtLoginEnabled.toggle()
    }

    @objc private func toggleHiddenMode() {
        settings.isHiddenModeEnabled.toggle()
    }

    @objc private func toggleAllWidgets() {
        let targetVisible = !areAnyWidgetsVisible
        settings.isMusicWidgetVisible = targetVisible
        stockWidgetManager?.setAllVisible(targetVisible)
        customWidgetManager?.setAllVisible(targetVisible)
        DiagnosticsLogger.shared.log("APP", "Menu bar toggled all widgets visible=\(targetVisible)")
        refreshMenuState()
    }

    @objc private func toggleLockAllWidgets() {
        let targetLocked = !areAllWidgetsLocked
        settings.isPositionLocked = targetLocked
        stockWidgetManager?.setAllLocked(targetLocked)
        customWidgetManager?.setAllLocked(targetLocked)
        DiagnosticsLogger.shared.log("APP", "Menu bar toggled all widgets locked=\(targetLocked)")
        refreshMenuState()
    }

    @objc private func quitApp() {
        GoogleIntegrationService.shared.stop()
        stockWidgetManager?.shutdown()
        customWidgetManager?.shutdown()
        weatherService?.stop()
        systemData.stop()
        audioAnalyzer.shutdown()
        mediaService.shutdown()
        NSApp.terminate(nil)
    }
}
