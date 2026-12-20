import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Portable Configuration Bundle Schema (.widgetpane / .json)

struct WidgetPaneConfigBundle: Codable {
    var schemaVersion: Int = 2
    var appName: String = "WidgetPane"
    var exportedAt: Date = Date()
    var customWidgets: [ExportedCustomWidget]?
    var layout: ExportedLayout?
    var preferences: ExportedPreferences?

    struct ExportedCustomWidget: Codable {
        let id: String
        let name: String
        let rawJSON: String
    }

    struct ExportedStockWidgetLayout: Codable {
        let kindRaw: String
        let visible: Bool
        let locked: Bool
        let sizeRaw: String
        let originX: Double?
        let originY: Double?
    }

    struct ExportedCustomWidgetLayout: Codable {
        let id: String
        let visible: Bool
        let locked: Bool
        let originX: Double?
        let originY: Double?
    }

    struct ExportedLayout: Codable {
        let musicWidgetVisible: Bool
        let musicWidgetSize: String
        let musicWidgetLocked: Bool
        let musicWidgetOriginX: Double?
        let musicWidgetOriginY: Double?
        let stockWidgets: [ExportedStockWidgetLayout]
        let customWidgetLayouts: [ExportedCustomWidgetLayout]
    }

    struct ExportedPreferences: Codable {
        let glassMode: String
        let accentHex: String
        let cornerRadius: Double
        let tintStrength: Double
        let glassBlurAmount: Double
        let showVisualizer: Bool
        let visualizerSensitivity: String
        let visualizerBarCount: Int
        let smartLyricsFinderEnabled: Bool
        let weatherManualCity: String
        let weatherUseCelsius: Bool
        let gridSnapEnabled: Bool
        let canvasUseWallpaper: Bool
        let photoSourcePath: String
        let countdownTitle: String
        let countdownTargetTimestamp: Double
        let googleICSFeedURL: String
    }
}

// MARK: - Export & Import Service

@MainActor
enum ConfigBundleService {
    static let widgetPaneFileType = UTType(filenameExtension: "widgetpane") ?? .json

    static func buildBundle(
        includeCustomWidgetIDs: Set<String>?,
        includeLayout: Bool,
        includePreferences: Bool,
        settings: SettingsStore,
        systemData: SystemDataService,
        stockWidgetManager: StockWidgetManager,
        customWidgetManager: CustomWidgetManager,
        getMusicWidgetOrigin: () -> CGPoint?
    ) -> WidgetPaneConfigBundle {
        var exportedCustom: [WidgetPaneConfigBundle.ExportedCustomWidget]? = nil
        if let ids = includeCustomWidgetIDs, !ids.isEmpty {
            let list = customWidgetManager.userCustomDefinitions
                .filter { ids.contains($0.id) }
                .compactMap { def -> WidgetPaneConfigBundle.ExportedCustomWidget? in
                    guard let raw = customWidgetManager.rawJSONByID[def.id] else { return nil }
                    return WidgetPaneConfigBundle.ExportedCustomWidget(id: def.id, name: def.name, rawJSON: raw)
                }
            if !list.isEmpty { exportedCustom = list }
        }

        var exportedLayout: WidgetPaneConfigBundle.ExportedLayout? = nil
        if includeLayout {
            let musicOrigin = getMusicWidgetOrigin() ?? settings.savedOrigin
            let stockLayouts = stockWidgetManager.installedKinds.map { kind in
                let saved = stockWidgetManager.savedOrigin(kind)
                return WidgetPaneConfigBundle.ExportedStockWidgetLayout(
                    kindRaw: kind.rawValue,
                    visible: stockWidgetManager.isVisible(kind),
                    locked: stockWidgetManager.isLocked(kind),
                    sizeRaw: stockWidgetManager.size(for: kind).rawValue,
                    originX: saved.map { Double($0.x) },
                    originY: saved.map { Double($0.y) }
                )
            }
            let customLayouts = customWidgetManager.userCustomDefinitions.map { def in
                let saved = customWidgetManager.savedOrigin(def.id)
                return WidgetPaneConfigBundle.ExportedCustomWidgetLayout(
                    id: def.id,
                    visible: customWidgetManager.isVisible(def.id),
                    locked: customWidgetManager.isLocked(def.id),
                    originX: saved.map { Double($0.x) },
                    originY: saved.map { Double($0.y) }
                )
            }
            exportedLayout = WidgetPaneConfigBundle.ExportedLayout(
                musicWidgetVisible: settings.isMusicWidgetVisible,
                musicWidgetSize: settings.musicWidgetSize.rawValue,
                musicWidgetLocked: settings.isPositionLocked,
                musicWidgetOriginX: musicOrigin.map { Double($0.x) },
                musicWidgetOriginY: musicOrigin.map { Double($0.y) },
                stockWidgets: stockLayouts,
                customWidgetLayouts: customLayouts
            )
        }

        var exportedPrefs: WidgetPaneConfigBundle.ExportedPreferences? = nil
        if includePreferences {
            let theme = GlassThemeStore.shared
            exportedPrefs = WidgetPaneConfigBundle.ExportedPreferences(
                glassMode: theme.mode.rawValue,
                accentHex: theme.accentHex,
                cornerRadius: theme.cornerRadius,
                tintStrength: theme.tintStrength,
                glassBlurAmount: theme.glassBlurAmount,
                showVisualizer: settings.showVisualizer,
                visualizerSensitivity: settings.visualizerSensitivity.rawValue,
                visualizerBarCount: settings.visualizerBarCount.rawValue,
                smartLyricsFinderEnabled: settings.smartLyricsFinderEnabled,
                weatherManualCity: settings.weatherManualCity,
                weatherUseCelsius: settings.weatherUseCelsius,
                gridSnapEnabled: settings.gridSnapEnabled,
                canvasUseWallpaper: settings.canvasUseWallpaper,
                photoSourcePath: systemData.photoSourcePath,
                countdownTitle: systemData.countdownTitle,
                countdownTargetTimestamp: systemData.countdownTargetDate.timeIntervalSince1970,
                googleICSFeedURL: GoogleIntegrationService.shared.icsFeedURL
            )
        }

        return WidgetPaneConfigBundle(
            schemaVersion: 2,
            appName: "WidgetPane",
            exportedAt: Date(),
            customWidgets: exportedCustom,
            layout: exportedLayout,
            preferences: exportedPrefs
        )
    }

