import AppKit
import SwiftUI
import Combine
import ServiceManagement

// MARK: - Sidebar Navigation

enum ControlSidebarItem: String, Hashable, Identifiable {
    case allWidgets
    case desktopLayout
    case musicLyrics
    case weatherClocks
    case systemControls
    case productivityAI
    case customWidgets
    case permissionsSettings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allWidgets: return "All Widgets"
        case .desktopLayout: return "Desktop Layout"
        case .musicLyrics: return "Music & Lyrics"
        case .weatherClocks: return "Weather & Clocks"
        case .systemControls: return "System & Controls"
        case .productivityAI: return "Productivity & AI"
        case .customWidgets: return "My Custom Widgets"
        case .permissionsSettings: return "Permissions & Settings"
        }
    }

    var pageTitle: String {
        switch self {
        case .allWidgets: return "Arrange Widgets"
        case .desktopLayout: return "Desktop Layout"
        default: return title
        }
    }

    var icon: String {
        switch self {
        case .allWidgets: return "rectangle.3.group.fill"
        case .desktopLayout: return "display"
        case .musicLyrics: return "music.note"
        case .weatherClocks: return "cloud.sun.fill"
        case .systemControls: return "slider.horizontal.3"
        case .productivityAI: return "sparkles"
        case .customWidgets: return "curlybraces.square.fill"
        case .permissionsSettings: return "shield.checkered"
        }
    }

    var badgeColor: Color {
        switch self {
        case .allWidgets: return Color(red: 0.04, green: 0.52, blue: 1.0)
        case .desktopLayout: return Color(red: 0.14, green: 0.68, blue: 0.96)
        case .musicLyrics: return Color(red: 1.0, green: 0.22, blue: 0.37)
        case .weatherClocks: return Color(red: 0.20, green: 0.68, blue: 0.98)
        case .systemControls: return Color(red: 0.35, green: 0.45, blue: 0.96)
        case .productivityAI: return Color(red: 0.68, green: 0.32, blue: 0.94)
        case .customWidgets: return Color(red: 1.0, green: 0.58, blue: 0.10)
        case .permissionsSettings: return Color(red: 0.19, green: 0.78, blue: 0.38)
        }
    }

    var galleryFilter: WidgetGalleryCategory? {
        switch self {
        case .allWidgets: return .all
        case .musicLyrics: return .music
        case .weatherClocks: return .weather
        case .systemControls: return .system
        case .productivityAI: return .productivity
        default: return nil
        }
    }
}

// MARK: - Studio State Model (Shared inside Main Window)

@MainActor
final class EmbeddedStudioModel: ObservableObject {
    @Published var isEditorOpen: Bool = false
    @Published var selectedWidgetID: String?
    @Published var jsonText: String = EmbeddedStudioModel.blankStarterJSON
    @Published var parsedDefinition: CustomWidgetDefinition?
    @Published var validationError: String?
    @Published var statusMessage: String?
    @Published var rightTab: StudioRightTab = .preview
    @Published var aiIdeaText: String = ""
    @Published var generatedPrompt: String = CustomWidgetTemplates.aiPrompt()

    static let blankStarterJSON = """
    {
      "id": "my-custom-widget",
      "name": "My Custom Widget",
      "size": { "width": 336, "height": 160 },
      "updateInterval": 2.0,
      "root": {
        "type": "vstack",
        "alignment": "leading",
        "spacing": 8,
        "padding": 18,
        "children": [
          { "type": "text", "value": "My Custom Widget", "size": 16, "weight": "bold" },
          { "type": "text", "value": "{{time.hh_mm}} • CPU {{system.cpu}} • BAT {{system.battery}}", "size": 13, "opacity": 0.78, "monospaced": true },
          { "type": "spacer" },
          { "type": "bar", "value": "{{system.battery}}", "color": "#4ADE80", "height": 6 }
        ]
      }
    }
    """

    enum StudioRightTab: String, CaseIterable, Identifiable {
        case preview = "Preview"
        case schema = "Schema Docs"
        case prompt = "AI Prompt"
        var id: String { rawValue }
    }

    private var cancellable: AnyCancellable?

    init() {
        validate(jsonText)
        cancellable = $jsonText
            .debounce(for: .milliseconds(120), scheduler: DispatchQueue.main)
            .sink { [weak self] text in
                self?.validate(text)
            }
    }

    func openNewWidgetEditor() {
        selectedWidgetID = nil
        jsonText = Self.blankStarterJSON
        validate(jsonText)
        rightTab = .preview
        isEditorOpen = true
    }

    func loadJSON(_ json: String, widgetID: String? = nil, openEditor: Bool = true) {
        self.selectedWidgetID = widgetID
        self.jsonText = json
        validate(json)
        if openEditor {
            self.isEditorOpen = true
        }
    }

    func closeEditor() {
        isEditorOpen = false
    }

    func validate(_ text: String) {
        let result = JSONValidationFormatter.validate(text)
        parsedDefinition = result.definition
        validationError = result.error
    }

    func formatJSON() {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: pretty, encoding: .utf8) else {
            return
        }
        jsonText = str
    }

    func clearEditor() {
        selectedWidgetID = nil
        jsonText = ""
        parsedDefinition = nil
        validationError = nil
        flashStatus("Cleared JSON editor")
    }

    func pasteFromClipboard() {
        guard var clip = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            flashStatus("Clipboard is empty")
            return
        }
        // Automatically strip markdown code fences (```json ... ```) from AI-generated JSON
        if clip.hasPrefix("```") {
            let lines = clip.components(separatedBy: .newlines)
            let stripped = lines.dropFirst().dropLast(lines.last?.trimmingCharacters(in: .whitespaces).hasPrefix("```") == true ? 1 : 0)
            clip = stripped.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        selectedWidgetID = nil
        jsonText = clip
        validate(clip)
        if parsedDefinition != nil {
            formatJSON()
            flashStatus("Pasted valid JSON from Clipboard")
        } else {
            flashStatus("Pasted from Clipboard")
        }
    }

    func regenerateAIPrompt() {
        generatedPrompt = CustomWidgetTemplates.aiPrompt(forUserIdea: aiIdeaText)
    }

    func flashStatus(_ msg: String) {
        statusMessage = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.statusMessage == msg {
                self?.statusMessage = nil
            }
        }
    }
}

// MARK: - Main Window Controller (Standard macOS App, Hide-on-Close)

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    let navigationModel = MainNavigationModel()
    let studioModel = EmbeddedStudioModel()

    private let settings: SettingsStore
    private let mediaService: MediaControlService
    private let audioAnalyzer: AudioAnalyzerService
    private let weatherService: WeatherService
    private let systemData: SystemDataService
    private let aiService: AIService
    private let permissionsService: PermissionsService
    private let gridEngine: DesktopGridEngine
    private let customWidgetManager: CustomWidgetManager
    private let stockWidgetManager: StockWidgetManager
    private let onMusicWidgetMoveFromCanvas: (CGPoint) -> Void
    private let onMusicWidgetReset: () -> Void
    private let getMusicWidgetFrame: () -> CGRect?
    private let getDiagnosticWindowSnapshots: () -> [String]

    init(
        settings: SettingsStore,
        mediaService: MediaControlService,
        audioAnalyzer: AudioAnalyzerService,
        weatherService: WeatherService,
        systemData: SystemDataService,
        aiService: AIService,
        permissionsService: PermissionsService,
        gridEngine: DesktopGridEngine,
        customWidgetManager: CustomWidgetManager,
        stockWidgetManager: StockWidgetManager,
        getMusicWidgetFrame: @escaping () -> CGRect?,
        getDiagnosticWindowSnapshots: @escaping () -> [String],
        onMusicWidgetMoveFromCanvas: @escaping (CGPoint) -> Void,
        onMusicWidgetReset: @escaping () -> Void
    ) {
        self.settings = settings
        self.mediaService = mediaService
        self.audioAnalyzer = audioAnalyzer
        self.weatherService = weatherService
        self.systemData = systemData
        self.aiService = aiService
        self.permissionsService = permissionsService
        self.gridEngine = gridEngine
        self.customWidgetManager = customWidgetManager
        self.stockWidgetManager = stockWidgetManager
        self.getMusicWidgetFrame = getMusicWidgetFrame
        self.getDiagnosticWindowSnapshots = getDiagnosticWindowSnapshots
        self.onMusicWidgetMoveFromCanvas = onMusicWidgetMoveFromCanvas
        self.onMusicWidgetReset = onMusicWidgetReset
        super.init()
    }

    func show(selecting item: ControlSidebarItem? = nil, editingWidgetID: String? = nil) {
        if let item {
            navigationModel.selectedItem = item
            if item == .customWidgets && editingWidgetID == nil {
                studioModel.closeEditor()
            }
        }
        if let editingWidgetID {
            navigationModel.selectedItem = .customWidgets
            if let raw = customWidgetManager.rawJSONByID[editingWidgetID] {
                studioModel.loadJSON(raw, widgetID: editingWidgetID, openEditor: true)
            }
        }

        if window == nil {
            let rootView = MainControlAppView(
                nav: navigationModel,
                studio: studioModel,
                settings: settings,
                mediaService: mediaService,
                audioAnalyzer: audioAnalyzer,
                weatherService: weatherService,
                systemData: systemData,
                aiService: aiService,
                permissionsService: permissionsService,
                gridEngine: gridEngine,
                customWidgetManager: customWidgetManager,
                stockWidgetManager: stockWidgetManager,
                getMusicWidgetFrame: getMusicWidgetFrame,
                getDiagnosticWindowSnapshots: getDiagnosticWindowSnapshots,
                onMusicWidgetMoveFromCanvas: onMusicWidgetMoveFromCanvas,
                onMusicWidgetReset: onMusicWidgetReset
            )

            let hosting = NSHostingView(rootView: rootView)
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            w.title = "WidgetPane"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.minSize = NSSize(width: 880, height: 600)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = hosting
            w.center()
            self.window = w
        }

        permissionsService.refreshAll()
        if let w = window {
            if w.isMiniaturized {
                w.deminiaturize(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        }
    }

    func hide() {
        window?.orderOut(nil)
    }

    // Hide main window instead of quitting so desktop widgets keep running smoothly
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}

@MainActor
final class MainNavigationModel: ObservableObject {
    @Published var selectedItem: ControlSidebarItem = .allWidgets
    @Published var searchQuery: String = ""
    @Published var selectedWidgetID: String = SettingsStore.musicWidgetID
    @Published var showInspector: Bool = true
    @Published var showLayoutGridLines: Bool = true
    @Published var showExportConfigSheet: Bool = false
    @Published var addToast: String?

    func flashToast(_ text: String) {
        addToast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.addToast == text {
                self?.addToast = nil
            }
        }
    }
}

// MARK: - Main Control App View (Exact sampleapp.png Aesthetic)

private final class DesktopWallpaperHolder: ObservableObject {
    @Published var image: NSImage?
}

struct MainControlAppView: View {
    @ObservedObject var nav: MainNavigationModel
    @ObservedObject var studio: EmbeddedStudioModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var mediaService: MediaControlService
    @ObservedObject var audioAnalyzer: AudioAnalyzerService
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var aiService: AIService
    @ObservedObject var permissionsService: PermissionsService
    let gridEngine: DesktopGridEngine
    @ObservedObject var customWidgetManager: CustomWidgetManager
    @ObservedObject var stockWidgetManager: StockWidgetManager

    let getMusicWidgetFrame: () -> CGRect?
    let getDiagnosticWindowSnapshots: () -> [String]
    let onMusicWidgetMoveFromCanvas: (CGPoint) -> Void
    let onMusicWidgetReset: () -> Void

    @StateObject private var wallpaperHolder = DesktopWallpaperHolder()
    @ObservedObject private var glassTheme = GlassThemeStore.shared
    @ObservedObject private var diagnostics = DiagnosticsLogger.shared
    @ObservedObject private var shellService = ShellTokenService.shared
    @ObservedObject private var launchAtLogin = LaunchAtLoginManager.shared

    var body: some View {
        HStack(spacing: 0) {
            // LEFT FROSTED SIDEBAR (matching sampleapp.png)
            sidebarView
                .frame(width: 220)

            // Subtle hairline divider
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 0.75)

            // MAIN CONTENT AREA
            VStack(spacing: 0) {
                // Header Bar matching sampleapp.png
                headerBar

                // Permissions Onboarding Banner (when any core permission is missing)
                if !permissionsService.allCoreGranted && nav.selectedItem != .permissionsSettings {
                    PermissionsOnboardingBanner(permissions: permissionsService)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                }

                // Active Page Content + Optional Right Inspector
                HStack(spacing: 0) {
                    mainBody
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if nav.showInspector && nav.selectedItem != .customWidgets && nav.selectedItem != .permissionsSettings {
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 0.75)
                        inspectorPanel
                            .frame(width: 240)
                    }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 880, minHeight: 600)
        .overlay(alignment: .bottom) {
            if let toast = nav.addToast {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(toast)
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(.ultraThinMaterial)
                        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                )
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: nav.addToast)
        .onAppear {
            loadDesktopWallpaper()
            permissionsService.refreshAll()
        }
        .onChange(of: stockWidgetManager.interactionSequence) { _, _ in
            if let k = stockWidgetManager.lastInteractedKind {
                nav.selectedWidgetID = "stock.\(k.rawValue)"
            }
        }
        .sheet(isPresented: $nav.showExportConfigSheet) {
            ConfigExportSheet(
                settings: settings,
                systemData: systemData,
                stockWidgetManager: stockWidgetManager,
                customWidgetManager: customWidgetManager,
                getMusicWidgetOrigin: { getMusicWidgetFrame()?.origin },
                onExportCompleted: { msg in nav.flashToast(msg) }
            )
        }
    }

