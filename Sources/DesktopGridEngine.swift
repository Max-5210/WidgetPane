import AppKit
import SwiftUI
import Combine

// MARK: - Alignment Guide Model

struct AlignmentGuideLine: Identifiable, Equatable {
    enum Orientation {
        case vertical
        case horizontal
    }
    let id: String
    let orientation: Orientation
    /// Position in screen coordinates (x for vertical, y for horizontal).
    let position: CGFloat
    let start: CGFloat
    let end: CGFloat
    let isCenterGuide: Bool
}

// MARK: - Magnetic Desktop Grid & Alignment Guides Engine

@MainActor
final class DesktopGridEngine: ObservableObject {
    static let gridSize: CGFloat = 16.0            // Canva-style 16pt magnetic grid step
    static let gridSnapPull: CGFloat = 10.0        // strong pull radius toward a 16pt grid line
    static let gutter: CGFloat = 16.0              // sibling widget 16pt gutter
    static let edgeSnapThreshold: CGFloat = 20.0   // 20pt capture radius: margins & sibling edges/gutters
    static let centerSnapThreshold: CGFloat = 20.0 // 20pt capture radius: exact screen center crosshairs
    static let releaseDistance: CGFloat = 16.0     // sticky hysteresis: stay locked until dragged > 16pt away
    static let screenMargin: CGFloat = 24.0

    private struct SnapCandidate {
        let guide: AlignmentGuideLine
        let delta: CGFloat      // target - anchor (how far the card must move)
        let capture: CGFloat
    }
    /// Currently locked guide IDs per widget (x, y) for magnetic stickiness.
    private var locks: [String: (x: String?, y: String?)] = [:]
    /// Guides just broken free from (>18pt) so they don't immediately re-capture while pulling away.
    private var releasedGuides: [String: (x: String?, y: String?)] = [:]

    /// Call when a drag finishes so the next drag starts with no sticky guide.
    func endDrag(widgetID: String) {
        locks.removeValue(forKey: widgetID)
        releasedGuides.removeValue(forKey: widgetID)
    }

    struct SnapResult {
        let origin: CGPoint
        let guides: [AlignmentGuideLine]
    }

    private var registeredFrames: [String: CGRect] = [:] // card visual frames (excluding shadow padding)
    private var lastSnappedGuideIDs = Set<String>()
    weak var settings: SettingsStore?

    func register(id: String, visualFrame: CGRect) {
        registeredFrames[id] = visualFrame
    }

    func unregister(id: String) {
        registeredFrames.removeValue(forKey: id)
    }

    func allVisualFrames() -> [String: CGRect] {
        registeredFrames
    }