    @discardableResult
    static func saveBundleWithPanel(_ bundle: WidgetPaneConfigBundle) -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export WidgetPane Configuration"
        panel.prompt = "Export"
        panel.nameFieldStringValue = "WidgetPane-Config.widgetpane"
        panel.allowedContentTypes = [widgetPaneFileType, .json]
        panel.allowsOtherFileTypes = true
        panel.canCreateDirectories = true

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(bundle) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            DiagnosticsLogger.shared.log("CONFIG", "Exported configuration bundle to \(url.path)")
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return url
        } catch {
            DiagnosticsLogger.shared.log("CONFIG", "Export failed: \(error.localizedDescription)")
            return nil
        }
    }

    static func importWithOpenPanel(
        settings: SettingsStore,
        systemData: SystemDataService,
        stockWidgetManager: StockWidgetManager,
        customWidgetManager: CustomWidgetManager,
        onMoveMusicWidget: (CGPoint) -> Void
    ) -> String? {
        let panel = NSOpenPanel()
        panel.title = "Import WidgetPane Configuration"
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [widgetPaneFileType, .json]

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        guard let data = try? Data(contentsOf: url) else {
            return "Could not read selected configuration file."
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let bundle = try? decoder.decode(WidgetPaneConfigBundle.self, from: data) else {
            return "Invalid WidgetPane configuration file."
        }

        var parts: [String] = []

        // 1. Apply Preferences & Appearance
        if let prefs = bundle.preferences {
            let theme = GlassThemeStore.shared
            if let mode = GlassThemeMode(rawValue: prefs.glassMode) {
                theme.mode = mode
            }
            theme.accentHex = prefs.accentHex
            theme.cornerRadius = prefs.cornerRadius
            theme.tintStrength = prefs.tintStrength
            theme.glassBlurAmount = prefs.glassBlurAmount

            settings.showVisualizer = prefs.showVisualizer
            if let sens = VisualizerSensitivity(rawValue: prefs.visualizerSensitivity) {
                settings.visualizerSensitivity = sens
            }
            if let bars = VisualizerBarCount(rawValue: prefs.visualizerBarCount) {
                settings.visualizerBarCount = bars
            }
            settings.smartLyricsFinderEnabled = prefs.smartLyricsFinderEnabled
            settings.weatherManualCity = prefs.weatherManualCity
            settings.weatherUseCelsius = prefs.weatherUseCelsius
            settings.gridSnapEnabled = prefs.gridSnapEnabled
            settings.canvasUseWallpaper = prefs.canvasUseWallpaper
            settings.photoFolderPath = prefs.photoSourcePath
            systemData.photoSourcePath = prefs.photoSourcePath

            if !prefs.countdownTitle.isEmpty, prefs.countdownTargetTimestamp > 0 {
                systemData.setCountdown(
                    title: prefs.countdownTitle,
                    targetDate: Date(timeIntervalSince1970: prefs.countdownTargetTimestamp)
                )
            }
            if !prefs.googleICSFeedURL.isEmpty {
                GoogleIntegrationService.shared.icsFeedURL = prefs.googleICSFeedURL
                GoogleIntegrationService.shared.syncAll()
            }
            parts.append("preferences")
        }

        // 2. Import Custom Widgets
        if let customList = bundle.customWidgets, !customList.isEmpty {
            var importedCount = 0
            for item in customList {
                if (try? customWidgetManager.saveAndSpawn(jsonString: item.rawJSON, markAsUserCustom: true)) != nil {
                    importedCount += 1
                }
            }
            if importedCount > 0 {
                parts.append("\(importedCount) custom widget\(importedCount == 1 ? "" : "s")")
            }
        }

        // 3. Apply Positions & Active Layout
        if let layout = bundle.layout {
            settings.musicWidgetSize = WidgetSize.fromStored(layout.musicWidgetSize)
            settings.isPositionLocked = layout.musicWidgetLocked
            settings.isMusicWidgetVisible = layout.musicWidgetVisible
            if let mx = layout.musicWidgetOriginX, let my = layout.musicWidgetOriginY {
                let pt = CGPoint(x: mx, y: my)
                settings.saveOrigin(pt)
                onMoveMusicWidget(pt)
            }

            for st in layout.stockWidgets {
                guard let kind = StockWidgetKind(rawValue: st.kindRaw) else { continue }
                let sz = WidgetSize.fromStored(st.sizeRaw)
                stockWidgetManager.spawn(kind, size: sz)
                if let ox = st.originX, let oy = st.originY {
                    stockWidgetManager.setOriginFromCanvas(kind: kind, origin: CGPoint(x: ox, y: oy))
                }
                stockWidgetManager.setLocked(st.locked, for: kind)
                stockWidgetManager.setVisible(st.visible, for: kind)
            }

            for cl in layout.customWidgetLayouts {
                if let ox = cl.originX, let oy = cl.originY {
                    customWidgetManager.setOriginFromCanvas(id: cl.id, origin: CGPoint(x: ox, y: oy))
                }
                customWidgetManager.setLocked(cl.locked, for: cl.id)
                customWidgetManager.setVisible(cl.visible, for: cl.id)
            }
            parts.append("active layout")
        }

        DiagnosticsLogger.shared.log("CONFIG", "Imported bundle from \(url.lastPathComponent): \(parts.joined(separator: ", "))")
        if parts.isEmpty {
            return "Imported \(url.lastPathComponent) (no sections selected)."
        }
        return "Imported \(parts.joined(separator: ", ")) from \(url.lastPathComponent)"
    }
}