    // MARK: - Frosted Sidebar

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Space for traffic lights
            Spacer().frame(height: 36)

            // Search Pill (matching sampleapp.png)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search", text: $nav.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !nav.searchQuery.isEmpty {
                    Button {
                        nav.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Top group
                    VStack(spacing: 2) {
                        sidebarRow(.allWidgets)
                        sidebarRow(.desktopLayout)
                    }

                    // Categories section
                    VStack(alignment: .leading, spacing: 2) {
                        sectionLabel("Widget Categories")
                        sidebarRow(.musicLyrics)
                        sidebarRow(.weatherClocks)
                        sidebarRow(.systemControls)
                        sidebarRow(.productivityAI)
                    }

                    // Studio section
                    VStack(alignment: .leading, spacing: 2) {
                        sectionLabel("Studio")
                        sidebarRow(.customWidgets, badgeCount: customWidgetManager.userCustomDefinitions.count)
                    }

                    // System section
                    VStack(alignment: .leading, spacing: 2) {
                        sectionLabel("System")
                        sidebarRow(
                            .permissionsSettings,
                            warningDot: !permissionsService.allCoreGranted
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }

            // Bottom subtle app status pill
            HStack(spacing: 8) {
                Circle()
                    .fill(audioAnalyzer.status == .capturing ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(audioAnalyzer.status == .capturing ? "Live Audio FFT" : "WidgetPane Active")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("v2.1")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))
        }
        .background(VisualEffectSidebarBackground())
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.bottom, 3)
    }

    private func sidebarRow(_ item: ControlSidebarItem, badgeCount: Int = 0, warningDot: Bool = false) -> some View {
        let isSelected = nav.selectedItem == item
        return Button {
            nav.selectedItem = item
            if item == .customWidgets {
                studio.closeEditor()
            }
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(item.badgeColor)
                        .frame(width: 22, height: 22)
                    Image(systemName: item.icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text(item.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if warningDot {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 7, height: 7)
                } else if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.09) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(item.title)")
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text(nav.selectedItem.pageTitle)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 8)

            // Global Liquid Glass Theme Switcher (modes + accent)
            HStack(spacing: 10) {
                Picker("Theme", selection: $glassTheme.mode) {
                    ForEach(GlassThemeMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .help("Background mode")

                ColorPicker(
                    "",
                    selection: Binding(
                        get: { glassTheme.accentColor },
                        set: { glassTheme.setAccentColor($0) }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
                .frame(width: 28, height: 26)
                .help("Custom accent color")
            }
            .padding(.horizontal, 4)

            // Export / Import Config toolbar buttons
            HStack(spacing: 6) {
                Button {
                    nav.showExportConfigSheet = true
                } label: {
                    Label("Export Config…", systemImage: "square.and.arrow.up")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Export custom widgets, layout positions, and preferences to a .widgetpane file")

                Button {
                    if let summary = ConfigBundleService.importWithOpenPanel(
                        settings: settings,
                        systemData: systemData,
                        stockWidgetManager: stockWidgetManager,
                        customWidgetManager: customWidgetManager,
                        onMoveMusicWidget: onMusicWidgetMoveFromCanvas
                    ) {
                        nav.flashToast(summary)
                    }
                } label: {
                    Label("Import Config…", systemImage: "square.and.arrow.down")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Import a .widgetpane or .json configuration bundle")
            }

            if nav.selectedItem != .customWidgets && nav.selectedItem != .permissionsSettings {
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        nav.showInspector.toggle()
                    }
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .contentShape(Rectangle())
                .help("Show or hide the right widget inspector panel")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    // MARK: - Main Body Router

    @ViewBuilder
    private var mainBody: some View {
        switch nav.selectedItem {
        case .allWidgets:
            allWidgetsArrangeAndGalleryView
        case .desktopLayout:
            desktopLayoutEditorView
        case .musicLyrics, .weatherClocks, .systemControls, .productivityAI:
            categoryGalleryView(category: nav.selectedItem.galleryFilter ?? .all)
        case .customWidgets:
            embeddedCustomWidgetStudio
        case .permissionsSettings:
            permissionsAndSettingsView
        }
    }

    // MARK: - Dedicated Canva-Style Desktop Layout Editor Tab

    private var desktopLayoutEditorView: some View {
        let _ = stockWidgetManager.revision
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.frame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screenAspect = max(1.2, min(2.4, screenFrame.width / max(1, screenFrame.height)))
        let activeCount = (settings.isMusicWidgetVisible ? 1 : 0)
            + stockWidgetManager.installedKinds.filter { stockWidgetManager.isVisible($0) }.count
            + customWidgetManager.definitions.filter { customWidgetManager.isVisible($0.id) }.count

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                // Top Canva Studio Bar
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("Canva-Style Magnetic Snap Canvas")
                                .font(.system(size: 14, weight: .bold))
                            Text("\(Int(screenFrame.width))×\(Int(screenFrame.height))")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                            Text("\(activeCount) Active")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Color(red: 0.04, green: 0.52, blue: 1.0))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.14)))
                        }
                        Text("Drag widgets anywhere on the canvas — snaps to the 16pt grid, center crosshairs, and sibling edges in real time. Use the size presets below to switch sizes.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 6) {
                        pillToggleChip(
                            title: "Magnetic Snap",
                            icon: "magnet",
                            isOn: settings.gridSnapEnabled,
                            helpText: "Toggle 16pt Canva-style magnetic snapping (20pt capture radius & center crosshairs)"
                        ) {
                            settings.gridSnapEnabled.toggle()
                        }

                        pillToggleChip(
                            title: "16pt Grid",
                            icon: "grid",
                            isOn: nav.showLayoutGridLines,
                            helpText: "Show or hide subtle alignment grid lines inside the layout canvas"
                        ) {
                            nav.showLayoutGridLines.toggle()
                        }
                    }
                }
                .padding(.horizontal, 24)

                // Full-scale Interactive Screen Canvas
                DesktopWallpaperArrangeCanvas(
                    wallpaper: settings.canvasUseWallpaper ? wallpaperHolder.image : nil,
                    settings: settings,
                    mediaService: mediaService,
                    audioAnalyzer: audioAnalyzer,
                    weatherService: weatherService,
                    systemData: systemData,
                    aiService: aiService,
                    gridEngine: gridEngine,
                    customWidgetManager: customWidgetManager,
                    stockWidgetManager: stockWidgetManager,
                    selectedWidgetID: $nav.selectedWidgetID,
                    showGridOverlay: nav.showLayoutGridLines,
                    getMusicWidgetFrame: getMusicWidgetFrame,
                    onMusicWidgetMoveFromCanvas: onMusicWidgetMoveFromCanvas
                )
                .aspectRatio(screenAspect, contentMode: .fit)
                .frame(maxWidth: .infinity, minHeight: 360)
                .padding(.horizontal, 24)

                // Selected Widget Quick Controls + Size Presets + Canvas Backdrop
                desktopLayoutBottomToolbar
                    .padding(.horizontal, 24)

                // Active Widgets Quick-Select Strip
                desktopLayoutActiveWidgetsStrip
                    .padding(.horizontal, 24)

                Divider()
                    .padding(.horizontal, 24)

                DeveloperAboutCard()
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
            }
            .padding(.top, 4)
        }
    }

    private var desktopLayoutBottomToolbar: some View {
        let selectedIsMusic = nav.selectedWidgetID == SettingsStore.musicWidgetID
        let selectedStockKind: StockWidgetKind? = {
            guard nav.selectedWidgetID.hasPrefix("stock.") else { return nil }
            return StockWidgetKind(rawValue: String(nav.selectedWidgetID.dropFirst(6)))
        }()
        let selectedIsCustomJSON = !selectedIsMusic && selectedStockKind == nil

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if !selectedIsCustomJSON {
                    Text("Resize Selected")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        ForEach(WidgetSize.allCases) { preset in
                            let isActive: Bool = {
                                if selectedIsMusic { return settings.musicWidgetSize == preset }
                                if let kind = selectedStockKind { return stockWidgetManager.size(for: kind) == preset }
                                return false
                            }()
                            Button {
                                if selectedIsMusic {
                                    settings.musicWidgetSize = preset
                                } else if let kind = selectedStockKind {
                                    stockWidgetManager.setSize(preset, for: kind)
                                }
                            } label: {
                                Text(preset.gridLabel)
                                    .font(.system(size: 11, weight: isActive ? .bold : .semibold).monospacedDigit())
                                    .foregroundStyle(isActive ? Color.white : Color.primary)
                                    .frame(minWidth: 36, minHeight: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isActive ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.primary.opacity(0.08))
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Resize selected widget to \(preset.menuLabel)")
                        }
                    }
                } else if let def = customWidgetManager.definitions.first(where: { $0.id == nav.selectedWidgetID }) {
                    Text("Selected Custom JSON: \(def.name) (\(Int(def.size.width))×\(Int(def.size.height)) pt)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                canvasBackgroundButtons
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
                )
        )
    }

    private var desktopLayoutActiveWidgetsStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Active Desktop Widgets")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if settings.isMusicWidgetVisible {
                        activeWidgetChip(
                            id: SettingsStore.musicWidgetID,
                            title: "Music Lyrics",
                            subtitle: settings.isMusicWidgetAutoHiddenForIdle ? "Auto-hidden" : settings.musicWidgetSize.gridLabel,
                            icon: "music.note",
                            accent: .pink
                        )
                    }
                    ForEach(stockWidgetManager.installedKinds) { kind in
                        if stockWidgetManager.isVisible(kind) {
                            activeWidgetChip(
                                id: "stock.\(kind.rawValue)",
                                title: kind.name,
                                subtitle: stockWidgetManager.size(for: kind).gridLabel,
                                icon: kind.icon,
                                accent: Color.fromToken(kind.accentHex)
                            )
                        }
                    }
                    ForEach(customWidgetManager.definitions) { def in
                        if customWidgetManager.isVisible(def.id) {
                            activeWidgetChip(
                                id: def.id,
                                title: def.name,
                                subtitle: "\(Int(def.size.width))×\(Int(def.size.height))",
                                icon: "curlybraces",
                                accent: .cyan
                            )
                        }
                    }
                }
            }
        }
    }

    private func activeWidgetChip(id: String, title: String, subtitle: String, icon: String, accent: Color) -> some View {
        let isSelected = nav.selectedWidgetID == id
        return Button {
            nav.selectedWidgetID = id
            nav.showInspector = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? .white.opacity(0.82) : .secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.primary.opacity(0.06))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - All Widgets (Hero Arrange Canvas matching sampleapp.png + Gallery Grid)

    private var allWidgetsArrangeAndGalleryView: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 18) {
                // Hero Interactive Desktop Canvas (matching sampleapp.png)
                arrangeCanvasSection

                // Live Liquid Glass Theme Preview Showcase (inspired by samplepics)
                LiquidGlassThemeShowcaseCard(weatherService: weatherService)
                    .padding(.horizontal, 24)

                Divider()
                    .padding(.horizontal, 24)

                // Stock Widget Gallery Grid
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Widget Gallery")
                            .font(.system(size: 16, weight: .bold))
                        Text("\(StockWidgetKind.allCases.count + 1) Ready-to-Spawn Native 7-Size Widgets")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            nav.selectedItem = .customWidgets
                            studio.openNewWidgetEditor()
                        } label: {
                            Label("New Custom JSON", systemImage: "plus")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Open the JSON Studio to build or paste a custom widget")
                    }

                    stockWidgetGalleryGrid(kinds: filteredStockKinds(for: .all))
                }
                .padding(.horizontal, 24)

                Divider()
                    .padding(.horizontal, 24)

                DeveloperAboutCard()
                    .padding(.horizontal, 24)
                    .padding(.bottom, 26)
            }
        }
    }

    private var arrangeCanvasSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Rounded Wallpaper Preview Canvas with Canva-Style Magnetic Snap Grid
            DesktopWallpaperArrangeCanvas(
                wallpaper: settings.canvasUseWallpaper ? wallpaperHolder.image : nil,
                settings: settings,
                mediaService: mediaService,
                audioAnalyzer: audioAnalyzer,
                weatherService: weatherService,
                systemData: systemData,
                aiService: aiService,
                gridEngine: gridEngine,
                customWidgetManager: customWidgetManager,
                stockWidgetManager: stockWidgetManager,
                selectedWidgetID: $nav.selectedWidgetID,
                showGridOverlay: false,
                getMusicWidgetFrame: getMusicWidgetFrame,
                onMusicWidgetMoveFromCanvas: onMusicWidgetMoveFromCanvas
            )
            .aspectRatio(16.0 / 9.2, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)

            // Exact sampleapp.png Pill Toolbar Below Canvas
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    // Blue + Add Widget pill
                    Button {
                        nav.selectedItem = .customWidgets
                        studio.openNewWidgetEditor()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.system(size: 12.5, weight: .bold))
                            Text("Add Widget")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color(red: 0.04, green: 0.52, blue: 1.0))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Create a new Custom JSON widget in Studio")

                    // Show pills
                    HStack(spacing: 6) {
                        Text("Show")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        pillToggleChip(
                            title: "Music Lyrics",
                            icon: "music.note",
                            isOn: settings.isMusicWidgetVisible,
                            helpText: "Show or hide the native Music Lyrics desktop widget"
                        ) {
                            settings.isMusicWidgetVisible.toggle()
                        }

                        pillToggleChip(
                            title: "Visualizer",
                            icon: "waveform",
                            isOn: settings.showVisualizer,
                            helpText: "Toggle the live real-time audio FFT visualizer"
                        ) {
                            settings.showVisualizer.toggle()
                        }
                    }

                    // Size segmented pills (7 dedicated sizes for Music/Stock; hidden for Custom JSON)
                    let selectedIsMusic = nav.selectedWidgetID == SettingsStore.musicWidgetID
                    let selectedStockKind: StockWidgetKind? = {
                        guard nav.selectedWidgetID.hasPrefix("stock.") else { return nil }
                        return StockWidgetKind(rawValue: String(nav.selectedWidgetID.dropFirst(6)))
                    }()
                    let selectedIsCustomJSON = !selectedIsMusic && selectedStockKind == nil

                    HStack(spacing: 6) {
                        if !selectedIsCustomJSON {
                            Text("Size")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            HStack(spacing: 3) {
                                ForEach(WidgetSize.allCases) { preset in
                                    let isActive: Bool = {
                                        if selectedIsMusic { return settings.musicWidgetSize == preset }
                                        if let kind = selectedStockKind { return stockWidgetManager.size(for: kind) == preset }
                                        return false
                                    }()
                                    Button {
                                        if selectedIsMusic {
                                            settings.musicWidgetSize = preset
                                        } else if let kind = selectedStockKind {
                                            stockWidgetManager.setSize(preset, for: kind)
                                        }
                                    } label: {
                                        Text(preset.gridLabel)
                                            .font(.system(size: 11, weight: isActive ? .bold : .semibold).monospacedDigit())
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                            .foregroundStyle(isActive ? Color.white : Color.primary)
                                            .frame(minWidth: 36, minHeight: 28)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(isActive ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.primary.opacity(0.08))
                                            )
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .contentShape(Rectangle())
                                    .help("Switch selected widget to \(preset.menuLabel) bespoke layout")
                                }
                            }
                        } else if let def = customWidgetManager.definitions.first(where: { $0.id == nav.selectedWidgetID }) {
                            Text("Fixed JSON: \(Int(def.size.width))×\(Int(def.size.height)) pt")
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 28)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                                .help("Custom JSON widgets strictly use their JSON width & height")
                        }

                        // Quick Lock / Unlock hitbox button
                        let isSelectedLocked: Bool = {
                            if selectedIsMusic { return settings.isPositionLocked }
                            if let kind = selectedStockKind { return stockWidgetManager.isLocked(kind) }
                            return customWidgetManager.isLocked(nav.selectedWidgetID)
                        }()
                        Button {
                            if selectedIsMusic {
                                settings.isPositionLocked.toggle()
                            } else if let kind = selectedStockKind {
                                stockWidgetManager.setLocked(!isSelectedLocked, for: kind)
                            } else {
                                customWidgetManager.setLocked(!isSelectedLocked, for: nav.selectedWidgetID)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isSelectedLocked ? "lock.fill" : "lock.open.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(isSelectedLocked ? "Locked" : "Unlock")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isSelectedLocked ? Color.white : Color.primary)
                            .padding(.horizontal, 10)
                            .frame(minWidth: 68, minHeight: 28)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelectedLocked ? Color.orange : Color.primary.opacity(0.08))
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .help(isSelectedLocked ? "Unlock selected widget so it can be dragged on desktop" : "Lock selected widget position on desktop")
                    }
                }
                .padding(.horizontal, 24)
            }

            // Canvas Background Row (responsive with ViewThatFits)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    canvasBackgroundLabel
                    Spacer(minLength: 8)
                    canvasBackgroundButtons
                }
                VStack(alignment: .leading, spacing: 8) {
                    canvasBackgroundLabel
                    canvasBackgroundButtons
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var canvasBackgroundLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Canvas background")
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
            Text("Drag widgets on the canvas with 16pt Canva-style magnetic grid, 20pt center crosshair & sibling snapping.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private var canvasBackgroundButtons: some View {
        HStack(spacing: 8) {
            Button {
                settings.canvasUseWallpaper = false
            } label: {
                Label("Dark", systemImage: "moon.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .foregroundStyle(!settings.canvasUseWallpaper ? Color(red: 0.04, green: 0.52, blue: 1.0) : .primary)
                    .background(
                        Capsule(style: .continuous)
                            .fill(!settings.canvasUseWallpaper ? Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.16) : Color.primary.opacity(0.06))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help("Preview widgets over a clean dark gradient backdrop")

            Button {
                loadDesktopWallpaper()
                settings.canvasUseWallpaper = true
            } label: {
                Label("Current Wallpaper", systemImage: "photo")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .foregroundStyle(settings.canvasUseWallpaper ? Color(red: 0.04, green: 0.52, blue: 1.0) : .primary)
                    .background(
                        Capsule(style: .continuous)
                            .fill(settings.canvasUseWallpaper ? Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.16) : Color.primary.opacity(0.06))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help("Preview widgets over your live macOS desktop wallpaper")
        }
    }

    private func pillToggleChip(title: String, icon: String, isOn: Bool, helpText: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(isOn ? Color(red: 0.04, green: 0.52, blue: 1.0) : .secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(isOn ? Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.16) : Color.primary.opacity(0.06))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText.isEmpty ? "Toggle \(title)" : helpText)
    }

    // MARK: - Category Gallery View

    private func categoryGalleryView(category: WidgetGalleryCategory) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 18) {
                if category == .music {
                    musicQuickControlsCard
                        .padding(.horizontal, 24)
                } else if category == .weather {
                    weatherQuickControlsCard
                        .padding(.horizontal, 24)
                    PhotoFramePickerSection(systemData: systemData, settings: settings)
                        .padding(.horizontal, 24)
                }

                stockWidgetGalleryGrid(kinds: filteredStockKinds(for: category))
                    .padding(.horizontal, 24)

                Divider()
                    .padding(.horizontal, 24)

                DeveloperAboutCard()
                    .padding(.horizontal, 24)
                    .padding(.bottom, 26)
            }
        }
    }

    private var musicQuickControlsCard: some View {
        let isPlaying = mediaService.effectiveIsPlaying && !mediaService.track.isEmpty
        return VStack(alignment: .leading, spacing: 14) {
            // Top Row: Now Playing + Playback Controls + Show/Hide/Lock
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    musicNowPlayingHeader
                    Spacer(minLength: 8)
                    musicPlaybackAndWindowButtons(isPlaying: isPlaying)
                }
                VStack(alignment: .leading, spacing: 10) {
                    musicNowPlayingHeader
                    musicPlaybackAndWindowButtons(isPlaying: isPlaying)
                }
            }

            Divider()

            // Grid Size Preset (2x1 / 2x2 / 4x2 / 4x4) + Lock & Reset Position
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    musicSizePresetRow
                    Spacer(minLength: 8)
                    musicPositionButtons
                }
                VStack(alignment: .leading, spacing: 10) {
                    musicSizePresetRow
                    musicPositionButtons
                }
            }

            Divider()

            // Audio Visualizer Settings (Toggle + Sensitivity + Bar Count)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    musicVisualizerControls
                }
                VStack(alignment: .leading, spacing: 10) {
                    musicVisualizerControls
                }
            }

            Divider()

            // Smart AI Lyrics Finder + Manual Lyric Sync (-0.5s / Reset / +0.5s)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    Toggle("Smart AI Lyrics Finder", isOn: $settings.smartLyricsFinderEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    Spacer(minLength: 8)
                    musicLyricSyncControls
                }
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Smart AI Lyrics Finder", isOn: $settings.smartLyricsFinderEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    musicLyricSyncControls
                }
            }

            Divider()

            // Hide Widget When No Music Is Playing (persisted in UserDefaults, 2s grace delay)
            HStack(spacing: 12) {
                Toggle("Hide Widget When No Music Is Playing", isOn: $settings.hideMusicWidgetWhenIdle)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("Smoothly hide the Music & Lyrics desktop widget 2 seconds after playback stops, and show it immediately when music plays again")
                Spacer(minLength: 8)
                if settings.hideMusicWidgetWhenIdle {
                    Text(settings.isMusicWidgetAutoHiddenForIdle ? "Auto-hidden (no music playing)" : "Active (hides 2s after pause)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(settings.isMusicWidgetAutoHiddenForIdle ? Color.orange : Color.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule(style: .continuous)
                                .fill((settings.isMusicWidgetAutoHiddenForIdle ? Color.orange : Color.green).opacity(0.14))
                        )
                }
            }
        }
        .font(.system(size: 12.5))
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }

    private var musicNowPlayingHeader: some View {
        HStack(spacing: 12) {
            if let art = mediaService.artworkImage {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 48, height: 48)
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(mediaService.track.isEmpty ? "Native Music Lyrics Widget" : mediaService.track.title)
                    .font(.system(size: 14.5, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(mediaService.track.isEmpty ? "Play audio to activate live synced lyrics & FFT visualizer." : "\(mediaService.track.artist)\(mediaService.track.album.isEmpty ? "" : " • \(mediaService.track.album)")")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    private func musicPlaybackAndWindowButtons(isPlaying: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                mediaService.perform(.previousTrack)
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(minWidth: 34, minHeight: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help("Previous Track")

            Button {
                mediaService.perform(.togglePlayPause)
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 38, minHeight: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(red: 1.0, green: 0.22, blue: 0.37)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help(isPlaying ? "Pause" : "Play")

            Button {
                mediaService.perform(.nextTrack)
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(minWidth: 34, minHeight: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help("Next Track")

            Button {
                settings.isMusicWidgetVisible.toggle()
                nav.selectedWidgetID = SettingsStore.musicWidgetID
            } label: {
                Text(settings.isMusicWidgetVisible ? "Hide on Desktop" : "Show on Desktop")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .contentShape(Rectangle())
        }
    }

    private var musicSizePresetRow: some View {
        HStack(spacing: 5) {
            Text("Size")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            ForEach(WidgetSize.allCases) { preset in
                let isActive = settings.musicWidgetSize == preset
                Button {
                    settings.musicWidgetSize = preset
                    nav.selectedWidgetID = SettingsStore.musicWidgetID
                } label: {
                    Text(preset.gridLabel)
                        .font(.system(size: 11, weight: isActive ? .bold : .semibold).monospacedDigit())
                        .lineLimit(1)
                        .foregroundStyle(isActive ? Color.white : Color.primary)
                        .frame(minWidth: 36, minHeight: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isActive ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.primary.opacity(0.08))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .help("Switch Music Lyrics widget to \(preset.menuLabel) dedicated layout")
            }
        }
    }

    private var musicPositionButtons: some View {
        HStack(spacing: 6) {
            Button {
                settings.isPositionLocked.toggle()
            } label: {
                Label(settings.isPositionLocked ? "Unlock Position" : "Lock Position", systemImage: settings.isPositionLocked ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .contentShape(Rectangle())
            .help(settings.isPositionLocked ? "Unlock Music Lyrics widget so it can be repositioned" : "Lock Music Lyrics widget position on desktop")

            Button {
                onMusicWidgetReset()
                nav.flashToast("Reset Music widget position")
            } label: {
                Text("Reset Position")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .contentShape(Rectangle())
            .help("Move Music Lyrics widget back to its default desktop corner")
        }
    }

    private var musicVisualizerControls: some View {
        Group {
            Toggle("Show Music Visualizer", isOn: $settings.showVisualizer)
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("Show live FFT audio equalizer bars on the Music Lyrics widget")

            HStack(spacing: 8) {
                Text("Sensitivity:")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker("Sensitivity", selection: $settings.visualizerSensitivity) {
                    ForEach(VisualizerSensitivity.allCases) { level in
                        Text(level.menuLabel).tag(level)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(minWidth: 115)
                .help("Adjust how strongly the equalizer bars react to system audio")

                Text("Bars:")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker("Bar Count", selection: $settings.visualizerBarCount) {
                    ForEach(VisualizerBarCount.allCases) { preset in
                        Text(preset.menuLabel).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(minWidth: 105)
                .help("Choose the number of FFT frequency bars")
            }
        }
    }

    private var musicLyricSyncControls: some View {
        HStack(spacing: 6) {
            Text(String(format: "Lyric Sync (%+.1fs)", mediaService.manualSyncOffset))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button("-0.5s") { mediaService.nudgeSync(by: -0.5) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Shift synced lyrics 0.5 seconds earlier")
            Button("Reset") { mediaService.resetSyncOffset() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(abs(mediaService.manualSyncOffset) < 0.05)
                .help("Reset manual lyric timing offset to 0.0s")
            Button("+0.5s") { mediaService.nudgeSync(by: 0.5) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Shift synced lyrics 0.5 seconds later")
        }
    }

    private var weatherQuickControlsCard: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                weatherQuickHeader
                Spacer(minLength: 8)
                weatherQuickInputs
            }
            VStack(alignment: .leading, spacing: 10) {
                weatherQuickHeader
                weatherQuickInputs
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private var weatherQuickHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: weatherService.snapshot.icon)
                .font(.system(size: 26))
                .foregroundStyle(.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(weatherService.snapshot.city) • \(weatherService.snapshot.isLoaded ? weatherService.formattedTemp(weatherService.snapshot.temperature) : "Loading…")")
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text("Powered by Open-Meteo (zero API key required)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    private var weatherQuickInputs: some View {
        HStack(spacing: 10) {
            TextField("Fallback city", text: $settings.weatherManualCity)
                .textFieldStyle(.roundedBorder)
                .frame(width: 130)
            Toggle("°C", isOn: $settings.weatherUseCelsius)
                .toggleStyle(.switch)
                .controlSize(.small)
            Button("Refresh") {
                weatherService.refresh(force: true)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func filteredStockKinds(for category: WidgetGalleryCategory) -> [StockWidgetKind] {
        let byCategory = (category == .all)
            ? StockWidgetKind.allCases
            : StockWidgetKind.allCases.filter { $0.category == category }
        let q = nav.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return byCategory }
        return byCategory.filter {
            $0.name.lowercased().contains(q)
                || $0.subtitle.lowercased().contains(q)
                || $0.category.rawValue.lowercased().contains(q)
        }
    }

    private func stockWidgetGalleryGrid(kinds: [StockWidgetKind]) -> some View {
        let _ = stockWidgetManager.revision
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 350), spacing: 14)], spacing: 14) {
            ForEach(kinds) { kind in
                StockWidgetGalleryCard(
                    kind: kind,
                    currentSize: stockWidgetManager.size(for: kind),
                    isInstalled: stockWidgetManager.isInstalled(kind),
                    isVisible: stockWidgetManager.isVisible(kind),
                    wallpaper: settings.canvasUseWallpaper ? wallpaperHolder.image : nil,
                    mediaService: mediaService,
                    audioAnalyzer: audioAnalyzer,
                    metrics: customWidgetManager.metrics,
                    weatherService: weatherService,
                    systemData: systemData,
                    aiService: aiService,
                    stateStore: stockWidgetManager.stateStore(for: kind),
                    onSelectSize: { newSize in
                        stockWidgetManager.setSize(newSize, for: kind)
                        nav.selectedWidgetID = "stock.\(kind.rawValue)"
                    },
                    onSpawnOrToggle: {
                        if stockWidgetManager.isVisible(kind) {
                            stockWidgetManager.setVisible(false, for: kind)
                            nav.selectedWidgetID = "stock.\(kind.rawValue)"
                            nav.flashToast("Hidden \(kind.name)")
                        } else {
                            stockWidgetManager.spawn(kind)
                            nav.selectedWidgetID = "stock.\(kind.rawValue)"
                            nav.showInspector = true
                            nav.flashToast("Added \(kind.name) (\(stockWidgetManager.size(for: kind).gridLabel)) to Desktop")
                        }
                    }
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    nav.selectedWidgetID = "stock.\(kind.rawValue)"
                    nav.showInspector = true
                }
            }
        }
    }

    // MARK: - Right Inspector Panel

    private var inspectorPanel: some View {
        let _ = stockWidgetManager.revision
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Inspector")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)

                if nav.selectedWidgetID == SettingsStore.musicWidgetID {
                    musicInspectorContent
                } else if nav.selectedWidgetID.hasPrefix("stock."),
                          let kind = StockWidgetKind(rawValue: String(nav.selectedWidgetID.dropFirst(6))) {
                    stockWidgetInspectorContent(kind)
                } else if let def = customWidgetManager.definitions.first(where: { $0.id == nav.selectedWidgetID }) {
                    customWidgetInspectorContent(def)
                } else {
                    Text("Select any widget on the canvas to customize its dedicated layout size, lock state, and settings.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(Color.primary.opacity(0.025))
    }

    private var musicInspectorContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.pink)
                    .frame(width: 30, height: 30)
                    .overlay(Image(systemName: "music.note").foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Music Lyrics")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("Native 7-Size Widget")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Toggle("Visible on Desktop", isOn: $settings.isMusicWidgetVisible)
                .help("Show or hide the Music Lyrics widget on your desktop")
            Toggle("Hide When No Music Is Playing", isOn: $settings.hideMusicWidgetWhenIdle)
                .help("Automatically hide the Music Lyrics widget 2s after playback stops and show immediately when music resumes")
            Toggle("Lock Position", isOn: $settings.isPositionLocked)
                .help("Prevent accidental dragging on the desktop")
            Toggle("Magnetic Grid Snapping", isOn: $settings.gridSnapEnabled)
                .help("Snap widgets to center crosshairs, sibling edges, and 16pt Canva grid")

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Dedicated Size Layout")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    ForEach(WidgetSize.allCases) { sz in
                        let isSelected = settings.musicWidgetSize == sz
                        Button {
                            settings.musicWidgetSize = sz
                        } label: {
                            Text(sz.gridLabel)
                                .font(.system(size: 11, weight: isSelected ? .bold : .semibold).monospacedDigit())
                                .lineLimit(1)
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.primary.opacity(0.08))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .help("Switch Music Lyrics to \(sz.menuLabel) bespoke layout")
                    }
                }
            }

            Button {
                settings.isPositionLocked.toggle()
            } label: {
                Label(settings.isPositionLocked ? "Unlock Position" : "Lock Position", systemImage: settings.isPositionLocked ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .contentShape(Rectangle())
            .help("Toggle desktop drag lock for Music Lyrics")

            Divider()

            Toggle("Show Music Visualizer", isOn: $settings.showVisualizer)
                .help("Display real-time FFT audio equalizer bars")
            Picker("Sensitivity", selection: $settings.visualizerSensitivity) {
                ForEach(VisualizerSensitivity.allCases) { level in
                    Text(level.menuLabel).tag(level)
                }
            }
            .controlSize(.small)
            .help("Visualizer reaction sensitivity")

            Picker("Bar Count", selection: $settings.visualizerBarCount) {
                ForEach(VisualizerBarCount.allCases) { preset in
                    Text(preset.menuLabel).tag(preset)
                }
            }
            .controlSize(.small)
            .help("Number of equalizer bars")

            Toggle("Smart AI Lyrics Finder", isOn: $settings.smartLyricsFinderEnabled)
                .help("Use smart matching to locate synced .lrc lyrics")

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: "Lyric Sync (%+.1fs)", mediaService.manualSyncOffset))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Button("-0.5s") { mediaService.nudgeSync(by: -0.5) }.help("Shift lyrics 0.5s earlier")
                    Button("Reset") { mediaService.resetSyncOffset() }.help("Reset lyric sync offset")
                    Button("+0.5s") { mediaService.nudgeSync(by: 0.5) }.help("Shift lyrics 0.5s later")
                }
                .controlSize(.small)
            }

            Divider()

            Button("Reset Desktop Position") {
                onMusicWidgetReset()
                nav.flashToast("Reset Music widget position")
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .help("Return Music Lyrics widget to its default desktop position")
        }
        .font(.system(size: 12.5))
    }

    private func stockWidgetInspectorContent(_ kind: StockWidgetKind) -> some View {
        let isVis = stockWidgetManager.isVisible(kind)
        let isLock = stockWidgetManager.isLocked(kind)
        let curSize = stockWidgetManager.size(for: kind)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.fromToken(kind.accentHex))
                    .frame(width: 30, height: 30)
                    .overlay(Image(systemName: kind.icon).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.name)
                        .font(.system(size: 13.5, weight: .bold))
                        .lineLimit(1)
                    Text("\(curSize.menuLabel)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Toggle("Visible on Desktop", isOn: Binding(
                get: { isVis },
                set: { stockWidgetManager.setVisible($0, for: kind) }
            ))
            .help("Show or hide \(kind.name) on your desktop")

            Toggle("Lock Position", isOn: Binding(
                get: { isLock },
                set: { stockWidgetManager.setLocked($0, for: kind) }
            ))
            .help("Lock \(kind.name) in place so it cannot be accidentally dragged")

            VStack(alignment: .leading, spacing: 6) {
                Text("Dedicated 7-Size Layout")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    ForEach(WidgetSize.allCases) { sz in
                        let isSelected = curSize == sz
                        Button {
                            stockWidgetManager.setSize(sz, for: kind)
                        } label: {
                            Text(sz.gridLabel)
                                .font(.system(size: 11, weight: isSelected ? .bold : .semibold).monospacedDigit())
                                .lineLimit(1)
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.primary.opacity(0.08))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .help("Switch \(kind.name) to \(sz.menuLabel) dedicated layout")
                    }
                }
            }

            Button {
                stockWidgetManager.setLocked(!isLock, for: kind)
            } label: {
                Label(isLock ? "Unlock Position" : "Lock Position", systemImage: isLock ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .contentShape(Rectangle())
            .help("Toggle position lock for \(kind.name)")

            if kind == .photoFrame {
                Divider()
                PhotoFramePickerSection(systemData: systemData, settings: settings, compact: true)
            } else if kind == .eventCountdown {
                Divider()
                CountdownCustomizerSection(systemData: systemData, compact: true)
            }

            Divider()

            Button("Reset Position") {
                stockWidgetManager.resetPosition(for: kind)
                nav.flashToast("Reset \(kind.name) position")
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .help("Reset \(kind.name) to its default desktop position")

            Button("Remove Widget", role: .destructive) {
                stockWidgetManager.remove(kind)
                nav.selectedWidgetID = SettingsStore.musicWidgetID
                nav.flashToast("Removed \(kind.name)")
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .help("Remove \(kind.name) from desktop")
        }
        .font(.system(size: 12.5))
    }

    private func customWidgetInspectorContent(_ def: CustomWidgetDefinition) -> some View {
        let isVis = customWidgetManager.isVisible(def.id)
        let isLock = customWidgetManager.isLocked(def.id)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.orange)
                    .frame(width: 30, height: 30)
                    .overlay(Image(systemName: "curlybraces").foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 1) {
                    Text(def.name)
                        .font(.system(size: 13.5, weight: .bold))
                        .lineLimit(1)
                    Text("JSON Fixed: \(Int(def.size.width)) × \(Int(def.size.height)) pt")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Toggle("Visible on Desktop", isOn: Binding(
                get: { isVis },
                set: { customWidgetManager.setVisible($0, for: def.id) }
            ))
            .help("Show or hide this custom JSON widget on your desktop")

            Toggle("Lock Position", isOn: Binding(
                get: { isLock },
                set: { customWidgetManager.setLocked($0, for: def.id) }
            ))
            .help("Lock this custom widget in place on your desktop")

            Text("Custom JSON widgets strictly render at the exact width & height defined in their JSON. Edit JSON to resize.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Button {
                customWidgetManager.setLocked(!isLock, for: def.id)
            } label: {
                Label(isLock ? "Unlock Position" : "Lock Position", systemImage: isLock ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .contentShape(Rectangle())
            .help("Toggle drag lock for \(def.name)")

            Divider()

            Button("Edit JSON in Studio") {
                if let raw = customWidgetManager.rawJSONByID[def.id] {
                    studio.loadJSON(raw, widgetID: def.id, openEditor: true)
                    nav.selectedItem = .customWidgets
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .help("Open this widget's JSON definition in the Studio editor")

            Button("Reset Position") {
                customWidgetManager.resetPosition(for: def.id)
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .help("Move this custom widget back to its default desktop position")

            Button("Remove Widget", role: .destructive) {
                customWidgetManager.deleteWidget(id: def.id)
                nav.selectedWidgetID = SettingsStore.musicWidgetID
                nav.flashToast("Removed \(def.name)")
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .help("Permanently delete \(def.name)")
        }
        .font(.system(size: 12.5))
    }

    // MARK: - My Custom Widgets (Clean Gallery First -> Separate JSON Editor View)

    @ViewBuilder
    private var embeddedCustomWidgetStudio: some View {
        if studio.isEditorOpen {
            customWidgetJSONEditorScreen
        } else {
            myCustomWidgetsGalleryScreen
        }
    }

    private var myCustomWidgetsGalleryScreen: some View {
        let userWidgets = filteredUserCustomWidgets
        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 18) {
                // Clean Header with prominent "+ Add Custom Widget" CTA
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        myCustomWidgetsIntro
                        Spacer(minLength: 8)
                        myCustomWidgetsActions
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        myCustomWidgetsIntro
                        myCustomWidgetsActions
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                )
                .padding(.horizontal, 24)

                if userWidgets.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "curlybraces.square")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("No Custom Widgets Yet")
                            .font(.system(size: 16, weight: .bold))
                        Text("Create your own JSON widget from scratch, paste AI-generated JSON from ChatGPT/Claude/Gemini, or customize any built-in widget's JSON.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 440)
                        HStack(spacing: 10) {
                            Button {
                                studio.openNewWidgetEditor()
                            } label: {
                                Label("Add Custom Widget", systemImage: "plus")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 30)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderedProminent)
                            .contentShape(Rectangle())

                            Button {
                                studio.openNewWidgetEditor()
                                studio.pasteFromClipboard()
                            } label: {
                                Label("Paste JSON from Clipboard", systemImage: "doc.on.clipboard")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 30)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.bordered)
                            .contentShape(Rectangle())
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 54)
                    .padding(.horizontal, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.primary.opacity(0.03))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                            )
                    )
                    .padding(.horizontal, 24)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 14)], spacing: 14) {
                        ForEach(userWidgets) { def in
                            userCustomWidgetCard(def)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 26)
                }
            }
            .padding(.top, 4)
        }
    }

    private var filteredUserCustomWidgets: [CustomWidgetDefinition] {
        let base = customWidgetManager.userCustomDefinitions
        let q = nav.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.name.lowercased().contains(q) || $0.id.lowercased().contains(q)
        }
    }

    private var myCustomWidgetsIntro: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Your Saved Custom Widgets")
                .font(.system(size: 15, weight: .bold))
                .lineLimit(1)
            Text("Manage your custom JSON widgets here. Built-in widgets live in their own categories in the sidebar.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
    }

    private var myCustomWidgetsActions: some View {
        HStack(spacing: 8) {
            Button {
                studio.openNewWidgetEditor()
                studio.pasteFromClipboard()
            } label: {
                Label("Paste JSON", systemImage: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .contentShape(Rectangle())
            .help("Open JSON Editor and immediately paste JSON from clipboard")

            Button {
                studio.openNewWidgetEditor()
            } label: {
                Label("Add Custom Widget", systemImage: "plus")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 30)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color(red: 0.04, green: 0.52, blue: 1.0))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .help("Create a brand-new custom JSON widget")
        }
    }

    private func userCustomWidgetCard(_ def: CustomWidgetDefinition) -> some View {
        let isVisible = customWidgetManager.isVisible(def.id)
        return VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if settings.canvasUseWallpaper, let wp = wallpaperHolder.image {
                    Image(nsImage: wp)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .overlay(Color.black.opacity(0.18))
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.16, blue: 0.30),
                            Color(red: 0.18, green: 0.11, blue: 0.28)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                let fitScale = min(
                    1.0,
                    min(230.0 / max(1, def.size.width), 130.0 / max(1, def.size.height))
                )
                CustomWidgetRendererView(
                    definition: def,
                    mediaService: mediaService,
                    audioAnalyzer: audioAnalyzer,
                    metrics: customWidgetManager.metrics,
                    weatherService: weatherService,
                    systemData: systemData,
                    stateStore: customWidgetManager.stateStore(for: def.id, initial: def.initialState),
                    aiService: aiService,
                    showShadowPadding: false,
                    scaleFactor: fitScale
                )
                .allowsHitTesting(false)
            }
            .frame(height: 148)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.orange)
                        .frame(width: 24, height: 24)
                    Image(systemName: "curlybraces")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(def.name)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                    Text("\(Int(def.size.width)) × \(Int(def.size.height)) pt • \(isVisible ? "On Desktop" : "Hidden")")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 6) {
                Button {
                    customWidgetManager.setVisible(!isVisible, for: def.id)
                    nav.flashToast(isVisible ? "Hidden \(def.name)" : "Spawned \(def.name) on Desktop")
                } label: {
                    Text(isVisible ? "Hide" : "Spawn")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .contentShape(Rectangle())
                .help(isVisible ? "Hide \(def.name) from your desktop" : "Spawn \(def.name) onto your desktop")

                Button {
                    let raw = customWidgetManager.rawJSONByID[def.id] ?? EmbeddedStudioModel.blankStarterJSON
                    studio.loadJSON(raw, widgetID: def.id, openEditor: true)
                } label: {
                    Text("Edit")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(minWidth: 44, minHeight: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .contentShape(Rectangle())
                .help("Open \(def.name) in the JSON code editor")

                Button(role: .destructive) {
                    customWidgetManager.deleteWidget(id: def.id)
                    nav.flashToast("Deleted \(def.name)")
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(minWidth: 30, minHeight: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .contentShape(Rectangle())
                .help("Delete \(def.name)")
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }

    // Separate JSON Code Editor + Live Preview Screen
    private var customWidgetJSONEditorScreen: some View {
        VStack(spacing: 0) {
            // Top Back Navigation Bar
            HStack(spacing: 10) {
                Button {
                    studio.closeEditor()
                } label: {
                    Label("Back to My Custom Widgets", systemImage: "chevron.left")
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .contentShape(Rectangle())
                .help("Return to your saved custom widgets gallery")

                if let def = studio.parsedDefinition {
                    Text(studio.selectedWidgetID == nil ? "New Widget: \(def.name)" : "Editing: \(def.name)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(0.035))

            Divider()

            HSplitView {
                // Left: JSON Editor + Clipboard/Clear Toolbar + Save CTA
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Button {
                            studio.pasteFromClipboard()
                        } label: {
                            Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(minHeight: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .contentShape(Rectangle())

                        Button {
                            studio.clearEditor()
                        } label: {
                            Label("Clear", systemImage: "xmark.circle")
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .frame(minHeight: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .contentShape(Rectangle())

                        Button {
                            studio.formatJSON()
                        } label: {
                            Text("Format")
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                                .frame(minHeight: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .contentShape(Rectangle())

                        Spacer(minLength: 4)

                        if let id = studio.selectedWidgetID,
                           customWidgetManager.definitions.contains(where: { $0.id == id }) {
                            Button("Delete", role: .destructive) {
                                customWidgetManager.deleteWidget(id: id)
                                studio.selectedWidgetID = nil
                                studio.closeEditor()
                                nav.flashToast("Deleted custom widget")
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.03))

                    Divider()

                    StudioPlainJSONEditor(text: $studio.jsonText)
                        .frame(minHeight: 220, maxHeight: .infinity)

                    // Detailed Validation Status Banner (Line/Col + Coding Path)
                    HStack(alignment: .top, spacing: 8) {
                        if let err = studio.validationError {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .padding(.top, 1)
                            Text(err)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.red)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if let def = studio.parsedDefinition {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Text("Valid JSON • \(def.name) (\(Int(def.size.width))×\(Int(def.size.height)) pt)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.green)
                                .lineLimit(1)
                        } else {
                            Image(systemName: "doc.text").foregroundStyle(.secondary)
                            Text("Paste AI-generated JSON or edit below").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if let msg = studio.statusMessage {
                            Text(msg).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(studio.validationError != nil ? Color.red.opacity(0.09) : Color.primary.opacity(0.04))

                    Divider()

                    HStack(spacing: 8) {
                        Button("Clear") { studio.clearEditor() }
                            .controlSize(.small)
                            .help("Clear all JSON text from the editor")
                        Button("Paste from Clipboard") { studio.pasteFromClipboard() }
                            .controlSize(.small)
                            .help("Paste JSON from your clipboard (automatically strips markdown fences)")
                        Spacer()
                        Button("Save & Spawn to Desktop") {
                            do {
                                let saved = try customWidgetManager.saveAndSpawn(jsonString: studio.jsonText, markAsUserCustom: true)
                                studio.selectedWidgetID = saved.id
                                studio.jsonText = customWidgetManager.rawJSONByID[saved.id] ?? studio.jsonText
                                studio.flashStatus("Spawned \(saved.name)")
                                nav.flashToast("Saved & Spawned \(saved.name)")
                            } catch {
                                studio.validationError = error.localizedDescription
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(studio.parsedDefinition == nil)
                        .help("Save this custom widget JSON and spawn it onto your desktop")
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.03))
                }
                .frame(minWidth: 330)

                // Right: Live Preview / Schema Docs / AI Prompt Generator
                VStack(spacing: 0) {
                    HStack {
                        Picker("Studio View", selection: $studio.rightTab) {
                            ForEach(EmbeddedStudioModel.StudioRightTab.allCases) { tab in
                                Text(tab.rawValue).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .help("Switch between Live Preview, Schema Reference, and AI Prompt Builder")
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.03))

                    Divider()

                    switch studio.rightTab {
                    case .preview:
                        studioLivePreviewCanvas
                    case .schema:
                        ScrollView {
                            Text(CustomWidgetTemplates.schemaDocsMarkdown)
                                .font(.system(size: 11.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                    case .prompt:
                        studioAIPromptGenerator
                    }
                }
                .frame(minWidth: 280)
            }
        }
    }

    private var studioLivePreviewCanvas: some View {
        VStack(spacing: 0) {
            ZStack {
                if settings.canvasUseWallpaper, let wp = wallpaperHolder.image {
                    Image(nsImage: wp)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .overlay(Color.black.opacity(0.18))
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.08, green: 0.14, blue: 0.28),
                            Color(red: 0.16, green: 0.10, blue: 0.26),
                            Color(red: 0.07, green: 0.09, blue: 0.15)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                if let def = studio.parsedDefinition {
                    GeometryReader { geo in
                        let fit = min(
                            1.0,
                            min((geo.size.width - 36) / max(1, def.size.width + 36),
                                (geo.size.height - 64) / max(1, (def.size.height > 0 ? def.size.height : 260) + 36))
                        )
                        VStack(spacing: 10) {
                            CustomWidgetRendererView(
                                definition: def,
                                mediaService: mediaService,
                                audioAnalyzer: audioAnalyzer,
                                metrics: customWidgetManager.metrics,
                                weatherService: weatherService,
                                systemData: systemData,
                                stateStore: customWidgetManager.stateStore(for: def.id, initial: def.initialState),
                                aiService: aiService,
                                showShadowPadding: true,
                                scaleFactor: max(0.35, fit)
                            )
                            Text("Fixed JSON Size: \(Int(def.size.width)) × \(Int(def.size.height)) pt")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.90))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.48)))
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.bubble")
                            .font(.system(size: 26))
                            .foregroundStyle(.white.opacity(0.75))
                        Text("Fix JSON syntax or schema error to preview")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Live Shell / Token Diagnostics Inspector Panel
            if !shellService.activeDiagnostics.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Token & Shell Diagnostics", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Dismiss") { shellService.clearDiagnostics() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .help("Clear displayed token diagnostic warnings")
                    }
                    ForEach(shellService.activeDiagnostics.prefix(3)) { diag in
                        HStack(alignment: .top, spacing: 6) {
                            Text(diag.badge)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange.opacity(0.16)))
                            Text(diag.detail)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.primary.opacity(0.85))
                                .textSelection(.enabled)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(10)
                .background(Color.orange.opacity(0.08))
            }
        }
    }

    private var studioAIPromptGenerator: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Describe the widget you want, then copy the prompt into ChatGPT, Claude, or Gemini:")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("e.g. Cyberpunk Pomodoro timer with live weather & battery ring", text: $studio.aiIdeaText)
                    .textFieldStyle(.roundedBorder)
                Button("Generate") {
                    studio.regenerateAIPrompt()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            ScrollView {
                Text(studio.generatedPrompt)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
            }

            HStack {
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(studio.generatedPrompt, forType: .string)
                    studio.flashStatus("Copied AI Prompt!")
                    nav.flashToast("Copied AI Widget Prompt")
                } label: {
                    Label("Copy AI Prompt", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }

    // MARK: - Permissions & Settings View

    private var permissionsAndSettingsView: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 20) {
                // Permissions Card Group
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("System Permissions")
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        Button("Refresh Status") {
                            permissionsService.refreshAll()
                        }
                        .controlSize(.small)
                    }

                    ForEach(PermissionKind.allCases) { kind in
                        let st = permissionsService.status(for: kind)
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.fromToken(kind.badgeColorHex))
                                    .frame(width: 30, height: 30)
                                Image(systemName: kind.iconName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(kind.description)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(st.isGranted ? Color.green : Color.orange)
                                    .frame(width: 7, height: 7)
                                Text(st.label)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(st.isGranted ? .green : .orange)
                            }
                            if st.isGranted {
                                Button("Open Settings") {
                                    permissionsService.openSettingsPane(for: kind)
                                }
                                .controlSize(.small)
                                .help("Open the \(kind.title) pane in macOS System Settings")
                            } else {
                                HStack(spacing: 6) {
                                    Button("Grant") {
                                        permissionsService.grant(kind)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .help("Request \(kind.title) permission")

                                    Button("Settings") {
                                        permissionsService.openSettingsPane(for: kind)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .help("Open the exact \(kind.title) Privacy pane in System Settings")
                                }
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                    }
                }

                Divider()

                // AI Engine Settings (OpenAI + Apple Intelligence)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Ask AI Engine")
                        .font(.system(size: 15, weight: .bold))
                    Text("Active provider: \(aiService.activeProviderLabel)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        SecureField("Optional OpenAI API Key (sk-...)", text: $settings.openAIAPIKey)
                            .textFieldStyle(.roundedBorder)
                        TextField("Model", text: $settings.openAIModel)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                    }
                    Text("Leave the API key empty to automatically fall back to on-device Apple Intelligence (FoundationModels).")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Divider()

                // Google Account Integration (Google Tasks + Google Calendar)
                GoogleAccountSettingsSection { msg in
                    nav.flashToast(msg)
                }

                Divider()

                // Configuration Export & Import
                VStack(alignment: .leading, spacing: 10) {
                    Text("Configuration Backup & Transfer")
                        .font(.system(size: 15, weight: .bold))
                    Text("Export custom JSON widgets, active desktop positions, and Liquid Glass appearance into a portable .widgetpane file, or import an existing backup.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            nav.showExportConfigSheet = true
                        } label: {
                            Label("Export Config…", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(minHeight: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Open the selective Export Configuration modal")

                        Button {
                            if let summary = ConfigBundleService.importWithOpenPanel(
                                settings: settings,
                                systemData: systemData,
                                stockWidgetManager: stockWidgetManager,
                                customWidgetManager: customWidgetManager,
                                onMoveMusicWidget: onMusicWidgetMoveFromCanvas
                            ) {
                                nav.flashToast(summary)
                            }
                        } label: {
                            Label("Import Config…", systemImage: "square.and.arrow.down")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(minHeight: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Load a .widgetpane or .json configuration bundle")
                    }
                }

                Divider()

                // Weather, Photo Frame, Countdown & General Preferences
                VStack(alignment: .leading, spacing: 12) {
                    Text("Weather, Media & Desktop")
                        .font(.system(size: 15, weight: .bold))

                    HStack(spacing: 12) {
                        Text("Fallback City:")
                            .font(.system(size: 12.5, weight: .medium))
                        TextField("Sydney", text: $settings.weatherManualCity)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                        Toggle("Use Celsius (°C)", isOn: $settings.weatherUseCelsius)
                            .toggleStyle(.switch)
                        Button("Update Now") {
                            weatherService.refresh(force: true)
                        }
                        .controlSize(.small)
                    }

                    PhotoFramePickerSection(systemData: systemData, settings: settings)

                    Toggle("Magnetic 16pt Desktop Grid & Alignment Guides", isOn: $settings.gridSnapEnabled)
                }

                Divider()

                // Native Login Startup (Instant Background Widgets)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.green.opacity(0.18))
                                    .frame(width: 28, height: 28)
                                Image(systemName: "bolt.shield.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.green)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Native Login Startup")
                                    .font(.system(size: 15, weight: .bold))
                                Text(launchAtLogin.statusDetail)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(launchAtLogin.isAgentInstalled ? .green : .secondary)
                            }
                        }
                        Spacer()
                        Button("Login Items Settings…") {
                            launchAtLogin.openLoginItemsSettings()
                        }
                        .controlSize(.small)
                        .help("Open macOS System Settings → General → Login Items & Extensions")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: $settings.launchAtLoginEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Launch WidgetPane Automatically at Login")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Uses a high-priority macOS Aqua LaunchAgent so widgets load immediately as you log in — before the Desktop finishes appearing.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .toggleStyle(.switch)

                        Toggle(isOn: $settings.startInBackgroundAtLogin) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Run Silently in Background at Startup (Widgets Only)")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Keeps the WidgetPane Control App window and Dock icon hidden after boot so only your desktop widgets appear. Open WidgetPane anytime from the menu bar or Spotlight.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .toggleStyle(.switch)
                        .disabled(!settings.launchAtLoginEnabled)

                        if let err = launchAtLogin.lastError {
                            Text("Startup agent warning: \(err)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }

                Divider()

                // Diagnostic Logs Export
                VStack(alignment: .leading, spacing: 10) {
                    Text("Diagnostics & Logs")
                        .font(.system(size: 15, weight: .bold))
                    Text("Records widget window levels, active Liquid Glass key-appearance states, theme changes, ScreenCaptureKit/Audio status, and spawn events (\(diagnostics.entries.count) events recorded).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button {
                            let perms = PermissionKind.allCases.map { "\($0.title): \(permissionsService.status(for: $0).label)" }
                            if let url = diagnostics.exportToFile(
                                windowSnapshots: getDiagnosticWindowSnapshots(),
                                audioStatus: "\(audioAnalyzer.status) (screenCaptureAccess=\(audioAnalyzer.hasScreenCaptureAccess))",
                                permissionsSummary: perms
                            ) {
                                nav.flashToast("Saved \(url.lastPathComponent)")
                            } else {
                                nav.flashToast("Failed to save diagnostic logs")
                            }
                        } label: {
                            Label("Export Diagnostic Logs…", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(minHeight: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .contentShape(Rectangle())
                        .help("Save a full WidgetPane diagnostic log file to Desktop and reveal in Finder")

                        Button {
                            let perms = PermissionKind.allCases.map { "\($0.title): \(permissionsService.status(for: $0).label)" }
                            diagnostics.copyToClipboard(
                                windowSnapshots: getDiagnosticWindowSnapshots(),
                                audioStatus: "\(audioAnalyzer.status) (screenCaptureAccess=\(audioAnalyzer.hasScreenCaptureAccess))",
                                permissionsSummary: perms
                            )
                            nav.flashToast("Copied Diagnostic Logs to Clipboard")
                        } label: {
                            Label("Copy to Clipboard", systemImage: "doc.on.doc")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(minHeight: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .contentShape(Rectangle())
                        .help("Copy the full diagnostic report to your clipboard")
                    }
                }

                Divider()

                // About Section
                DeveloperAboutCard()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
    }

    private func loadDesktopWallpaper() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let img = NSImage(contentsOf: url) else {
            return
        }
        wallpaperHolder.image = img
    }
}

// MARK: - Permissions Onboarding Banner

private struct PermissionsOnboardingBanner: View {
    @ObservedObject var permissions: PermissionsService

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                bannerHeader
                Spacer(minLength: 8)
                bannerChips
            }
            VStack(alignment: .leading, spacing: 8) {
                bannerHeader
                ScrollView(.horizontal, showsIndicators: false) {
                    bannerChips
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.8)
                )
        )
    }

    private var bannerHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Permissions Needed for Full Access")
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text("Grant once — WidgetPane Dev Cert preserves TCC permissions across rebuilds.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    private var bannerChips: some View {
        HStack(spacing: 6) {
            ForEach(PermissionKind.allCases.filter(\.isCoreSystemPermission)) { kind in
                let granted = permissions.status(for: kind).isGranted
                if granted {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.green)
                        Text(kind.shortTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.green.opacity(0.12)))
                } else {
                    Button {
                        permissions.grant(kind)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: kind.iconName)
                                .font(.system(size: 10.5))
                            Text("Grant \(kind.shortTitle)")
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(Capsule().fill(Color(red: 0.04, green: 0.52, blue: 1.0)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                }
            }
        }
    }
}

// MARK: - Interactive Canva-Style Desktop Wallpaper Arrange Canvas

private final class CanvasDragState: ObservableObject {
    @Published var activeWidgetID: String?
    @Published var liveCardFrames: [String: CGRect] = [:]
    @Published var activeGuides: [AlignmentGuideLine] = []
    var startWindowOrigins: [String: CGPoint] = [:]
    var lastGuideIDs = Set<String>()
}

private struct DesktopWallpaperArrangeCanvas: View {
    let wallpaper: NSImage?
    @ObservedObject var settings: SettingsStore
    @ObservedObject var mediaService: MediaControlService
    @ObservedObject var audioAnalyzer: AudioAnalyzerService
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var systemData: SystemDataService
    let aiService: AIService
    let gridEngine: DesktopGridEngine
    @ObservedObject var customWidgetManager: CustomWidgetManager
    @ObservedObject var stockWidgetManager: StockWidgetManager
    @Binding var selectedWidgetID: String
    var showGridOverlay: Bool = false

    let getMusicWidgetFrame: () -> CGRect?
    let onMusicWidgetMoveFromCanvas: (CGPoint) -> Void

    @StateObject private var dragState = CanvasDragState()

    var body: some View {
        let _ = stockWidgetManager.revision
        return GeometryReader { geo in
            let canvasSize = geo.size
            let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.frame
                ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let scaleX = canvasSize.width / max(1, screenFrame.width)
            let scaleY = canvasSize.height / max(1, screenFrame.height)

            ZStack {
                // Wallpaper or Dark Studio Gradient Background
                if let wallpaper {
                    Image(nsImage: wallpaper)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: canvasSize.width, height: canvasSize.height)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.08, green: 0.13, blue: 0.24),
                            Color(red: 0.11, green: 0.09, blue: 0.20),
                            Color(red: 0.05, green: 0.07, blue: 0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                // Optional Subtle 16pt Canva Magnetic Grid Overlay
                if showGridOverlay {
                    canvaGridOverlay(canvasSize: canvasSize, screenFrame: screenFrame, scaleX: scaleX, scaleY: scaleY)
                        .allowsHitTesting(false)
                }

                // Safe-Margin Dashed Border & Subtle Center Reference Lines
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .padding(10)
                    .allowsHitTesting(false)

                Path { p in
                    p.move(to: CGPoint(x: canvasSize.width / 2, y: 10))
                    p.addLine(to: CGPoint(x: canvasSize.width / 2, y: canvasSize.height - 10))
                    p.move(to: CGPoint(x: 10, y: canvasSize.height / 2))
                    p.addLine(to: CGPoint(x: canvasSize.width - 10, y: canvasSize.height / 2))
                }
                .stroke(
                    Color.white.opacity(dragState.activeWidgetID != nil ? 0.22 : 0.14),
                    style: StrokeStyle(lineWidth: 0.9, dash: [4, 5])
                )
                .allowsHitTesting(false)

                // Subtle macOS-style desktop clock reference
                VStack(spacing: 1) {
                    Text(Date(), format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                    Text(Date(), format: .dateTime.hour().minute())
                        .font(.system(size: 28, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.90))
                }
                .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                .position(x: canvasSize.width * 0.5, y: canvasSize.height * 0.16)
                .allowsHitTesting(false)

                // Active Native Music Lyrics Widget
                if settings.isMusicWidgetVisible, let actualFrame = getMusicWidgetFrame() {
                    let wid = SettingsStore.musicWidgetID
                    let frame = dragState.liveCardFrames[wid] ?? actualFrame
                    let isSelected = selectedWidgetID == wid
                    let isDragging = dragState.activeWidgetID == wid
                    let inset = WidgetSize.windowShadowInset
                    let winSize = CGSize(width: actualFrame.width + inset * 2, height: actualFrame.height + inset * 2)
                    let w = max(62, frame.width * scaleX)
                    let h = max(30, frame.height * scaleY)
                    let cx = (frame.midX - screenFrame.minX) * scaleX
                    let cy = (screenFrame.maxY - frame.midY) * scaleY

                    canvasWidgetTile(
                        title: "Music Lyrics",
                        subtitle: settings.isMusicWidgetAutoHiddenForIdle ? "Auto-hidden" : settings.musicWidgetSize.gridLabel,
                        icon: "music.note",
                        accent: .pink,
                        size: CGSize(width: w, height: h),
                        isSelected: isSelected,
                        isDragging: isDragging
                    )
                    .position(x: min(max(w / 2, cx), canvasSize.width - w / 2), y: min(max(h / 2, cy), canvasSize.height - h / 2))
                    .zIndex(isDragging ? 20 : (isSelected ? 10 : 1))
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                handleLiveCanvasDrag(
                                    widgetID: wid,
                                    actualCardFrame: actualFrame,
                                    windowSize: winSize,
                                    shadowInset: inset,
                                    translation: value.translation,
                                    scaleX: scaleX,
                                    scaleY: scaleY,
                                    applyOrigin: onMusicWidgetMoveFromCanvas
                                )
                            }
                            .onEnded { value in
                                finishCanvasDrag(
                                    widgetID: wid,
                                    actualCardFrame: actualFrame,
                                    windowSize: winSize,
                                    shadowInset: inset,
                                    translation: value.translation,
                                    scaleX: scaleX,
                                    scaleY: scaleY,
                                    applyOrigin: onMusicWidgetMoveFromCanvas
                                )
                            }
                    )
                    .onTapGesture {
                        selectedWidgetID = wid
                    }
                }

                // Active Built-In Stock Widgets
                ForEach(stockWidgetManager.installedKinds) { kind in
                    if stockWidgetManager.isVisible(kind), let actualFrame = stockWidgetManager.controllerFrame(for: kind) {
                        let wid = "stock.\(kind.rawValue)"
                        let frame = dragState.liveCardFrames[wid] ?? actualFrame
                        let isSelected = selectedWidgetID == wid
                        let isDragging = dragState.activeWidgetID == wid
                        let inset: CGFloat = 18
                        let winSize = CGSize(width: actualFrame.width + inset * 2, height: actualFrame.height + inset * 2)
                        let w = max(54, frame.width * scaleX)
                        let h = max(34, frame.height * scaleY)
                        let cx = (frame.midX - screenFrame.minX) * scaleX
                        let cy = (screenFrame.maxY - frame.midY) * scaleY

                        canvasWidgetTile(
                            title: kind.name,
                            subtitle: stockWidgetManager.size(for: kind).gridLabel,
                            icon: kind.icon,
                            accent: Color.fromToken(kind.accentHex),
                            size: CGSize(width: w, height: h),
                            isSelected: isSelected,
                            isDragging: isDragging
                        )
                        .position(x: min(max(w / 2, cx), canvasSize.width - w / 2), y: min(max(h / 2, cy), canvasSize.height - h / 2))
                        .zIndex(isDragging ? 20 : (isSelected ? 10 : 1))
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    handleLiveCanvasDrag(
                                        widgetID: wid,
                                        actualCardFrame: actualFrame,
                                        windowSize: winSize,
                                        shadowInset: inset,
                                        translation: value.translation,
                                        scaleX: scaleX,
                                        scaleY: scaleY,
                                        applyOrigin: { origin in
                                            stockWidgetManager.setOriginFromCanvas(kind: kind, origin: origin)
                                        }
                                    )
                                }
                                .onEnded { value in
                                    finishCanvasDrag(
                                        widgetID: wid,
                                        actualCardFrame: actualFrame,
                                        windowSize: winSize,
                                        shadowInset: inset,
                                        translation: value.translation,
                                        scaleX: scaleX,
                                        scaleY: scaleY,
                                        applyOrigin: { origin in
                                            stockWidgetManager.setOriginFromCanvas(kind: kind, origin: origin)
                                        }
                                    )
                                }
                        )
                        .onTapGesture {
                            selectedWidgetID = wid
                        }
                    }
                }

                // Active Custom JSON Widgets
                ForEach(customWidgetManager.definitions) { def in
                    if customWidgetManager.isVisible(def.id), let actualFrame = customWidgetManager.controllerFrame(for: def.id) {
                        let wid = def.id
                        let frame = dragState.liveCardFrames[wid] ?? actualFrame
                        let isSelected = selectedWidgetID == wid
                        let isDragging = dragState.activeWidgetID == wid
                        let inset: CGFloat = 18
                        let winSize = CGSize(width: actualFrame.width + inset * 2, height: actualFrame.height + inset * 2)
                        let w = max(56, frame.width * scaleX)
                        let h = max(34, frame.height * scaleY)
                        let cx = (frame.midX - screenFrame.minX) * scaleX
                        let cy = (screenFrame.maxY - frame.midY) * scaleY

                        canvasWidgetTile(
                            title: def.name,
                            subtitle: "\(Int(def.size.width))×\(Int(def.size.height))",
                            icon: "square.grid.2x2.fill",
                            accent: .cyan,
                            size: CGSize(width: w, height: h),
                            isSelected: isSelected,
                            isDragging: isDragging
                        )
                        .position(x: min(max(w / 2, cx), canvasSize.width - w / 2), y: min(max(h / 2, cy), canvasSize.height - h / 2))
                        .zIndex(isDragging ? 20 : (isSelected ? 10 : 1))
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    handleLiveCanvasDrag(
                                        widgetID: wid,
                                        actualCardFrame: actualFrame,
                                        windowSize: winSize,
                                        shadowInset: inset,
                                        translation: value.translation,
                                        scaleX: scaleX,
                                        scaleY: scaleY,
                                        applyOrigin: { origin in
                                            customWidgetManager.setOriginFromCanvas(id: wid, origin: origin)
                                        }
                                    )
                                }
                                .onEnded { value in
                                    finishCanvasDrag(
                                        widgetID: wid,
                                        actualCardFrame: actualFrame,
                                        windowSize: winSize,
                                        shadowInset: inset,
                                        translation: value.translation,
                                        scaleX: scaleX,
                                        scaleY: scaleY,
                                        applyOrigin: { origin in
                                            customWidgetManager.setOriginFromCanvas(id: wid, origin: origin)
                                        }
                                    )
                                }
                        )
                        .onTapGesture {
                            selectedWidgetID = wid
                        }
                    }
                }

                // Glowing Canva-Style Alignment Guides & Exact Screen Center Crosshairs
                if !dragState.activeGuides.isEmpty {
                    canvaAlignmentGuidesLayer(
                        guides: dragState.activeGuides,
                        screenFrame: screenFrame,
                        canvasSize: canvasSize,
                        scaleX: scaleX,
                        scaleY: scaleY
                    )
                    .zIndex(50)
                    .allowsHitTesting(false)
                }

                // Live Coordinate & Snap HUD Pill
                if let hudText = liveHUDText(screenFrame: screenFrame) {
                    Text(hudText)
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.black.opacity(0.72))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color(red: 0.30, green: 0.85, blue: 1.0).opacity(0.65), lineWidth: 1)
                                )
                        )
                        .shadow(color: Color(red: 0.18, green: 0.78, blue: 1.0).opacity(0.35), radius: 8)
                        .position(x: canvasSize.width / 2, y: canvasSize.height - 20)
                        .zIndex(60)
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.9)
            )
            .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
        }
    }

    // MARK: - Live Canva Drag & Magnetic Snap Helpers

    private func handleLiveCanvasDrag(
        widgetID: String,
        actualCardFrame: CGRect,
        windowSize: CGSize,
        shadowInset: CGFloat,
        translation: CGSize,
        scaleX: CGFloat,
        scaleY: CGFloat,
        applyOrigin: (CGPoint) -> Void
    ) {
        if selectedWidgetID != widgetID {
            selectedWidgetID = widgetID
        }
        if dragState.startWindowOrigins[widgetID] == nil {
            dragState.startWindowOrigins[widgetID] = CGPoint(
                x: actualCardFrame.minX - shadowInset,
                y: actualCardFrame.minY - shadowInset
            )
        }
        guard let startWin = dragState.startWindowOrigins[widgetID] else { return }

        let proposedOrigin = CGPoint(
            x: startWin.x + translation.width / max(0.01, scaleX),
            y: startWin.y - translation.height / max(0.01, scaleY)
        )

        let snapResult = gridEngine.snap(
            widgetID: widgetID,
            proposedWindowOrigin: proposedOrigin,
            windowSize: windowSize,
            shadowInset: shadowInset
        )

        // Tactile haptic tick whenever a new magnetic alignment guide locks in
        let newGuideIDs = Set(snapResult.guides.map(\.id))
        if !newGuideIDs.subtracting(dragState.lastGuideIDs).isEmpty {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        dragState.lastGuideIDs = newGuideIDs

        dragState.activeWidgetID = widgetID
        dragState.activeGuides = snapResult.guides
        dragState.liveCardFrames[widgetID] = CGRect(
            x: snapResult.origin.x + shadowInset,
            y: snapResult.origin.y + shadowInset,
            width: actualCardFrame.width,
            height: actualCardFrame.height
        )

        // Move the REAL desktop widget in real time as the user drags inside the app!
        applyOrigin(snapResult.origin)
    }

    private func finishCanvasDrag(
        widgetID: String,
        actualCardFrame: CGRect,
        windowSize: CGSize,
        shadowInset: CGFloat,
        translation: CGSize,
        scaleX: CGFloat,
        scaleY: CGFloat,
        applyOrigin: (CGPoint) -> Void
    ) {
        if let startWin = dragState.startWindowOrigins[widgetID] {
            let proposedOrigin = CGPoint(
                x: startWin.x + translation.width / max(0.01, scaleX),
                y: startWin.y - translation.height / max(0.01, scaleY)
            )
            let snapResult = gridEngine.snap(
                widgetID: widgetID,
                proposedWindowOrigin: proposedOrigin,
                windowSize: windowSize,
                shadowInset: shadowInset
            )
            applyOrigin(snapResult.origin)
        }
        gridEngine.endDrag(widgetID: widgetID)
        dragState.startWindowOrigins.removeValue(forKey: widgetID)
        dragState.liveCardFrames.removeValue(forKey: widgetID)
        dragState.activeWidgetID = nil
        dragState.lastGuideIDs.removeAll()
        withAnimation(.easeOut(duration: 0.16)) {
            dragState.activeGuides = []
        }
    }

    private func liveHUDText(screenFrame: CGRect) -> String? {
        guard let wid = dragState.activeWidgetID, let card = dragState.liveCardFrames[wid] else {
            return nil
        }
        let x = Int(round(card.minX - screenFrame.minX))
        let yFromTop = Int(round(screenFrame.maxY - card.maxY))
        let hasCenterX = dragState.activeGuides.contains(where: { $0.isCenterGuide && $0.orientation == .vertical })
        let hasCenterY = dragState.activeGuides.contains(where: { $0.isCenterGuide && $0.orientation == .horizontal })
        if hasCenterX && hasCenterY {
            return "CENTER LOCKED  •  X:\(x)  Y:\(yFromTop)"
        } else if hasCenterX {
            return "CENTER X  •  X:\(x)  Y:\(yFromTop)"
        } else if hasCenterY {
            return "CENTER Y  •  X:\(x)  Y:\(yFromTop)"
        } else if !dragState.activeGuides.isEmpty {
            return "SNAP ALIGNED  •  X:\(x)  Y:\(yFromTop)"
        }
        return "X:\(x)  Y:\(yFromTop)  (16pt grid)"
    }

    // MARK: - Subtle 16pt Canva Grid Overlay

    private func canvaGridOverlay(
        canvasSize: CGSize,
        screenFrame: CGRect,
        scaleX: CGFloat,
        scaleY: CGFloat
    ) -> some View {
        // Draw crisp 32pt major / 16pt-aligned grid lines scaled cleanly to the canvas
        let stepPts: CGFloat = DesktopGridEngine.gridSize * 2.0
        let stepX = max(8, stepPts * scaleX)
        let stepY = max(8, stepPts * scaleY)

        return Canvas { context, size in
            var path = Path()
            var x: CGFloat = stepX
            while x < size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += stepX
            }
            var y: CGFloat = stepY
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += stepY
            }
            context.stroke(path, with: .color(Color.white.opacity(0.085)), lineWidth: 0.6)
        }
    }

    // MARK: - Glowing Canva-Style Alignment Guides & Center Crosshairs

    private func canvaAlignmentGuidesLayer(
        guides: [AlignmentGuideLine],
        screenFrame: CGRect,
        canvasSize: CGSize,
        scaleX: CGFloat,
        scaleY: CGFloat
    ) -> some View {
        let hasCenterX = guides.contains(where: { $0.isCenterGuide && $0.orientation == .vertical })
        let hasCenterY = guides.contains(where: { $0.isCenterGuide && $0.orientation == .horizontal })

        return ZStack {
            ForEach(guides) { line in
                let isCenter = line.isCenterGuide
                let strokeColor = isCenter
                    ? Color(red: 1.0, green: 0.30, blue: 0.72).opacity(0.96)   // Vivid Canva magenta center crosshair
                    : Color(red: 0.24, green: 0.85, blue: 1.0).opacity(0.94)   // Glowing electric cyan sibling/edge guide
                let glowColor = isCenter
                    ? Color(red: 1.0, green: 0.18, blue: 0.64).opacity(0.88)
                    : Color(red: 0.16, green: 0.72, blue: 1.0).opacity(0.82)
                let strokeStyle = isCenter
                    ? StrokeStyle(lineWidth: 1.6)
                    : StrokeStyle(lineWidth: 1.25, dash: [5, 3])

                if line.orientation == .vertical {
                    let x = (line.position - screenFrame.minX) * scaleX
                    let y0 = isCenter ? 0 : max(0, (screenFrame.maxY - line.end) * scaleY)
                    let y1 = isCenter ? canvasSize.height : min(canvasSize.height, (screenFrame.maxY - line.start) * scaleY)
                    Path { p in
                        p.move(to: CGPoint(x: x, y: y0))
                        p.addLine(to: CGPoint(x: x, y: y1))
                    }
                    .stroke(strokeColor, style: strokeStyle)
                    .shadow(color: glowColor, radius: isCenter ? 7 : 5)
                } else {
                    let y = (screenFrame.maxY - line.position) * scaleY
                    let x0 = isCenter ? 0 : max(0, (line.start - screenFrame.minX) * scaleX)
                    let x1 = isCenter ? canvasSize.width : min(canvasSize.width, (line.end - screenFrame.minX) * scaleX)
                    Path { p in
                        p.move(to: CGPoint(x: x0, y: y))
                        p.addLine(to: CGPoint(x: x1, y: y))
                    }
                    .stroke(strokeColor, style: strokeStyle)
                    .shadow(color: glowColor, radius: isCenter ? 7 : 5)
                }
            }

            // Glowing Center Crosshair Diamond at Exact Screen Midpoint
            if hasCenterX && hasCenterY {
                ZStack {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.25, blue: 0.68).opacity(0.32))
                        .frame(width: 22, height: 22)
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45))
                        .shadow(color: Color(red: 1.0, green: 0.20, blue: 0.68), radius: 8)
                }
                .position(x: canvasSize.width / 2.0, y: canvasSize.height / 2.0)
            }
        }
        .transition(.opacity)
    }

    // MARK: - Canvas Widget Tile

    private func canvasWidgetTile(
        title: String,
        subtitle: String,
        icon: String,
        accent: Color,
        size: CGSize,
        isSelected: Bool,
        isDragging: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack {
            shape
                .fill(.ultraThinMaterial)
                .overlay(shape.fill(Color.black.opacity(isDragging ? 0.42 : 0.32)))

            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: min(16, max(10, size.height * 0.28)), weight: .semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: min(11, max(8.5, size.height * 0.16)), weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                if size.height >= 40 {
                    Text(subtitle)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(
            shape.strokeBorder(
                isDragging
                    ? Color(red: 0.24, green: 0.85, blue: 1.0)
                    : (isSelected ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.white.opacity(0.30)),
                lineWidth: isDragging ? 2.5 : (isSelected ? 2.2 : 0.8)
            )
        )
        .scaleEffect(isDragging ? 1.02 : 1.0)
        .shadow(
            color: isDragging
                ? Color(red: 0.24, green: 0.85, blue: 1.0).opacity(0.45)
                : (isSelected ? Color.blue.opacity(0.42) : .black.opacity(0.28)),
            radius: isDragging ? 10 : (isSelected ? 8 : 4)
        )
        .animation(.spring(response: 0.20, dampingFraction: 0.82), value: isDragging)
    }
}

// MARK: - Built-In 7-Size Stock Widget Gallery Card

private struct StockWidgetGalleryCard: View {
    let kind: StockWidgetKind
    let currentSize: WidgetSize
    let isInstalled: Bool
    let isVisible: Bool
    let wallpaper: NSImage?
    @ObservedObject var mediaService: MediaControlService
    @ObservedObject var audioAnalyzer: AudioAnalyzerService
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var systemData: SystemDataService
    let aiService: AIService
    @ObservedObject var stateStore: WidgetLocalStateStore
    let onSelectSize: (WidgetSize) -> Void
    let onSpawnOrToggle: () -> Void

    var body: some View {
        let previewCardSize = currentSize.cardSize
        let fitScale = min(
            1.0,
            min(238.0 / max(1, previewCardSize.width), 132.0 / max(1, previewCardSize.height))
        )

        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                if let wallpaper {
                    Image(nsImage: wallpaper)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .overlay(Color.black.opacity(0.18))
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.16, blue: 0.30),
                            Color(red: 0.18, green: 0.11, blue: 0.28)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                StockWidgetRootView(
                    kind: kind,
                    gridSize: currentSize,
                    mediaService: mediaService,
                    audioAnalyzer: audioAnalyzer,
                    metrics: metrics,
                    weatherService: weatherService,
                    systemData: systemData,
                    stateStore: stateStore,
                    aiService: aiService,
                    showShadowPadding: false,
                    scaleFactor: fitScale
                )
                .allowsHitTesting(false)
            }
            .frame(height: 148)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.fromToken(kind.accentHex))
                        .frame(width: 24, height: 24)
                    Image(systemName: kind.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.name)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                    Text(kind.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 3) {
                ForEach(WidgetSize.allCases) { sz in
                    let active = sz == currentSize
                    Button {
                        onSelectSize(sz)
                    } label: {
                        Text(sz.gridLabel)
                            .font(.system(size: 9.5, weight: active ? .bold : .semibold).monospacedDigit())
                            .foregroundStyle(active ? Color.white : Color.secondary)
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(active ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.primary.opacity(0.07))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .help("Preview & use \(sz.menuLabel) bespoke layout for \(kind.name)")
                }
            }

            Button {
                onSpawnOrToggle()
            } label: {
                Text(isVisible ? "Hide on Desktop" : (isInstalled ? "Show on Desktop" : "Add to Desktop"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderedProminent)
            .tint(isVisible ? .secondary : Color(red: 0.04, green: 0.52, blue: 1.0))
            .controlSize(.small)
            .contentShape(Rectangle())
            .help(isVisible ? "Hide \(kind.name) from your desktop" : "Spawn \(kind.name) at \(currentSize.menuLabel) onto your desktop")
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }
}

// MARK: - Gallery Preview Card (Legacy Helper)

private struct WidgetGalleryCard: View {
    let template: CustomWidgetTemplates.Template
    let isInstalled: Bool
    let wallpaper: NSImage?
    @ObservedObject var mediaService: MediaControlService
    @ObservedObject var audioAnalyzer: AudioAnalyzerService
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var systemData: SystemDataService
    let aiService: AIService
    @ObservedObject var stateStore: WidgetLocalStateStore
    let onAdd: () -> Void
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Live miniature preview over subtle wallpaper/gradient
            ZStack {
                if let wallpaper {
                    Image(nsImage: wallpaper)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .overlay(Color.black.opacity(0.18))
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.16, blue: 0.30),
                            Color(red: 0.18, green: 0.11, blue: 0.28)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                if let def = template.decodedDefinition() {
                    let fitScale = min(
                        1.0,
                        min(230.0 / max(1, def.size.width), 130.0 / max(1, def.size.height))
                    )
                    CustomWidgetRendererView(
                        definition: def,
                        mediaService: mediaService,
                        audioAnalyzer: audioAnalyzer,
                        metrics: metrics,
                        weatherService: weatherService,
                        systemData: systemData,
                        stateStore: stateStore,
                        aiService: aiService,
                        showShadowPadding: false,
                        scaleFactor: fitScale
                    )
                    .allowsHitTesting(false)
                }
            }
            .frame(height: 148)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Info & Add to Desktop CTA
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.fromToken(template.accentHex))
                        .frame(width: 24, height: 24)
                    Image(systemName: template.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(template.name)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                    Text(template.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 6) {
                Button(isInstalled ? "Respawn" : "Add to Desktop") {
                    onAdd()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .frame(maxWidth: .infinity)

                Button("JSON") {
                    onEdit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }
}

// MARK: - Frosted Sidebar NSVisualEffectView

private struct VisualEffectSidebarBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - Monospaced Plain JSON Editor

private struct StudioPlainJSONEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)

        let tv = NSTextView()
        tv.delegate = context.coordinator
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.allowsUndo = true
        tv.usesFontPanel = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textColor = NSColor(white: 0.93, alpha: 1.0)
        tv.insertionPointColor = .white
        tv.backgroundColor = NSColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
        tv.textContainerInset = NSSize(width: 10, height: 10)
        tv.isHorizontallyResizable = true
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.string = text
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let tv = nsView.documentView as? NSTextView else { return }
        if tv.string != text {
            tv.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let parent: StudioPlainJSONEditor
        init(_ parent: StudioPlainJSONEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
        }
    }
}

// MARK: - Live Liquid Glass Theme Showcase (Inspired by samplepics)

private struct LiquidGlassThemeShowcaseCard: View {
    @ObservedObject var weatherService: WeatherService
    @ObservedObject private var glassTheme = GlassThemeStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Liquid Glass Appearance")
                        .font(.system(size: 16, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(glassTheme.mode.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    ForEach(GlassThemeStore.presetAccentHexes, id: \.hex) { preset in
                        let isCurrent = glassTheme.accentHex.uppercased() == preset.hex.uppercased()
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) {
                                glassTheme.accentHex = preset.hex
                            }
                        } label: {
                            Circle()
                                .fill(Color.fromHexString(preset.hex) ?? .purple)
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(isCurrent ? 0.98 : 0.28), lineWidth: isCurrent ? 2.2 : 0.75)
                                )
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .help(preset.name)
                    }
                }
            }

            // Vivid aurora backdrop with live Clear / Tinted / Dark Liquid Glass cards
            ZStack {
                auroraBackdrop

                HStack(spacing: 14) {
                    AnalogDigitalClockPreview()
                        .frame(maxWidth: .infinity)
                    LiveWeatherShowcasePreview(weatherService: weatherService)
                        .frame(maxWidth: .infinity)
                    DayProgressSunArcPreview()
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            }
            .frame(height: 152)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
            )

            // Corner radius slider + quick mode chips
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    modeChips
                    ScrollView(.horizontal, showsIndicators: false) { modeChips.padding(.vertical, 2) }
                }
                HStack(spacing: 12) {
                    Text("Tint strength")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Slider(value: $glassTheme.tintStrength, in: 0.0...1.0)
                        .frame(width: 150)
                        .tint(glassTheme.accentColor)
                        .help("Adjust tint intensity from 0% to 100% for Liquid Dark and Liquid Tinted glass modes")
                    Text("\(Int(glassTheme.tintStrength * 100))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .frame(width: 40, alignment: .trailing)
                }
                HStack(spacing: 12) {
                    Text("Glass blur")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Slider(value: $glassTheme.glassBlurAmount, in: 0...1)
                        .frame(width: 150)
                        .tint(glassTheme.accentColor)
                        .help("Blend from 0% crystal-clear optical glass to 100% frosted regular glass")
                    Text("\(Int(glassTheme.glassBlurAmount * 100))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .frame(width: 40, alignment: .trailing)
                }
                HStack(spacing: 12) {
                    Text("Corner radius")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Slider(value: $glassTheme.cornerRadius, in: 12...32, step: 1)
                        .frame(width: 150)
                        .tint(glassTheme.accentColor)
                        .help("Adjust corner roundness across all desktop widgets")
                    Text("\(Int(glassTheme.cornerRadius)) pt")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                )
        )
    }

    private var modeChips: some View {
        HStack(spacing: 8) {
            ForEach(GlassThemeMode.allCases) { mode in
                let isSelected = glassTheme.mode == mode
                Button {
                    withAnimation(.easeOut(duration: 0.22)) {
                        glassTheme.mode = mode
                    }
                } label: {
                    Label(mode.displayName, systemImage: mode.iconName)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .fixedSize()
                        .padding(.horizontal, 11)
                        .frame(minHeight: 28)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? glassTheme.accentColor : Color.primary.opacity(0.08))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .help("\(mode.displayName): \(mode.subtitle)")
            }
        }
    }

    private var auroraBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.16, blue: 0.42),
                    Color(red: 0.34, green: 0.24, blue: 0.68),
                    Color(red: 0.56, green: 0.36, blue: 0.78),
                    Color(red: 0.26, green: 0.28, blue: 0.62)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [glassTheme.accentColor.opacity(0.65), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 280
            )
            RadialGradient(
                colors: [Color(red: 0.20, green: 0.78, blue: 1.0).opacity(0.45), .clear],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 260
            )
            Path { path in
                path.move(to: CGPoint(x: -20, y: 125))
                path.addCurve(
                    to: CGPoint(x: 920, y: 20),
                    control1: CGPoint(x: 240, y: 40),
                    control2: CGPoint(x: 560, y: 140)
                )
                path.addLine(to: CGPoint(x: 920, y: 180))
                path.addLine(to: CGPoint(x: -20, y: 180))
                path.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.16), Color.pink.opacity(0.18), Color.blue.opacity(0.10)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
    }
}

private struct AnalogDigitalClockPreview: View {
    @ObservedObject private var glassTheme = GlassThemeStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let now = context.date
            let cal = Calendar.current
            let hour = Double(cal.component(.hour, from: now) % 12)
            let minute = Double(cal.component(.minute, from: now))
            let second = Double(cal.component(.second, from: now))
            let shape = RoundedRectangle(cornerRadius: CGFloat(glassTheme.cornerRadius), style: .continuous)

            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(glassTheme.adaptiveForegroundColor.opacity(0.06))
                        .overlay(Circle().strokeBorder(glassTheme.adaptiveForegroundColor.opacity(0.26), lineWidth: 0.8))

                    ForEach(0..<12, id: \.self) { idx in
                        Capsule()
                            .fill(glassTheme.adaptiveForegroundColor.opacity(idx % 3 == 0 ? 0.90 : 0.42))
                            .frame(width: idx % 3 == 0 ? 2 : 1.2, height: idx % 3 == 0 ? 6 : 4)
                            .offset(y: -29)
                            .rotationEffect(.degrees(Double(idx) * 30))
                    }

                    // Hour hand
                    Capsule()
                        .fill(glassTheme.adaptiveForegroundColor)
                        .frame(width: 2.6, height: 18)
                        .offset(y: -9)
                        .rotationEffect(.degrees((hour + minute / 60.0) * 30))

                    // Minute hand
                    Capsule()
                        .fill(glassTheme.accentColor)
                        .frame(width: 2.0, height: 24)
                        .offset(y: -12)
                        .rotationEffect(.degrees((minute + second / 60.0) * 6))

                    // Second hand
                    Capsule()
                        .fill(glassTheme.adaptiveForegroundColor.opacity(0.85))
                        .frame(width: 1.0, height: 26)
                        .offset(y: -11)
                        .rotationEffect(.degrees(second * 6))

                    Circle()
                        .fill(glassTheme.adaptiveForegroundColor)
                        .frame(width: 5, height: 5)
                }
                .frame(width: 72, height: 72)

                VStack(alignment: .leading, spacing: 2) {
                    Text(now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: 20, weight: .bold).monospacedDigit())
                        .foregroundStyle(glassTheme.primaryText)
                    Text(now, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(glassTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(height: 112)
            .background(UniversalGlassSurface(shape: shape))
            .clipShape(shape)
        }
    }
}

private struct LiveWeatherShowcasePreview: View {
    @ObservedObject var weatherService: WeatherService
    @ObservedObject private var glassTheme = GlassThemeStore.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(glassTheme.cornerRadius), style: .continuous)
        let snap = weatherService.snapshot
        let tempText = snap.isLoaded ? "\(Int(snap.temperature.rounded()))°" : "21°"
        let cityText = snap.isLoaded ? snap.city : "Sydney"
        let conditionText = snap.isLoaded ? snap.condition : "Partly Cloudy"
        let symbolText = snap.isLoaded ? snap.icon : "cloud.sun.fill"
        let rainHeights: [CGFloat] = [4, 7, 11, 14, 10, 6, 3, 2, 5]

        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tempText)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(glassTheme.primaryText)
                HStack(spacing: 4) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 9))
                    Text(cityText)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(glassTheme.secondaryText)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Image(systemName: symbolText)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 28))
                    .shadow(color: .white.opacity(0.28), radius: 6)
                Text(conditionText)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(glassTheme.secondaryText)
                    .lineLimit(1)
                HStack(alignment: .bottom, spacing: 2.5) {
                    ForEach(Array(rainHeights.enumerated()), id: \.offset) { _, h in
                        Capsule()
                            .fill(Color(red: 0.45, green: 0.80, blue: 1.0).opacity(0.85))
                            .frame(width: 2.5, height: h)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(height: 112)
        .background(UniversalGlassSurface(shape: shape))
        .clipShape(shape)
    }
}

private struct DayProgressSunArcPreview: View {
    @ObservedObject private var glassTheme = GlassThemeStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60.0)) { context in
            let cal = Calendar.current
            let hour = cal.component(.hour, from: context.date)
            let minute = cal.component(.minute, from: context.date)
            let totalMinutes = Double(hour * 60 + minute)
            let fraction = min(max(totalMinutes / 1440.0, 0.0), 1.0)
            let percent = Int((fraction * 100.0).rounded())
            let remaining = max(0, 1440 - Int(totalMinutes))
            let remH = remaining / 60
            let remM = remaining % 60
            let shape = RoundedRectangle(cornerRadius: CGFloat(glassTheme.cornerRadius), style: .continuous)

            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let start = CGPoint(x: 6, y: h - 4)
                    let end = CGPoint(x: w - 6, y: h - 4)
                    let ctrl = CGPoint(x: w * 0.5, y: -h * 0.55)
                    let t = CGFloat(fraction)
                    let inv = 1 - t
                    let sunX = inv * inv * start.x + 2 * inv * t * ctrl.x + t * t * end.x
                    let sunY = inv * inv * start.y + 2 * inv * t * ctrl.y + t * t * end.y

                    ZStack {
                        Path { path in
                            path.move(to: start)
                            path.addQuadCurve(to: end, control: ctrl)
                        }
                        .stroke(
                            glassTheme.adaptiveForegroundColor.opacity(0.32),
                            style: StrokeStyle(lineWidth: 1.5, dash: [3, 4])
                        )

                        Circle()
                            .fill(Color(red: 1.0, green: 0.86, blue: 0.25))
                            .frame(width: 12, height: 12)
                            .shadow(color: Color(red: 1.0, green: 0.82, blue: 0.15).opacity(0.95), radius: 8)
                            .position(x: sunX, y: sunY)
                    }
                }
                .frame(height: 52)

                HStack(alignment: .firstTextBaseline) {
                    Text("\(percent) %")
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .foregroundStyle(glassTheme.primaryText)
                    Spacer()
                    Text("\(remH) h \(remM) min left")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(glassTheme.secondaryText)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(height: 112)
            .background(UniversalGlassSurface(shape: shape))
            .clipShape(shape)
        }
    }
}

// MARK: - Bottom Developer About Card

private struct DeveloperAboutCard: View {
    private static let githubURL = URL(string: "https://github.com/Max-5210")!

    private static let profileImage: NSImage? = {
        let candidates: [(String, String)] = [
            ("profile", "jpg"),
            ("profile", "png"),
            ("profile", "jpeg")
        ]
        for (name, ext) in candidates {
            if let url = Bundle.main.url(forResource: name, withExtension: ext),
               let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }()

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let img = Self.profileImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.08))
                        Image(systemName: "person.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1.25)
            )
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("About")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                    Text("Max 5210")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)
                }

                Text("It would be highly appreciated to give me a star on github!")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)

            Button {
                NSWorkspace.shared.open(Self.githubURL)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.12))
                    Text("github.com/Max-5210")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                        )
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Open https://github.com/Max-5210 in your browser")
            .onHover { hovering in
                if hovering {
                    NSCursor.pointingHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            .onDisappear {
                NSCursor.arrow.set()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }
}