    /// Computes snapped window origin & active glowing guide lines for a dragged widget.
    /// - Parameters:
    ///   - widgetID: ID of the dragged widget (excluded from sibling snap targets).
    ///   - proposedWindowOrigin: Proposed bottom-left AppKit window origin.
    ///   - windowSize: Total window size (including transparent shadow inset).
    ///   - shadowInset: Transparent margin on each side around the visible glass card.
    func snap(
        widgetID: String,
        proposedWindowOrigin: CGPoint,
        windowSize: CGSize,
        shadowInset: CGFloat
    ) -> SnapResult {
        guard settings?.gridSnapEnabled ?? true else {
            hideGuides()
            return SnapResult(origin: proposedWindowOrigin, guides: [])
        }

        let cardSize = CGSize(
            width: max(40, windowSize.width - shadowInset * 2),
            height: max(40, windowSize.height - shadowInset * 2)
        )
        let proposedCard = CGRect(
            x: proposedWindowOrigin.x + shadowInset,
            y: proposedWindowOrigin.y + shadowInset,
            width: cardSize.width,
            height: cardSize.height
        )

        let screen = NSScreen.screens.first(where: { $0.frame.intersects(proposedCard) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let screenFrame = screen?.frame ?? visibleFrame

        var candX: [SnapCandidate] = []
        var candY: [SnapCandidate] = []
        let edgeT = Self.edgeSnapThreshold

        func addX(_ target: CGFloat, _ anchor: CGFloat, _ label: String, _ s0: CGFloat, _ s1: CGFloat, center: Bool = false) {
            candX.append(SnapCandidate(
                guide: AlignmentGuideLine(id: "v-\(label)", orientation: .vertical, position: target, start: s0, end: s1, isCenterGuide: center),
                delta: target - anchor,
                capture: center ? Self.centerSnapThreshold : edgeT))
        }
        func addY(_ target: CGFloat, _ anchor: CGFloat, _ label: String, _ s0: CGFloat, _ s1: CGFloat, center: Bool = false) {
            candY.append(SnapCandidate(
                guide: AlignmentGuideLine(id: "h-\(label)", orientation: .horizontal, position: target, start: s0, end: s1, isCenterGuide: center),
                delta: target - anchor,
                capture: center ? Self.centerSnapThreshold : edgeT))
        }

        // 1. Screen center crosshairs & safe margins
        addX(screenFrame.midX, proposedCard.midX, "screen-midX", screenFrame.minY, screenFrame.maxY, center: true)
        addX(visibleFrame.minX + Self.screenMargin, proposedCard.minX, "screen-minX", visibleFrame.minY, visibleFrame.maxY)
        addX(visibleFrame.maxX - Self.screenMargin, proposedCard.maxX, "screen-maxX", visibleFrame.minY, visibleFrame.maxY)
        addY(screenFrame.midY, proposedCard.midY, "screen-midY", screenFrame.minX, screenFrame.maxX, center: true)
        addY(visibleFrame.maxY - Self.screenMargin, proposedCard.maxY, "screen-maxY", visibleFrame.minX, visibleFrame.maxX)
        addY(visibleFrame.minY + Self.screenMargin, proposedCard.minY, "screen-minY", visibleFrame.minX, visibleFrame.maxX)

        // 2. Sibling widget edges, centers and 16pt gutters
        let gap = Self.gutter
        for (otherID, other) in registeredFrames where otherID != widgetID {
            let y0 = min(other.minY, proposedCard.minY) - 24
            let y1 = max(other.maxY, proposedCard.maxY) + 24
            let x0 = min(other.minX, proposedCard.minX) - 24
            let x1 = max(other.maxX, proposedCard.maxX) + 24

            addX(other.minX, proposedCard.minX, "\(otherID)-l", y0, y1)
            addX(other.maxX, proposedCard.maxX, "\(otherID)-r", y0, y1)
            addX(other.midX, proposedCard.midX, "\(otherID)-cx", y0, y1)
            addX(other.maxX + gap, proposedCard.minX, "\(otherID)-gapR", y0, y1)
            addX(other.minX - gap, proposedCard.maxX, "\(otherID)-gapL", y0, y1)

            addY(other.maxY, proposedCard.maxY, "\(otherID)-t", x0, x1)
            addY(other.minY, proposedCard.minY, "\(otherID)-b", x0, x1)
            addY(other.midY, proposedCard.midY, "\(otherID)-cy", x0, x1)
            addY(other.minY - gap, proposedCard.maxY, "\(otherID)-gapB", x0, x1)
            addY(other.maxY + gap, proposedCard.minY, "\(otherID)-gapT", x0, x1)
        }

        // Choose per axis: keep the locked guide while within release distance (18pt hysteresis);
        // once dragged > 18pt away, cleanly break free without immediately re-capturing the same guide.
        func choose(
            _ cands: [SnapCandidate],
            lockedID: String?,
            suppressedID: String?
        ) -> (chosen: SnapCandidate?, nextSuppressed: String?) {
            var nextSuppressed = suppressedID
            // Clear suppression once the widget moves past capture zone or returns very close (< 6pt)
            if let sID = nextSuppressed,
               let sCand = cands.first(where: { $0.guide.id == sID }) {
                if abs(sCand.delta) > sCand.capture + 4 || abs(sCand.delta) < 6 {
                    nextSuppressed = nil
                }
            } else {
                nextSuppressed = nil
            }

            if let lockedID, let kept = cands.first(where: { $0.guide.id == lockedID }) {
                if abs(kept.delta) <= Self.releaseDistance {
                    return (kept, nextSuppressed)
                } else {
                    nextSuppressed = lockedID
                }
            }

            let best = cands
                .filter { $0.guide.id != nextSuppressed && abs($0.delta) <= $0.capture }
                .min { lhs, rhs in
                    let l = abs(lhs.delta) - (lhs.guide.isCenterGuide ? 5 : 0)
                    let r = abs(rhs.delta) - (rhs.guide.isCenterGuide ? 5 : 0)
                    return l < r
                }
            return (best, nextSuppressed)
        }

        let prior = locks[widgetID]
        let priorSuppressed = releasedGuides[widgetID]
        let resX = choose(candX, lockedID: prior?.x, suppressedID: priorSuppressed?.x)
        let resY = choose(candY, lockedID: prior?.y, suppressedID: priorSuppressed?.y)
        let chosenX = resX.chosen
        let chosenY = resY.chosen
        locks[widgetID] = (chosenX?.guide.id, chosenY?.guide.id)
        releasedGuides[widgetID] = (resX.nextSuppressed, resY.nextSuppressed)

        // 3. Magnetic 20pt grid for axes with no guide (12pt pull)
        var snappedCardX = proposedCard.origin.x
        var snappedCardY = proposedCard.origin.y

        if let c = chosenX {
            snappedCardX += c.delta
        } else {
            let relX = proposedCard.origin.x - visibleFrame.minX
            let gx = (relX / Self.gridSize).rounded() * Self.gridSize
            if abs(gx - relX) <= Self.gridSnapPull { snappedCardX = visibleFrame.minX + gx }
        }

        if let c = chosenY {
            snappedCardY += c.delta
        } else {
            let relY = proposedCard.origin.y - visibleFrame.minY
            let gy = (relY / Self.gridSize).rounded() * Self.gridSize
            if abs(gy - relY) <= Self.gridSnapPull { snappedCardY = visibleFrame.minY + gy }
        }

        // Clamp comfortably inside screen bounds
        let clampedX = min(max(snappedCardX, visibleFrame.minX + 4), max(visibleFrame.minX + 4, visibleFrame.maxX - cardSize.width - 4))
        let clampedY = min(max(snappedCardY, visibleFrame.minY + 4), max(visibleFrame.minY + 4, visibleFrame.maxY - cardSize.height - 4))

        var activeGuides: [AlignmentGuideLine] = []
        if let gx = chosenX?.guide { activeGuides.append(gx) }
        if let gy = chosenY?.guide { activeGuides.append(gy) }

        return SnapResult(
            origin: CGPoint(x: round(clampedX - shadowInset), y: round(clampedY - shadowInset)),
            guides: activeGuides
        )
    }

    /// Alignment guides are rendered cleanly inside the in-app Canva-style Desktop Layout editor
    /// (zero fullscreen desktop overlay windows so desktop clicks are never blocked or boxed).
    /// Still delivers crisp tactile haptic ticks whenever a magnetic guide engages.
    func showGuides(_ guides: [AlignmentGuideLine], on screen: NSScreen? = nil) {
        guard !guides.isEmpty else {
            lastSnappedGuideIDs.removeAll()
            return
        }
        let newIDs = Set(guides.map(\.id))
        if !newIDs.subtracting(lastSnappedGuideIDs).isEmpty {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        lastSnappedGuideIDs = newIDs
    }

    func hideGuides() {
        lastSnappedGuideIDs.removeAll()
    }

    /// Smooth spring-like settle animation to snapped target origin.
    func animateSpringSettle(window: NSWindow, to targetOrigin: CGPoint, completion: (() -> Void)? = nil) {
        let current = window.frame.origin
        if hypot(current.x - targetOrigin.x, current.y - targetOrigin.y) < 0.75 {
            completion?()
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.26
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.18, 0.36, 1.0)
            window.animator().setFrameOrigin(targetOrigin)
        }, completionHandler: {
            Task { @MainActor in
                completion?()
            }
        })
    }
}

// MARK: - Unified 7-Size Apple-Style Grid Footprints

typealias QuickPillSize = WidgetSize

enum GridFootprint {
    static let unit: CGFloat = 160
    static let gutter: CGFloat = 16