// MARK: - Export Configuration Modal Sheet

@MainActor
private final class ConfigExportSheetForm: ObservableObject {
    @Published var includeCustomWidgets: Bool = true
    @Published var selectedCustomWidgetIDs: Set<String> = []
    @Published var expandCustomWidgets: Bool = true
    @Published var includeLayout: Bool = true
    @Published var includePreferences: Bool = true
}

struct ConfigExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var settings: SettingsStore
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var stockWidgetManager: StockWidgetManager
    @ObservedObject var customWidgetManager: CustomWidgetManager
    let getMusicWidgetOrigin: () -> CGPoint?
    let onExportCompleted: (String) -> Void

    @StateObject private var form = ConfigExportSheetForm()

    private var userCustomWidgets: [CustomWidgetDefinition] {
        customWidgetManager.userCustomDefinitions
    }

    private var allCustomSelected: Bool {
        userCustomWidgets.isEmpty || form.selectedCustomWidgetIDs.count == userCustomWidgets.count
    }

    private var isSelectAllOn: Bool {
        form.includeLayout && form.includePreferences && form.includeCustomWidgets && allCustomSelected
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.blue.opacity(0.16))
                        .frame(width: 38, height: 38)
                    Image(systemName: "square.and.arrow.up.on.square.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.blue)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Export WidgetPane Configuration")
                        .font(.system(size: 16, weight: .bold))
                    Text("Choose which custom widgets, layout positions, and settings to bundle into a portable .widgetpane file.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            // Master Select All toggle
            Toggle(isOn: Binding(
                get: { isSelectAllOn },
                set: { newVal in
                    form.includeCustomWidgets = newVal
                    form.includeLayout = newVal
                    form.includePreferences = newVal
                    form.selectedCustomWidgetIDs = newVal ? Set(userCustomWidgets.map(\.id)) : []
                }
            )) {
                HStack {
                    Text("Select All")
                        .font(.system(size: 13.5, weight: .bold))
                    Spacer()
                    Text("Full Backup")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.checkbox)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            .help("Toggle all exportable sections at once")

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 12) {
                    // 1. Custom Widgets with expandable dropdown
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Toggle(isOn: $form.includeCustomWidgets) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Custom Widgets")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(userCustomWidgets.isEmpty
                                         ? "No saved custom JSON widgets yet"
                                         : "\(form.selectedCustomWidgetIDs.count) of \(userCustomWidgets.count) selected")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .disabled(userCustomWidgets.isEmpty)
                            .onChange(of: form.includeCustomWidgets) { _, enabled in
                                if enabled && form.selectedCustomWidgetIDs.isEmpty {
                                    form.selectedCustomWidgetIDs = Set(userCustomWidgets.map(\.id))
                                }
                            }

                            Spacer()

                            if !userCustomWidgets.isEmpty {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        form.expandCustomWidgets.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(form.expandCustomWidgets ? "Hide List" : "Pick Specific")
                                            .font(.system(size: 11, weight: .semibold))
                                        Image(systemName: form.expandCustomWidgets ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 10, weight: .bold))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("Expand or collapse individual custom widget checkboxes")
                            }
                        }

                        if form.expandCustomWidgets && !userCustomWidgets.isEmpty && form.includeCustomWidgets {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Button("Select All Widgets") {
                                        form.selectedCustomWidgetIDs = Set(userCustomWidgets.map(\.id))
                                    }
                                    .buttonStyle(.link)
                                    .font(.system(size: 11))
                                    Button("Clear Selection") {
                                        form.selectedCustomWidgetIDs.removeAll()
                                    }
                                    .buttonStyle(.link)
                                    .font(.system(size: 11))
                                }
                                .padding(.leading, 22)

                                ForEach(userCustomWidgets) { def in
                                    let checked = form.selectedCustomWidgetIDs.contains(def.id)
                                    Toggle(isOn: Binding(
                                        get: { checked },
                                        set: { on in
                                            if on {
                                                form.selectedCustomWidgetIDs.insert(def.id)
                                            } else {
                                                form.selectedCustomWidgetIDs.remove(def.id)
                                            }
                                        }
                                    )) {
                                        HStack {
                                            Text(def.name)
                                                .font(.system(size: 12, weight: .medium))
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(Int(def.size.width))×\(Int(def.size.height))")
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .toggleStyle(.checkbox)
                                    .padding(.leading, 22)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.04)))

                    // 2. Active Layout & Positions
                    Toggle(isOn: $form.includeLayout) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Preserve Current Widget Positions & Active Layout")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Saves active stock widgets (\(stockWidgetManager.installedKinds.count)), Music Lyrics, 7-size selections, desktop coordinates, visibility, and lock states.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.04)))

                    // 3. Preferences & Appearance
                    Toggle(isOn: $form.includePreferences) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Preserve Current Preferences & Appearance Settings")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Saves Liquid Glass mode, accent color, tint & blur sliders, corner radius, weather city, photo folder, countdown event, and Google .ics feed.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.04)))
                }
            }
            .frame(maxHeight: 280)

            Divider()

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    let customIDs: Set<String>? = form.includeCustomWidgets ? form.selectedCustomWidgetIDs : nil
                    let bundle = ConfigBundleService.buildBundle(
                        includeCustomWidgetIDs: customIDs,
                        includeLayout: form.includeLayout,
                        includePreferences: form.includePreferences,
                        settings: settings,
                        systemData: systemData,
                        stockWidgetManager: stockWidgetManager,
                        customWidgetManager: customWidgetManager,
                        getMusicWidgetOrigin: getMusicWidgetOrigin
                    )
                    if let url = ConfigBundleService.saveBundleWithPanel(bundle) {
                        onExportCompleted("Exported \(url.lastPathComponent)")
                        dismiss()
                    }
                } label: {
                    Label("Export Config…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!form.includeLayout && !form.includePreferences && (!form.includeCustomWidgets || form.selectedCustomWidgetIDs.isEmpty))
                .keyboardShortcut(.defaultAction)
                .help("Save selected items into a portable .widgetpane configuration file")
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            form.selectedCustomWidgetIDs = Set(userCustomWidgets.map(\.id))
            if userCustomWidgets.isEmpty {
                form.includeCustomWidgets = false
            }
        }
    }
}

