import AppKit
import SwiftUI
import Combine

/// Desktop layer shared by all widget windows: strictly pinned 1 level above Finder's desktop icon layer
/// (`CGWindowLevelForKey(.desktopIconWindow) + 1`), so every widget control is 100% clickable and
/// interactive while staying billions of levels below `NSWindow.Level.normal` (0) and permanently
/// behind every normal app window (WidgetPane, Finder, Safari, Chrome, Terminal) on every Space.
enum DesktopLayer {
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    static let pillLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 5)
    static let collectionBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

    struct ObserverTokens {
        let spaceObserver: NSObjectProtocol
        let appActiveObserver: NSObjectProtocol
        let appResignObserver: NSObjectProtocol
        let workspaceAppObserver: NSObjectProtocol

        func invalidate() {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceAppObserver)
            NotificationCenter.default.removeObserver(appActiveObserver)
            NotificationCenter.default.removeObserver(appResignObserver)
        }
    }

    /// Applies strict desktop-layer window properties without re-ordering animations so
    /// Space switches never flash and widgets stay permanently below every normal app window.
    @MainActor
    static func pinToDesktop(_ window: NSWindow, forceOrderBack: Bool = false) {
        window.animationBehavior = .none
        if window.level != level {
            window.level = level
        }
        if window.collectionBehavior != collectionBehavior {
            window.collectionBehavior = collectionBehavior
        }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.canHide = false
        window.isExcludedFromWindowsMenu = true
        window.autorecalculatesKeyViewLoop = false
        if forceOrderBack && window.isVisible {
            window.orderBack(nil)
        }
        verifyBelowNormal(window, context: "pinToDesktop")
    }

    /// Runtime invariant check guaranteeing desktop windows stay strictly below `NSWindow.Level.normal`
    /// and are never floating panels.
    @MainActor
    @discardableResult
    static func verifyBelowNormal(_ window: NSWindow, context: String) -> Bool {
        let belowNormal = window.level.rawValue < NSWindow.Level.normal.rawValue
        let notFloating = !window.isFloatingPanel
        if !belowNormal {
            window.level = level
            DiagnosticsLogger.shared.log(
                "WINDOW-WARN",
                "\(context): corrected window level from >= normal to \(window.level.rawValue) (normal=\(NSWindow.Level.normal.rawValue))"
            )
        }
        if !notFloating {
            DiagnosticsLogger.shared.log(
                "WINDOW-WARN",
                "\(context): unexpected isFloatingPanel=true on \(type(of: window))"
            )
        }
        return window.level.rawValue < NSWindow.Level.normal.rawValue && !window.isFloatingPanel
    }

    /// Observes Space switches and app activation changes to verify desktop-layer properties
    /// without triggering disruptive window order animations.
    @MainActor
    static func observeLayerEvents(_ handler: @escaping @MainActor () -> Void) -> ObserverTokens {
        let spaceObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in handler() }
        }
        let workspaceObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in handler() }
        }
        let appObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in handler() }
        }
        let resignObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in handler() }
        }
        return ObserverTokens(
            spaceObserver: spaceObs,
            appActiveObserver: appObs,
            appResignObserver: resignObs,
            workspaceAppObserver: workspaceObs
        )
    }
}

/// Plain borderless `NSWindow` subclass (NOT `NSPanel`) for desktop widgets and transient desktop overlays.
/// Guarantees `isFloatingPanel == false` and enforces `level < NSWindow.Level.normal` at all times.
class DesktopWidgetWindow: NSWindow {
    /// Timestamp (`systemUptime`) of the most recent mouse-down inside any desktop widget window,
    /// used so clicking a desktop widget never unexpectedly re-opens a closed main control window.
    @MainActor static var lastMouseDownUptime: TimeInterval = 0

    /// When true, pins strictly to `DesktopLayer.level` (`desktopIconWindow + 1`).
    /// When false (e.g. hover pill), uses `allowedDesktopLevel` which is still strictly below `.normal`.
    var pinStrictlyToDesktop = true
    var allowedDesktopLevel: NSWindow.Level = DesktopLayer.level

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Keep macOS 26 .glassEffect() / NSGlassEffectView permanently in its vibrant active
    /// optical refraction state instead of degrading to unfocused/inactive milky frost.
    override var isKeyWindow: Bool { true }
    @objc var hasKeyAppearance: Bool { true }
    @objc var _hasKeyAppearance: Bool { true }
    @objc var _hasActiveAppearanceIgnoringKeyFocus: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            DesktopWidgetWindow.lastMouseDownUptime = ProcessInfo.processInfo.systemUptime
        }
        super.sendEvent(event)
    }

    override var level: NSWindow.Level {
        get { super.level }
        set {
            let safeTarget = pinStrictlyToDesktop ? DesktopLayer.level : allowedDesktopLevel
            if newValue.rawValue >= NSWindow.Level.normal.rawValue {
                super.level = safeTarget
            } else if pinStrictlyToDesktop && newValue != DesktopLayer.level {
                super.level = DesktopLayer.level
            } else {
                super.level = newValue
            }
        }
    }

    override func orderFront(_ sender: Any?) {
        enforceDesktopLevel()
        super.orderBack(nil)
    }

    override func orderFrontRegardless() {
        enforceDesktopLevel()
        super.orderBack(nil)
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        enforceDesktopLevel()
        super.orderBack(nil)
    }

    private func enforceDesktopLevel() {
        let target = pinStrictlyToDesktop ? DesktopLayer.level : allowedDesktopLevel
        if super.level != target || super.level.rawValue >= NSWindow.Level.normal.rawValue {
            super.level = target
        }
    }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChange: ((Bool) -> Void)?
    var onMouseDown: (() -> Void)?
    var canDragWindow: (() -> Bool)?
    /// Maps the raw dragged origin to a magnetically snapped origin.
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
        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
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