    static let size1x1 = CGSize(width: 160, height: 160) // 1x1
    static let size2x1 = CGSize(width: 336, height: 160) // 2x1
    static let size2x2 = CGSize(width: 336, height: 336) // 2x2
    static let size3x1 = CGSize(width: 512, height: 160) // 3x1
    static let size3x2 = CGSize(width: 512, height: 336) // 3x2
    static let size3x3 = CGSize(width: 512, height: 512) // 3x3
    static let size4x3 = CGSize(width: 688, height: 512) // 4x3

    static let allFootprints: [CGSize] = [size1x1, size2x1, size2x2, size3x1, size3x2, size3x3, size4x3]

    static func isStandard(_ s: CGSize) -> Bool {
        allFootprints.contains { abs($0.width - s.width) < 0.5 && abs($0.height - s.height) < 0.5 }
    }
}

struct QuickActionPillActions {
    let currentSize: WidgetSize
    let showSizePresets: Bool
    let showEditButton: Bool
    let showEditJSON: Bool
    let editLabel: String
    let onSelectSize: ((WidgetSize) -> Void)?
    let onEdit: (() -> Void)?
    let onLock: () -> Void
    let onRemove: () -> Void
}

/// Shared coordinator for the single active hover quick-action pill across all desktop widgets.
/// Sits strictly above sibling desktop widgets (`desktopIconWindow + 5`) so adjacent widgets
/// never steal clicks, while staying far below `NSWindow.Level.normal` (0) so it never floats
/// over normal app windows. Applies a 250ms hover hysteresis before switching between neighbors.
@MainActor
final class WidgetQuickActionPillCoordinator {
    static let shared = WidgetQuickActionPillCoordinator()