// MARK: - Native Photo Frame Picker Control

struct PhotoFramePickerSection: View {
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var settings: SettingsStore
    var compact: Bool = false

    private var displayPath: String {
        let p = systemData.photoSourcePath
        return p.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .foregroundStyle(.pink)
                Text("Photo Frame Source")
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
                Spacer()
                Button {
                    if let chosen = systemData.choosePhotoSourceWithPanel() {
                        settings.photoFolderPath = chosen
                    }
                } label: {
                    Label("Choose Folder / Image…", systemImage: "folder.badge.plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Browse Finder to pick a photo folder or single image for the Photo Frame widget")
            }

            HStack(spacing: 8) {
                Text(displayPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Next Photo") {
                    systemData.cycleNextPhoto()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Cycle to the next photo in the selected folder")
            }
        }
        .padding(compact ? 10 : 12)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.045)))
    }
}

// MARK: - Dedicated In-App Countdown Customizer

struct CountdownCustomizerSection: View {
    @ObservedObject var systemData: SystemDataService
    var compact: Bool = false

    private var titleBinding: Binding<String> {
        Binding(
            get: { systemData.countdownTitle },
            set: { systemData.setCountdown(title: $0, targetDate: systemData.countdownTargetDate) }
        )
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { systemData.countdownTargetDate },
            set: { systemData.setCountdown(title: systemData.countdownTitle, targetDate: $0) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Countdown Event Customizer", systemImage: "calendar.badge.clock")
                    .font(.system(size: compact ? 12 : 13.5, weight: .bold))
                    .foregroundStyle(.pink)
                Spacer()
                let daysLeft = max(0, Int(systemData.countdownTargetDate.timeIntervalSinceNow / 86400))
                Text("\(daysLeft)d left")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.pink.opacity(0.18)))
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField("Event title (e.g. Vacation, Christmas, Exam)", text: titleBinding)
                    .textFieldStyle(.roundedBorder)