@MainActor
final class ControlInteractionState: ObservableObject {
    @Published var hoveredAction: MediaControlAction?
    @Published var pressedAction: MediaControlAction?
    @Published var hoveredLyricID: Int?
    @Published var pressedLyricID: Int?
    @Published var isHoveringProgress: Bool = false
    @Published var progressDragFraction: Double?
}

/// Transparent hit-target view inside the child overlay panel.
/// Guarantees immediate first-mouse click handling without stealing focus or conflicting with window dragging.
private final class OverlayHitControl: NSView {
    let action: MediaControlAction
    var onTrigger: ((MediaControlAction) -> Void)?
    var onHoverChange: ((MediaControlAction, Bool) -> Void)?
    var onPressChange: ((MediaControlAction, Bool) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isPressedInside = false

    init(frame: NSRect, action: MediaControlAction) {
        self.action = action
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set { }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(action, true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(action, false)
        if isPressedInside {
            isPressedInside = false
            onPressChange?(action, false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        isPressedInside = true
        onPressChange?(action, true)
    }

    override func mouseDragged(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(localPoint)
        if inside != isPressedInside {
            isPressedInside = inside
            onPressChange?(action, inside)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        let shouldFire = isPressedInside || bounds.contains(localPoint)
        isPressedInside = false
        onPressChange?(action, false)
        if shouldFire {
            onTrigger?(action)
        }
    }
}

/// Transparent hit-target view for individual synced lyric lines inside the lyrics overlay panel.
/// - Registers first-mouse taps immediately in both Locked and Unlocked modes without stealing focus.
/// - Differentiates click (seek) vs drag (move widget when unlocked, >4pt threshold).
/// - Forwards scroll wheel and right-click events cleanly to the main SwiftUI hosting view.
private final class LyricOverlayHitControl: NSView {
    let lineID: Int
    let time: TimeInterval

    var canDragWindow: (() -> Bool)?
    var onSeek: ((Int, TimeInterval) -> Void)?
    var onHoverChange: ((Int, Bool) -> Void)?
    var onPressChange: ((Int, Bool) -> Void)?
    var onDragStart: (() -> Void)?
    var onDragDelta: ((CGPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onScrollWheel: ((NSEvent) -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isPressedInside = false
    private var didDrag = false
    private var downScreenPoint: CGPoint = .zero

    init(frame: NSRect, lineID: Int, time: TimeInterval) {
        self.lineID = lineID
        self.time = time
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set { }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(lineID, true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(lineID, false)
        if isPressedInside && !didDrag {
            isPressedInside = false
            onPressChange?(lineID, false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        downScreenPoint = NSEvent.mouseLocation
        didDrag = false
        isPressedInside = true
        onPressChange?(lineID, true)
    }

    override func mouseDragged(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        let dx = current.x - downScreenPoint.x
        let dy = current.y - downScreenPoint.y

        if !didDrag && (canDragWindow?() ?? false) && hypot(dx, dy) > 4.0 {
            didDrag = true
            isPressedInside = false
            onPressChange?(lineID, false)
            onDragStart?()
        }

        if didDrag {
            onDragDelta?(CGPoint(x: dx, y: dy))
        } else {
            let localPoint = convert(event.locationInWindow, from: nil)
            let inside = bounds.contains(localPoint)
            if inside != isPressedInside {
                isPressedInside = inside
                onPressChange?(lineID, inside)
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag {
            didDrag = false
            isPressedInside = false
            onPressChange?(lineID, false)
            onDragEnd?()
            return
        }

        let localPoint = convert(event.locationInWindow, from: nil)
        let shouldFire = isPressedInside || bounds.contains(localPoint)
        isPressedInside = false
        onPressChange?(lineID, false)
        if shouldFire {
            onSeek?(lineID, time)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        onScrollWheel?(event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
}

/// Transparent hit-target view for the playback progress scrubber bar.
/// Handles tap and drag scrubbing without stealing window focus or triggering window drag.
private final class ProgressScrubberHitControl: NSView {
    var onHoverChange: ((Bool) -> Void)?
    var onDragFraction: ((Double) -> Void)?
    var onCommitFraction: ((Double) -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isScrubbing = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set { }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        if !isScrubbing {
            onHoverChange?(false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        isScrubbing = true
        onHoverChange?(true)
        onDragFraction?(fraction(for: event))
    }

    override func mouseDragged(with event: NSEvent) {
        guard isScrubbing else { return }
        onDragFraction?(fraction(for: event))
    }

    override func mouseUp(with event: NSEvent) {
        guard isScrubbing else { return }
        let target = fraction(for: event)
        isScrubbing = false
        let local = convert(event.locationInWindow, from: nil)
        if !bounds.contains(local) {
            onHoverChange?(false)
        }
        onCommitFraction?(target)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    private func fraction(for event: NSEvent) -> Double {
        let local = convert(event.locationInWindow, from: nil)
        let w = max(1, bounds.width)
        return min(max(Double(local.x / w), 0.0), 1.0)
    }
}

@MainActor
final class DesktopWidgetWindowController: NSObject, NSWindowDelegate {
    let panel: DesktopWidgetWindow
    private let controlsOverlayPanel: DesktopWidgetWindow
    private let controlsOverlayView: NSView
    private let lyricsOverlayPanel: DesktopWidgetWindow
    private let lyricsOverlayView: NSView
    private let progressOverlayPanel: DesktopWidgetWindow
    private let progressOverlayView: ProgressScrubberHitControl
    private let settings: SettingsStore
    private let mediaService: MediaControlService
    private let audioAnalyzer: AudioAnalyzerService
    private let gridEngine: DesktopGridEngine
    private let pillController = WidgetQuickActionPillController()
    private let interactionState = ControlInteractionState()
    private var currentSize: WidgetSize
    private var latestButtonFrames: [ControlButtonFrame] = []
    private var latestLyricFrames: [LyricLineFrame] = []
    private var latestProgressFrame: CGRect = .zero
    private var pendingLyricFrames: [LyricLineFrame]?
    private var lyricsOverlaySyncWorkItem: DispatchWorkItem?
    private var isDraggingFromLyric = false
    private var lyricDragStartOrigin: CGPoint = .zero
    private var isVisibleOnDesktop = false
    private var visibilityTransitionToken: UInt64 = 0
    private var isProgrammaticMove = false
    private var dragCheckTimer: Timer?
    private var isTrackingBackgroundDrag = false
    private var moveSaveWorkItem: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    private var layerObservers: DesktopLayer.ObserverTokens?
    var onOpenMusicSettings: (() -> Void)?

    init(
        settings: SettingsStore,
        mediaService: MediaControlService,
        audioAnalyzer: AudioAnalyzerService,
        gridEngine: DesktopGridEngine
    ) {
        self.settings = settings
        self.mediaService = mediaService
        self.audioAnalyzer = audioAnalyzer
        self.gridEngine = gridEngine
        self.currentSize = settings.musicWidgetSize

        let initialSize = settings.musicWidgetSize.windowSize
        let desktopLevel = DesktopLayer.level

        let mainPanel = DesktopWidgetWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        mainPanel.pinStrictlyToDesktop = true
        mainPanel.level = desktopLevel
        mainPanel.collectionBehavior = DesktopLayer.collectionBehavior
        mainPanel.isOpaque = false
        mainPanel.backgroundColor = .clear
        mainPanel.hasShadow = false
        mainPanel.hidesOnDeactivate = false
        mainPanel.canHide = false
        mainPanel.isExcludedFromWindowsMenu = true
        mainPanel.ignoresMouseEvents = false
        mainPanel.isMovableByWindowBackground = false
        mainPanel.isReleasedWhenClosed = false
        mainPanel.acceptsMouseMovedEvents = true
        mainPanel.animationBehavior = .none
        self.panel = mainPanel

        // Always-active transparent click-catcher overlay for Previous / Play-Pause / Next.
        // Works identically in both Locked (lyrics click-through) and Unlocked (background drag) modes.
        let overlay = DesktopWidgetWindow(
            contentRect: NSRect(origin: .zero, size: CGSize(width: 10, height: 10)),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        overlay.pinStrictlyToDesktop = true
        overlay.level = desktopLevel
        overlay.collectionBehavior = DesktopLayer.collectionBehavior
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.hidesOnDeactivate = false
        overlay.canHide = false
        overlay.isExcludedFromWindowsMenu = true
        overlay.isMovableByWindowBackground = false
        overlay.ignoresMouseEvents = false
        overlay.isReleasedWhenClosed = false
        overlay.acceptsMouseMovedEvents = true
        overlay.animationBehavior = .none
        self.controlsOverlayPanel = overlay

        let overlayContainer = NSView(frame: NSRect(origin: .zero, size: CGSize(width: 10, height: 10)))
        overlayContainer.wantsLayer = true
        overlayContainer.layer?.backgroundColor = NSColor.clear.cgColor
        overlay.contentView = overlayContainer
        self.controlsOverlayView = overlayContainer

        // Transparent overlay window for tap-to-seek lyric lines.
        // Works without stealing window focus in both Locked and Unlocked modes.
        let lyricsOverlay = DesktopWidgetWindow(
            contentRect: NSRect(origin: .zero, size: CGSize(width: 10, height: 10)),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        lyricsOverlay.pinStrictlyToDesktop = true
        lyricsOverlay.level = desktopLevel
        lyricsOverlay.collectionBehavior = DesktopLayer.collectionBehavior
        lyricsOverlay.isOpaque = false
        lyricsOverlay.backgroundColor = .clear
        lyricsOverlay.hasShadow = false
        lyricsOverlay.hidesOnDeactivate = false
        lyricsOverlay.canHide = false
        lyricsOverlay.isExcludedFromWindowsMenu = true
        lyricsOverlay.isMovableByWindowBackground = false
        lyricsOverlay.ignoresMouseEvents = false
        lyricsOverlay.isReleasedWhenClosed = false
        lyricsOverlay.acceptsMouseMovedEvents = true
        lyricsOverlay.animationBehavior = .none
        self.lyricsOverlayPanel = lyricsOverlay

        let lyricsContainer = NSView(frame: NSRect(origin: .zero, size: CGSize(width: 10, height: 10)))
        lyricsContainer.wantsLayer = true
        lyricsContainer.layer?.backgroundColor = NSColor.clear.cgColor
        lyricsOverlay.contentView = lyricsContainer
        self.lyricsOverlayView = lyricsContainer

        // Transparent overlay window for tap/drag playback progress scrubber.
        let progressOverlay = DesktopWidgetWindow(
            contentRect: NSRect(origin: .zero, size: CGSize(width: 10, height: 10)),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        progressOverlay.pinStrictlyToDesktop = true
        progressOverlay.level = desktopLevel
        progressOverlay.collectionBehavior = DesktopLayer.collectionBehavior
        progressOverlay.isOpaque = false
        progressOverlay.backgroundColor = .clear
        progressOverlay.hasShadow = false
        progressOverlay.hidesOnDeactivate = false
        progressOverlay.canHide = false
        progressOverlay.isExcludedFromWindowsMenu = true
        progressOverlay.isMovableByWindowBackground = false
        progressOverlay.ignoresMouseEvents = false
        progressOverlay.isReleasedWhenClosed = false
        progressOverlay.acceptsMouseMovedEvents = true
        progressOverlay.animationBehavior = .none
        self.progressOverlayPanel = progressOverlay

        let scrubberHit = ProgressScrubberHitControl(frame: NSRect(origin: .zero, size: CGSize(width: 10, height: 10)))
        progressOverlay.contentView = scrubberHit
        self.progressOverlayView = scrubberHit

        super.init()
        mainPanel.delegate = self

        scrubberHit.onHoverChange = { [weak self] hovering in
            self?.interactionState.isHoveringProgress = hovering
        }
        scrubberHit.onDragFraction = { [weak self] frac in
            guard let self, self.mediaService.track.duration > 0 else { return }
            self.interactionState.progressDragFraction = frac
        }
        scrubberHit.onCommitFraction = { [weak self] frac in
            guard let self else { return }
            self.interactionState.progressDragFraction = nil
            let duration = self.mediaService.track.duration
            guard duration > 0 else { return }
            self.mediaService.seek(to: frac * duration)
        }
        scrubberHit.onRightClick = { [weak self] event in
            self?.forwardRightClick(event)
        }

        let rootView = MusicLyricsWidgetView(
            mediaService: mediaService,
            settings: settings,
            audioAnalyzer: audioAnalyzer,
            interactionState: interactionState,
            onAction: { [weak mediaService] action in
                mediaService?.perform(action)
            },
            onSeek: { [weak mediaService] time in
                mediaService?.seek(to: time)
            },
            onSeekLyric: { [weak mediaService] time, lineID in
                mediaService?.seekToLyricLine(at: time, lineIndex: lineID)
            },
            onResetPosition: { [weak self] in
                self?.resetPosition()
            },
            onButtonFramesChanged: { [weak self] frames in
                self?.updateButtonFrames(frames)
            },
            onLyricFramesChanged: { [weak self] frames in
                self?.updateLyricFrames(frames)
            },
            onProgressFrameChanged: { [weak self] rect in
                self?.updateProgressFrame(rect)
            }
        )

        let hostingView = FirstMouseHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.autoresizingMask = [.width, .height]
        hostingView.frame = NSRect(origin: .zero, size: initialSize)
        hostingView.onHoverChange = { [weak self] hovering in
            self?.handleHoverChange(hovering)
        }
        hostingView.onMouseDown = { [weak self] in
            self?.showQuickActionPillIfUnlocked()
        }
        hostingView.canDragWindow = { [weak self] in
            !(self?.settings.isPositionLocked ?? true)
        }
        hostingView.snapOrigin = { [weak self] raw in
            self?.liveSnap(raw) ?? raw
        }
        hostingView.onDragEnd = { [weak self] in
            self?.finishDragWithSpringSnap()
        }
        mainPanel.contentView = hostingView

        let startOrigin = settings.savedOrigin
            .map { settings.clampedOrigin($0, for: settings.musicWidgetSize) }
            ?? settings.defaultOrigin(for: settings.musicWidgetSize)
        setOriginProgrammatically(startOrigin)
        registerFrameInGrid()

        layerObservers = DesktopLayer.observeLayerEvents { [weak self] in
            self?.sendToDesktopLayer()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clampToScreens()
            }
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        layerObservers?.invalidate()
    }

    /// Re-verify desktop-layer pinning without flashing animations.
    func sendToDesktopLayer() {
        DesktopLayer.pinToDesktop(panel, forceOrderBack: false)
        DesktopLayer.pinToDesktop(controlsOverlayPanel, forceOrderBack: false)
        DesktopLayer.pinToDesktop(lyricsOverlayPanel, forceOrderBack: false)
        DesktopLayer.pinToDesktop(progressOverlayPanel, forceOrderBack: false)
    }

    func diagnosticSummary() -> String {
        let f = panel.frame
        let belowNormal = panel.level.rawValue < NSWindow.Level.normal.rawValue
        return "MusicLyricsWidget: class=\(type(of: panel)) visible=\(panel.isVisible) level=\(panel.level.rawValue) belowNormal=\(belowNormal) isFloating=\(panel.isFloatingPanel) isKeyWindow=\(panel.isKeyWindow) hasKeyAppearance=\(panel.hasKeyAppearance) canBecomeKey=\(panel.canBecomeKey) frame=(\(Int(f.origin.x)),\(Int(f.origin.y)),\(Int(f.width))x\(Int(f.height)))"
    }

    func show(animated: Bool = false) {
        visibilityTransitionToken &+= 1
        let wasVisible = isVisibleOnDesktop && panel.isVisible
        isVisibleOnDesktop = true
        panel.pinStrictlyToDesktop = true
        DesktopLayer.pinToDesktop(panel, forceOrderBack: false)

        if animated && !wasVisible {
            panel.alphaValue = 0.0
        } else {
            panel.alphaValue = 1.0
        }

        panel.orderBack(nil)
        registerFrameInGrid()
        syncOverlayState()
        syncLyricsOverlayState()
        syncProgressOverlayState()
        panel.orderBack(nil)

        if animated && !wasVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
            }
        }

        DesktopLayer.verifyBelowNormal(panel, context: "MusicLyricsWidget.show")
        DiagnosticsLogger.shared.logWindowState("MusicLyricsWidget(show)", window: panel)
    }

    func hide(animated: Bool = false) {
        visibilityTransitionToken &+= 1
        let token = visibilityTransitionToken
        let wasVisible = isVisibleOnDesktop && panel.isVisible
        isVisibleOnDesktop = false
        lyricsOverlaySyncWorkItem?.cancel()
        lyricsOverlaySyncWorkItem = nil
        pillController.hideImmediately()
        gridEngine.unregister(id: SettingsStore.musicWidgetID)
        detachOverlay()
        detachLyricsOverlay()
        detachProgressOverlay()

        if animated && wasVisible {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.26
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.visibilityTransitionToken == token else { return }
                    self.panel.orderOut(nil)
                    self.panel.alphaValue = 1.0
                }
            })
        } else {
            panel.orderOut(nil)
            panel.alphaValue = 1.0
        }
    }

    func applyVisibility(_ visible: Bool, animated: Bool = false) {
        if visible {
            show(animated: animated)
        } else {
            hide(animated: animated)
        }
    }

    func applySize(_ newSize: WidgetSize) {
        guard newSize != currentSize else { return }

        let oldFrame = panel.frame
        let newWindowSize = newSize.windowSize

        let center = CGPoint(x: oldFrame.midX, y: oldFrame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let anchorRight = screen.map { center.x >= $0.frame.midX } ?? true

        let newOriginX = anchorRight ? (oldFrame.maxX - newWindowSize.width) : oldFrame.minX
        let newOriginY = oldFrame.maxY - newWindowSize.height
        let clampedOrigin = settings.clampedOrigin(CGPoint(x: newOriginX, y: newOriginY), for: newSize)

        currentSize = newSize
        isProgrammaticMove = true
        panel.setFrame(NSRect(origin: clampedOrigin, size: newWindowSize), display: true, animate: false)
        isProgrammaticMove = false
        settings.saveOrigin(clampedOrigin)
        registerFrameInGrid()
        pillController.updatePosition()

        if isVisibleOnDesktop {
            syncOverlayState()
            syncLyricsOverlayState()
            syncProgressOverlayState()
        }
    }

    func applyLock(_ locked: Bool) {
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = false
        if locked {
            pillController.hideImmediately()
        }
        syncOverlayState()
        syncLyricsOverlayState()
        syncProgressOverlayState()
    }

    func resetPosition() {
        settings.clearSavedOrigin()
        let origin = settings.defaultOrigin(for: currentSize)
        setOriginProgrammatically(origin)
        settings.saveOrigin(origin)
        registerFrameInGrid()
        pillController.updatePosition()
        syncOverlayState()
        syncLyricsOverlayState()
        syncProgressOverlayState()
    }

    func setOriginFromCanvas(_ origin: CGPoint) {
        let clamped = settings.clampedOrigin(origin, for: currentSize)
        setOriginProgrammatically(clamped)
        settings.saveOrigin(clamped)
        registerFrameInGrid()
        pillController.updatePosition()
        if isVisibleOnDesktop {
            positionOverlayWindow()
            positionLyricsOverlayWindow()
            positionProgressOverlayWindow()
        }
    }

    private func registerFrameInGrid() {
        let cardFrame = panel.frame.insetBy(dx: WidgetSize.windowShadowInset, dy: WidgetSize.windowShadowInset)
        gridEngine.register(id: SettingsStore.musicWidgetID, visualFrame: cardFrame)
    }

    private func handleHoverChange(_ hovering: Bool) {
        if hovering {
            showQuickActionPillIfUnlocked()
        } else {
            pillController.scheduleHide()
        }
    }

    private func showQuickActionPillIfUnlocked() {
        guard isVisibleOnDesktop, !settings.isPositionLocked else { return }
        pillController.show(
            attachedTo: panel,
            shadowInset: WidgetSize.windowShadowInset,
            actions: QuickActionPillActions(
                currentSize: currentSize,
                showSizePresets: true,
                showEditButton: true,
                showEditJSON: false,
                editLabel: "Open Music & Lyrics Settings",
                onSelectSize: { [weak self] sz in
                    guard let self else { return }
                    self.settings.musicWidgetSize = sz
                    self.showQuickActionPillIfUnlocked()
                },
                onEdit: { [weak self] in
                    self?.onOpenMusicSettings?()
                },
                onLock: { [weak self] in
                    self?.settings.isPositionLocked = true
                },
                onRemove: { [weak self] in
                    self?.settings.isMusicWidgetVisible = false
                }
            )
        )
    }

    private func liveSnap(_ raw: CGPoint) -> CGPoint {
        let result = gridEngine.snap(
            widgetID: SettingsStore.musicWidgetID,
            proposedWindowOrigin: raw,
            windowSize: panel.frame.size,
            shadowInset: WidgetSize.windowShadowInset
        )
        gridEngine.showGuides(result.guides, on: panel.screen)
        return result.origin
    }

    private func finishDragWithSpringSnap() {
        defer { gridEngine.endDrag(widgetID: SettingsStore.musicWidgetID) }
        let result = gridEngine.snap(
            widgetID: SettingsStore.musicWidgetID,
            proposedWindowOrigin: panel.frame.origin,
            windowSize: panel.frame.size,
            shadowInset: WidgetSize.windowShadowInset
        )
        gridEngine.showGuides(result.guides, on: panel.screen)
        isProgrammaticMove = true
        gridEngine.animateSpringSettle(window: panel, to: result.origin) { [weak self] in
            guard let self else { return }
            self.isProgrammaticMove = false
            self.settings.saveOrigin(self.panel.frame.origin)
            self.registerFrameInGrid()
            self.pillController.updatePosition()
            if self.isVisibleOnDesktop {
                self.positionOverlayWindow()
                self.positionLyricsOverlayWindow()
                self.positionProgressOverlayWindow()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                self?.gridEngine.hideGuides()
            }
        }
    }

    private func startBackgroundDragMonitor() {
        guard !isTrackingBackgroundDrag else { return }
        isTrackingBackgroundDrag = true
        dragCheckTimer?.invalidate()
        dragCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] t in
            Task { @MainActor [weak self] in
                guard let self else { t.invalidate(); return }
                if (NSEvent.pressedMouseButtons & 1) == 0 {
                    t.invalidate()
                    self.dragCheckTimer = nil
                    self.isTrackingBackgroundDrag = false
                    self.finishDragWithSpringSnap()
                }
            }
        }
    }

    private func clampToScreens() {
        let clamped = settings.clampedOrigin(panel.frame.origin, for: currentSize)
        if clamped != panel.frame.origin {
            setOriginProgrammatically(clamped)
            settings.saveOrigin(clamped)
            syncOverlayState()
            syncLyricsOverlayState()
            syncProgressOverlayState()
        }
    }

    private func setOriginProgrammatically(_ origin: CGPoint) {
        isProgrammaticMove = true
        panel.setFrameOrigin(origin)
        isProgrammaticMove = false
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove else { return }
        let origin = panel.frame.origin

        registerFrameInGrid()
        pillController.updatePosition()

        if !isDraggingFromLyric {
            startBackgroundDragMonitor()
        }

        moveSaveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.settings.saveOrigin(origin)
        }
        moveSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)

        if isVisibleOnDesktop {
            positionOverlayWindow()
            positionLyricsOverlayWindow()
            positionProgressOverlayWindow()
        }
    }

    // MARK: - Always-Reliable Controls Hit Overlay (Locked & Unlocked)

    private func updateButtonFrames(_ frames: [ControlButtonFrame]) {
        guard frames != latestButtonFrames else { return }
        latestButtonFrames = frames
        if isVisibleOnDesktop {
            syncOverlayState()
        }
    }

    private func syncOverlayState() {
        guard isVisibleOnDesktop, !latestButtonFrames.isEmpty else {
            detachOverlay()
            return
        }
        rebuildOverlayControls()
        positionOverlayWindow()
        if controlsOverlayPanel.parent !== panel {
            panel.addChildWindow(controlsOverlayPanel, ordered: .above)
        }
        controlsOverlayPanel.level = DesktopLayer.level
        controlsOverlayPanel.order(.above, relativeTo: panel.windowNumber)
        panel.orderBack(nil)
    }

    private func detachOverlay() {
        interactionState.hoveredAction = nil
        interactionState.pressedAction = nil
        if controlsOverlayPanel.parent === panel {
            panel.removeChildWindow(controlsOverlayPanel)
        }
        controlsOverlayPanel.orderOut(nil)
    }

    private func positionOverlayWindow() {
        let validFrames = latestButtonFrames.filter { $0.rect.width > 1 && $0.rect.height > 1 }
        guard let unionSwiftUI = validFrames.reduce(nil, { partial, item in
            partial.map { $0.union(item.rect) } ?? item.rect
        }) else {
            detachOverlay()
            return
        }

        let panelHeight = panel.frame.height
        let flippedY = panelHeight - unionSwiftUI.maxY
        let screenRect = NSRect(
            x: panel.frame.origin.x + unionSwiftUI.minX,
            y: panel.frame.origin.y + flippedY,
            width: unionSwiftUI.width,
            height: unionSwiftUI.height
        )
        controlsOverlayPanel.setFrame(screenRect, display: true)
    }

    private func rebuildOverlayControls() {
        controlsOverlayView.subviews.forEach { $0.removeFromSuperview() }

        let validFrames = latestButtonFrames.filter { $0.rect.width > 1 && $0.rect.height > 1 }
        guard let unionSwiftUI = validFrames.reduce(nil, { partial, item in
            partial.map { $0.union(item.rect) } ?? item.rect
        }) else { return }

        for item in validFrames {
            guard let action = MediaControlAction(rawValue: item.id) else { continue }
            let localX = item.rect.minX - unionSwiftUI.minX
            let localY = unionSwiftUI.maxY - item.rect.maxY
            let hitView = OverlayHitControl(
                frame: NSRect(x: localX, y: localY, width: item.rect.width, height: item.rect.height),
                action: action
            )
            hitView.onTrigger = { [weak self] triggeredAction in
                self?.mediaService.perform(triggeredAction)
            }
            hitView.onHoverChange = { [weak self] hoveredAction, isHovered in
                guard let self else { return }
                if isHovered {
                    self.interactionState.hoveredAction = hoveredAction
                } else if self.interactionState.hoveredAction == hoveredAction {
                    self.interactionState.hoveredAction = nil
                }
            }
            hitView.onPressChange = { [weak self] pressedAction, isPressed in
                guard let self else { return }
                if isPressed {
                    self.interactionState.pressedAction = pressedAction
                } else if self.interactionState.pressedAction == pressedAction {
                    self.interactionState.pressedAction = nil
                }
            }
            controlsOverlayView.addSubview(hitView)
        }
    }

    // MARK: - Always-Reliable Tap-to-Seek Lyrics Overlay (Locked & Unlocked)

    private func updateLyricFrames(_ frames: [LyricLineFrame]) {
        // Quantize to 2pt to avoid churning subviews on sub-pixel spring settling
        let quantized = frames.map { item in
            LyricLineFrame(
                id: item.id,
                time: item.time,
                rect: CGRect(
                    x: (item.rect.minX / 2.0).rounded() * 2.0,
                    y: (item.rect.minY / 2.0).rounded() * 2.0,
                    width: (item.rect.width / 2.0).rounded() * 2.0,
                    height: (item.rect.height / 2.0).rounded() * 2.0
                )
            )
        }
        if isDraggingFromLyric {
            pendingLyricFrames = quantized
            return
        }
        guard quantized != latestLyricFrames else { return }
        latestLyricFrames = quantized
        guard isVisibleOnDesktop else { return }

        lyricsOverlaySyncWorkItem?.cancel()
        if quantized.isEmpty {
            detachLyricsOverlay()
            return
        }
        // Debounce overlay hit-view rebuilds so smooth 60fps lyric scroll animations
        // never incur per-frame NSView reconstruction or WindowServer z-order flushes.
        let work = DispatchWorkItem { [weak self] in
            self?.syncLyricsOverlayState()
        }
        lyricsOverlaySyncWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
    }

    private func syncLyricsOverlayState() {
        let validFrames = latestLyricFrames.filter { $0.rect.width > 4 && $0.rect.height > 4 }
        guard isVisibleOnDesktop, !validFrames.isEmpty else {
            detachLyricsOverlay()
            return
        }
        rebuildLyricsOverlayControls(validFrames: validFrames)
        positionLyricsOverlayWindow(validFrames: validFrames)
        if lyricsOverlayPanel.parent !== panel {
            panel.addChildWindow(lyricsOverlayPanel, ordered: .above)
        }
        lyricsOverlayPanel.level = DesktopLayer.level
        lyricsOverlayPanel.order(.above, relativeTo: panel.windowNumber)
        panel.orderBack(nil)
    }

    private func detachLyricsOverlay() {
        interactionState.hoveredLyricID = nil
        interactionState.pressedLyricID = nil
        if lyricsOverlayPanel.parent === panel {
            panel.removeChildWindow(lyricsOverlayPanel)
        }
        lyricsOverlayPanel.orderOut(nil)
    }

    private func positionLyricsOverlayWindow(validFrames: [LyricLineFrame]? = nil) {
        let frames = validFrames ?? latestLyricFrames.filter { $0.rect.width > 4 && $0.rect.height > 4 }
        guard let unionSwiftUI = frames.reduce(nil, { partial, item in
            partial.map { $0.union(item.rect) } ?? item.rect
        }) else {
            detachLyricsOverlay()
            return
        }

        let panelHeight = panel.frame.height
        let flippedY = panelHeight - unionSwiftUI.maxY
        let screenRect = NSRect(
            x: panel.frame.origin.x + unionSwiftUI.minX,
            y: panel.frame.origin.y + flippedY,
            width: unionSwiftUI.width,
            height: unionSwiftUI.height
        )
        lyricsOverlayPanel.setFrame(screenRect, display: true)
    }

    private func rebuildLyricsOverlayControls(validFrames: [LyricLineFrame]) {
        lyricsOverlayView.subviews.forEach { $0.removeFromSuperview() }

        guard let unionSwiftUI = validFrames.reduce(nil, { partial, item in
            partial.map { $0.union(item.rect) } ?? item.rect
        }) else { return }

        for item in validFrames {
            let localX = item.rect.minX - unionSwiftUI.minX
            let localY = unionSwiftUI.maxY - item.rect.maxY
            let hitView = LyricOverlayHitControl(
                frame: NSRect(x: localX, y: localY, width: item.rect.width, height: item.rect.height),
                lineID: item.id,
                time: item.time
            )
            hitView.canDragWindow = { [weak self] in
                guard let self else { return false }
                return !self.settings.isPositionLocked
            }
            hitView.onSeek = { [weak self] lineID, time in
                self?.mediaService.seekToLyricLine(at: time, lineIndex: lineID)
            }
            hitView.onHoverChange = { [weak self] lineID, isHovered in
                guard let self else { return }
                if isHovered {
                    self.interactionState.hoveredLyricID = lineID
                } else if self.interactionState.hoveredLyricID == lineID {
                    self.interactionState.hoveredLyricID = nil
                }
            }
            hitView.onPressChange = { [weak self] lineID, isPressed in
                guard let self else { return }
                if isPressed {
                    self.interactionState.pressedLyricID = lineID
                } else if self.interactionState.pressedLyricID == lineID {
                    self.interactionState.pressedLyricID = nil
                }
            }
            hitView.onDragStart = { [weak self] in
                guard let self else { return }
                self.isDraggingFromLyric = true
                self.lyricDragStartOrigin = self.panel.frame.origin
            }
            hitView.onDragDelta = { [weak self] delta in
                guard let self else { return }
                let newOrigin = CGPoint(
                    x: self.lyricDragStartOrigin.x + delta.x,
                    y: self.lyricDragStartOrigin.y + delta.y
                )
                self.setOriginProgrammatically(self.liveSnap(newOrigin))
                self.registerFrameInGrid()
                self.pillController.updatePosition()
                self.positionOverlayWindow()
                self.positionLyricsOverlayWindow()
                self.positionProgressOverlayWindow()
            }
            hitView.onDragEnd = { [weak self] in
                guard let self else { return }
                self.isDraggingFromLyric = false
                self.finishDragWithSpringSnap()
                if let pending = self.pendingLyricFrames {
                    self.pendingLyricFrames = nil
                    self.latestLyricFrames = pending
                    self.syncLyricsOverlayState()
                }
            }
            hitView.onScrollWheel = { [weak self] event in
                self?.panel.contentView?.scrollWheel(with: event)
            }
            hitView.onRightClick = { [weak self] event in
                self?.forwardRightClick(event)
            }
            lyricsOverlayView.addSubview(hitView)
        }
        lyricsOverlayPanel.invalidateCursorRects(for: lyricsOverlayView)
    }

    // MARK: - Always-Reliable Progress Scrubber Overlay (Locked & Unlocked)

    private func updateProgressFrame(_ rect: CGRect) {
        let quantized = CGRect(
            x: rect.minX.rounded(),
            y: rect.minY.rounded(),
            width: rect.width.rounded(),
            height: rect.height.rounded()
        )
        guard quantized != latestProgressFrame else { return }
        latestProgressFrame = quantized
        if isVisibleOnDesktop {
            syncProgressOverlayState()
        }
    }

    private func syncProgressOverlayState() {
        guard isVisibleOnDesktop,
              currentSize != .size1x1,
              latestProgressFrame.width > 10,
              latestProgressFrame.height > 4 else {
            detachProgressOverlay()
            return
        }
        positionProgressOverlayWindow()
        if progressOverlayPanel.parent !== panel {
            panel.addChildWindow(progressOverlayPanel, ordered: .above)
        }
        progressOverlayPanel.level = DesktopLayer.level
        progressOverlayPanel.order(.above, relativeTo: panel.windowNumber)
        panel.orderBack(nil)
        progressOverlayPanel.invalidateCursorRects(for: progressOverlayView)
    }

    private func detachProgressOverlay() {
        interactionState.isHoveringProgress = false
        interactionState.progressDragFraction = nil
        if progressOverlayPanel.parent === panel {
            panel.removeChildWindow(progressOverlayPanel)
        }
        progressOverlayPanel.orderOut(nil)
    }

    private func positionProgressOverlayWindow() {
        guard latestProgressFrame.width > 10, latestProgressFrame.height > 4 else { return }
        let padY: CGFloat = 3
        let panelHeight = panel.frame.height
        let flippedY = panelHeight - (latestProgressFrame.maxY + padY)
        let screenRect = NSRect(
            x: panel.frame.origin.x + latestProgressFrame.minX,
            y: panel.frame.origin.y + flippedY,
            width: latestProgressFrame.width,
            height: latestProgressFrame.height + padY * 2
        )
        progressOverlayPanel.setFrame(screenRect, display: true)
        progressOverlayView.frame = NSRect(origin: .zero, size: screenRect.size)
    }

    private func forwardRightClick(_ event: NSEvent) {
        guard let contentView = panel.contentView else { return }
        let screenPoint = NSEvent.mouseLocation
        let windowPoint = panel.convertPoint(fromScreen: screenPoint)
        if let forwarded = NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: windowPoint,
            modifierFlags: event.modifierFlags,
            timestamp: event.timestamp,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: event.eventNumber,
            clickCount: event.clickCount,
            pressure: event.pressure
        ) {
            contentView.rightMouseDown(with: forwarded)
        }
    }
}