    private static let pillLevel = DesktopLayer.pillLevel
    private static let switchHysteresis: TimeInterval = 0.25

    private let pillPanel: DesktopWidgetWindow
    private let pillHost: FirstClickHostingView<WidgetQuickActionPillView>
    private let pillModel = QuickActionPillModel()

    private var activeOwnerID: ObjectIdentifier?
    private weak var anchorPanel: NSWindow?
    private var shadowInset: CGFloat = 18

    private var hideWorkItem: DispatchWorkItem?
    private var pendingSwitchWorkItem: DispatchWorkItem?
    private var pendingOwnerID: ObjectIdentifier?

    private init() {
        let p = DesktopWidgetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 38),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        p.pinStrictlyToDesktop = false
        p.allowedDesktopLevel = Self.pillLevel
        p.level = Self.pillLevel
        p.collectionBehavior = DesktopLayer.collectionBehavior
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.canHide = false
        p.isExcludedFromWindowsMenu = true
        p.ignoresMouseEvents = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        self.pillPanel = p

        let model = self.pillModel
        let placeholder = WidgetQuickActionPillView(model: model, onHoverChange: { _ in })
        let host = FirstClickHostingView(rootView: placeholder)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        self.pillHost = host
        p.contentView = host

        host.rootView = WidgetQuickActionPillView(
            model: model,
            onHoverChange: { [weak self] hovering in
                guard let self else { return }
                self.pillModel.isPillHovered = hovering
                if hovering {
                    self.hideWorkItem?.cancel()
                    self.pendingSwitchWorkItem?.cancel()
                    self.pendingOwnerID = nil
                } else if let owner = self.activeOwnerID {
                    self.scheduleHide(for: owner, delay: 0.35)
                }
            }
        )
    }