                DatePicker(
                    "Target Date",
                    selection: dateBinding,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.compact)
                .font(.system(size: 12))
            }

            // Quick presets
            HStack(spacing: 6) {
                presetChip("Christmas") {
                    let cal = Calendar.current
                    let now = Date()
                    var yr = cal.component(.year, from: now)
                    var d = cal.date(from: DateComponents(year: yr, month: 12, day: 25)) ?? now
                    if d < now {
                        yr += 1
                        d = cal.date(from: DateComponents(year: yr, month: 12, day: 25)) ?? now
                    }
                    systemData.setCountdown(title: "Christmas", targetDate: d)
                }
                presetChip("New Year") {
                    let cal = Calendar.current
                    let yr = cal.component(.year, from: Date()) + 1
                    let d = cal.date(from: DateComponents(year: yr, month: 1, day: 1)) ?? Date().addingTimeInterval(30 * 86400)
                    systemData.setCountdown(title: "New Year \(yr)", targetDate: d)
                }
                presetChip("Vacation") {
                    systemData.setCountdown(title: "Vacation", targetDate: Date().addingTimeInterval(45 * 86400))
                }
                presetChip("Exam") {
                    systemData.setCountdown(title: "Exam Day", targetDate: Date().addingTimeInterval(14 * 86400))
                }
            }

            // Pick directly from Connected Calendar (Apple / Google / ICS)
            if !systemData.upcomingEvents.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Or pick an upcoming Calendar event:")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Menu {
                        ForEach(systemData.upcomingEvents.prefix(12)) { ev in
                            Button("\(ev.title) — \(ev.formattedTime) (\(ev.source))") {
                                systemData.setCountdown(title: ev.title, targetDate: ev.startDate)
                            }
                        }
                    } label: {
                        Label("Pick from Connected Calendar (\(systemData.upcomingEvents.count))", systemImage: "calendar")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .controlSize(.small)
                    .help("Select any upcoming event from Google Calendar or Apple Calendar as your live Countdown target")
                }
            }
        }
        .padding(compact ? 10 : 12)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.045)))
    }

    private func presetChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Set Countdown to \(label)")
    }
}