    private func isCursorInPill() -> Bool {
        guard pillModel.isVisible, pillPanel.isVisible else { return false }
        if pillModel.isPillHovered { return true }
        return pillPanel.frame.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation)
    }

    private func isCursorInAnchorWidget() -> Bool {
        guard let anchorPanel, anchorPanel.isVisible else { return false }
        let cardFrame = anchorPanel.frame.insetBy(dx: shadowInset, dy: shadowInset)
        return cardFrame.contains(NSEvent.mouseLocation)
    }

    func requestShow(
        ownerID: ObjectIdentifier,
        attachedTo window: NSWindow,
        shadowInset: CGFloat,
        actions: QuickActionPillActions
    ) {
        // Same owner: immediately refresh/keep open and cancel any pending switch or hide
        if activeOwnerID == ownerID && pillModel.isVisible {
            hideWorkItem?.cancel()
            pendingSwitchWorkItem?.cancel()
            pendingOwnerID = nil
            commitShow(ownerID: ownerID, attachedTo: window, shadowInset: shadowInset, actions: actions)
            return
        }

        // Another widget's pill is currently open:
        if pillModel.isVisible, activeOwnerID != nil {
            // Never steal focus while cursor is inside (or moving onto) the active pill
            if isCursorInPill() {
                return
            }

            // Apply 250ms hover hysteresis before switching hover focus to a neighboring widget
            pendingSwitchWorkItem?.cancel()
            pendingOwnerID = ownerID
            let work = DispatchWorkItem { [weak self, weak window] in
                guard let self, let window, self.pendingOwnerID == ownerID else { return }
                // Abort switch if the cursor moved into the active pill or back into the previous widget
                if self.isCursorInPill() || self.isCursorInAnchorWidget() {
                    self.pendingOwnerID = nil
                    return
                }
                let neighborCard = window.frame.insetBy(dx: shadowInset, dy: shadowInset)
                guard window.isVisible, neighborCard.contains(NSEvent.mouseLocation) else {
                    self.pendingOwnerID = nil
                    return
                }
                self.pendingOwnerID = nil
                self.hideWorkItem?.cancel()
                self.commitShow(ownerID: ownerID, attachedTo: window, shadowInset: shadowInset, actions: actions)
            }
            pendingSwitchWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.switchHysteresis, execute: work)
            return
        }

        hideWorkItem?.cancel()
        pendingSwitchWorkItem?.cancel()
        pendingOwnerID = nil
        commitShow(ownerID: ownerID, attachedTo: window, shadowInset: shadowInset, actions: actions)
    }

    private func commitShow(
        ownerID: ObjectIdentifier,
        attachedTo window: NSWindow,
        shadowInset: CGFloat,
        actions: QuickActionPillActions
    ) {
        self.activeOwnerID = ownerID
        self.anchorPanel = window
        self.shadowInset = shadowInset
        self.pillModel.actions = actions
        self.pillModel.isVisible = true

        position()
        pillPanel.level = Self.pillLevel
        pillPanel.orderBack(nil)
        DesktopLayer.verifyBelowNormal(pillPanel, context: "QuickActionPill.show")
        DiagnosticsLogger.shared.logWindowState("QuickActionPill(show)", window: pillPanel)
    }

    func updatePosition(for ownerID: ObjectIdentifier) {
        guard activeOwnerID == ownerID, pillModel.isVisible else { return }
        position()
    }

    func scheduleHide(for ownerID: ObjectIdentifier, delay: TimeInterval = 0.38) {
        if pendingOwnerID == ownerID {
            pendingSwitchWorkItem?.cancel()
            pendingOwnerID = nil
        }
        guard activeOwnerID == ownerID else { return }
        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.activeOwnerID == ownerID else { return }
            if self.isCursorInPill() || self.isCursorInAnchorWidget() {
                return
            }
            self.hideImmediately(for: ownerID)
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func hideImmediately(for ownerID: ObjectIdentifier) {
        if pendingOwnerID == ownerID {
            pendingSwitchWorkItem?.cancel()
            pendingOwnerID = nil
        }
        guard activeOwnerID == ownerID else { return }
        hideWorkItem?.cancel()
        pillModel.isVisible = false
        pillModel.isPillHovered = false
        activeOwnerID = nil
        anchorPanel = nil
        pillPanel.orderOut(nil)
    }

    private func position() {
        guard let anchorPanel else { return }
        let cardFrame = anchorPanel.frame.insetBy(dx: shadowInset, dy: shadowInset)
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(cardFrame) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        // Hug the SwiftUI content tightly using exact fittingSize (zero dead horizontal padding)
        pillHost.layoutSubtreeIfNeeded()
        let fit = pillHost.fittingSize
        let pillSize = CGSize(
            width: ceil(max(72, fit.width)),
            height: ceil(max(36, fit.height))
        )
        let spacing: CGFloat = 8
        let centeredX = cardFrame.midX - pillSize.width / 2.0
        let clampedX = min(max(centeredX, visibleFrame.minX + 8), max(visibleFrame.minX + 8, visibleFrame.maxX - pillSize.width - 8))

        // Prefer above the card; flip below if near top of screen
        var targetY = cardFrame.maxY + spacing
        if targetY + pillSize.height > visibleFrame.maxY - 6 {
            targetY = max(visibleFrame.minY + 8, cardFrame.minY - pillSize.height - spacing)
        }

        pillHost.frame = NSRect(origin: .zero, size: pillSize)
        pillPanel.setFrame(NSRect(x: round(clampedX), y: round(targetY), width: pillSize.width, height: pillSize.height), display: true)
    }
}