// MARK: - Google Account Integration Settings Section

struct GoogleAccountSettingsSection: View {
    @ObservedObject private var google = GoogleIntegrationService.shared
    let onStatusToast: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.blue.opacity(0.18))
                            .frame(width: 28, height: 28)
                        Image(systemName: "g.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.blue)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Google Account Integration (Tasks & Calendar)")
                            .font(.system(size: 15, weight: .bold))
                        Text(google.isSignedIn
                             ? "Connected as \(google.accountEmail) • Tokens stored securely in macOS Keychain"
                             : "Sync Google Tasks into To-Do and Google Calendar events into Calendar & Countdown")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if google.isSignedIn {
                    HStack(spacing: 8) {
                        Button {
                            google.syncAll()
                            onStatusToast("Syncing Google Tasks & Calendar…")
                        } label: {
                            Label("Sync Now", systemImage: "arrow.clockwise")
                        }
                        .controlSize(.small)
                        .help("Refresh Google Tasks and Google Calendar events now")

                        Button("Sign Out", role: .destructive) {
                            google.signOut()
                            onStatusToast("Signed out of Google Account")
                        }
                        .controlSize(.small)
                        .help("Disconnect Google Account and clear Keychain tokens")
                    }
                }
            }

            // OAuth2 PKCE Loopback Flow
            VStack(alignment: .leading, spacing: 8) {
                Text("Option 1 — Google OAuth2 (Google Tasks + Google Calendar)")
                    .font(.system(size: 12, weight: .semibold))

                HStack(spacing: 10) {
                    TextField("Google OAuth Client ID (Desktop App)", text: $google.clientID)
                        .textFieldStyle(.roundedBorder)
                    SecureField("Client Secret (optional)", text: $google.clientSecret)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 190)

                    if google.isAuthenticating {
                        Button("Cancel") {
                            google.cancelSignIn()
                        }
                        .controlSize(.small)
                    } else {
                        Button {
                            google.beginGoogleSignIn()
                        } label: {
                            Label(google.isSignedIn ? "Reconnect Google" : "Connect Google Account", systemImage: "person.badge.key.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Sign in via local loopback OAuth2 PKCE and store tokens in macOS Keychain")
                    }
                }
                Text("Uses a lightweight 127.0.0.1 loopback OAuth2 PKCE redirect with Keychain storage (create a Desktop OAuth client in Google Cloud Console with Tasks & Calendar APIs enabled).")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.04)))

            // Zero-Setup .ics Feed Alternative
            VStack(alignment: .leading, spacing: 8) {
                Text("Option 2 — Instant Zero-Setup Google Calendar Private .ics Feed")
                    .font(.system(size: 12, weight: .semibold))

                HStack(spacing: 8) {
                    TextField("Paste Google Calendar private .ics URL (https://calendar.google.com/calendar/ical/...)", text: $google.icsFeedURL)
                        .textFieldStyle(.roundedBorder)

                    Button("Sync .ics URL") {
                        Task {
                            await google.refreshICSFeed()
                            onStatusToast(google.statusMessage)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(google.icsFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Fetch upcoming events from your Google Calendar private iCal URL")

                    Button("Import .ics File…") {
                        let panel = NSOpenPanel()
                        panel.title = "Import Calendar (.ics)"
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .data]
                        NSApp.activate(ignoringOtherApps: true)
                        if panel.runModal() == .OK, let url = panel.url {
                            let count = google.importICSFile(from: url)
                            onStatusToast("Imported \(count) upcoming events")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Import a local .ics calendar file from Finder")

                    if !google.icsCalendarEvents.isEmpty || !google.icsFeedURL.isEmpty {
                        Button("Clear") {
                            google.clearICSFeed()
                            onStatusToast("Cleared .ics feed")
                        }
                        .controlSize(.small)
                    }
                }
                Text("Find this in Google Calendar → Settings → Integrate calendar → \"Secret address in iCal format\". Synced events automatically appear in Up Next Calendar and the Countdown event picker.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.04)))

            if !google.statusMessage.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: google.isSignedIn || !google.icsCalendarEvents.isEmpty ? "checkmark.circle.fill" : "info.circle.fill")
                        .foregroundStyle(google.isSignedIn || !google.icsCalendarEvents.isEmpty ? .green : .blue)
                    Text(google.statusMessage)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