@MainActor
final class WidgetQuickActionPillController {
    private var ownerID: ObjectIdentifier { ObjectIdentifier(self) }

    func show(
        attachedTo window: NSWindow,
        shadowInset: CGFloat,
        actions: QuickActionPillActions
    ) {
        WidgetQuickActionPillCoordinator.shared.requestShow(
            ownerID: ownerID,
            attachedTo: window,
            shadowInset: shadowInset,
            actions: actions
        )
    }

    func updatePosition() {
        WidgetQuickActionPillCoordinator.shared.updatePosition(for: ownerID)
    }

    func scheduleHide(delay: TimeInterval = 0.38) {
        WidgetQuickActionPillCoordinator.shared.scheduleHide(for: ownerID, delay: delay)
    }

    func hideImmediately() {
        WidgetQuickActionPillCoordinator.shared.hideImmediately(for: ownerID)
    }
}

private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set { }
    }
}

private final class QuickActionPillModel: ObservableObject {
    @Published var actions: QuickActionPillActions?
    @Published var isVisible = false
    @Published var isPillHovered = false
}

private struct WidgetQuickActionPillView: View {
    @ObservedObject var model: QuickActionPillModel
    @ObservedObject private var themeStore = GlassThemeStore.shared
    let onHoverChange: (Bool) -> Void

    var body: some View {
        let shape = Capsule(style: .continuous)

        Group {
            if let actions = model.actions {
                HStack(spacing: 4) {
                    if actions.showSizePresets, let onSelectSize = actions.onSelectSize {
                        // Dedicated 7-size selector: 1×1 / 2×1 / 2×2 / 3×1 / 3×2 / 3×3 / 4×3
                        HStack(spacing: 2) {
                            ForEach(WidgetSize.allCases) { sz in
                                let isSelected = sz == actions.currentSize
                                Button {
                                    onSelectSize(sz)
                                } label: {
                                    Text(sz.gridLabel)
                                        .font(.system(size: 10.5, weight: isSelected ? .bold : .semibold).monospacedDigit())
                                        .foregroundStyle(isSelected ? Color.white : GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.82))
                                        .frame(minWidth: 34, minHeight: 28)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(isSelected ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.clear)
                                        )
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contentShape(Rectangle())
                                .allowsHitTesting(true)
                                .help("Switch to \(sz.menuLabel) dedicated layout")
                            }
                        }
                        .padding(3)
                        .background(Capsule(style: .continuous).fill(GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.10)))

                        pillDivider
                    }

                    if actions.showEditButton, let onEdit = actions.onEdit {
                        pillIconButton(
                            icon: actions.showEditJSON ? "curlybraces" : "slider.horizontal.3",
                            tooltip: actions.editLabel,
                            tint: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.92),
                            action: onEdit
                        )
                    }

                    pillIconButton(
                        icon: "lock.fill",
                        tooltip: "Lock widget position on desktop",
                        tint: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.92),
                        action: actions.onLock
                    )

                    pillIconButton(
                        icon: "trash",
                        tooltip: "Remove widget from desktop",
                        tint: Color(red: 1.0, green: 0.42, blue: 0.42),
                        action: actions.onRemove
                    )
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .fixedSize()
                .background(UniversalGlassSurface(shape: shape, showShadow: false))
                .contentShape(Rectangle())
                .onHover { hovering in
                    onHoverChange(hovering)
                }
                .focusEffectDisabled(true)
            }
        }
    }

    private var pillDivider: some View {
        Rectangle()
            .fill(GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.18))
            .frame(width: 0.75, height: 18)
            .padding(.horizontal, 2)
    }

    private func pillIconButton(icon: String, tooltip: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(minWidth: 34, minHeight: 28)
                .background(Capsule(style: .continuous).fill(GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.10)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .allowsHitTesting(true)
        .help(tooltip)
    }
}
