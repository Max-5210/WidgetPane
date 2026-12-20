import Foundation
import AppKit
import Combine
import CoreWLAN
import IOBluetooth
import EventKit
import IOKit
import Network
import UniformTypeIdentifiers

struct FrequentAppInfo: Identifiable, Equatable {
    let id: String // bundleId
    let name: String
    let bundleId: String
    let icon: NSImage?
}

struct NewsHeadline: Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let source: String
    let url: String
}

struct BluetoothDeviceStatus: Identifiable, Equatable {
    let id: String
    let name: String
    let batteryPercent: Int?
    let icon: String
}

struct AppUsageEntry: Identifiable, Equatable {
    let id: String // bundleId
    let name: String
    let seconds: Int
    let icon: NSImage?
}

struct ClipboardHistoryItem: Identifiable, Equatable {
    let id: UUID
    let text: String
    let copiedAt: Date
}

struct MarketQuote: Identifiable, Equatable, Sendable {
    let id: String
    let symbol: String
    let name: String
    let price: Double
    let changePercent: Double
    let history: [Double]
}

struct HabitItem: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var icon: String
    var completedToday: Bool
    var streakDays: Int
}

struct DailyQuoteWord: Equatable {
    let quote: String
    let author: String
    let word: String
    let phonetic: String
    let partOfSpeech: String
    let definition: String
}

@MainActor
final class SystemDataService: ObservableObject {
    @Published private(set) var wifiEnabled: Bool = true
    @Published private(set) var wifiSSID: String = ""
    @Published private(set) var isNetworkConnected: Bool = true
    @Published private(set) var isUsingWiFiInterface: Bool = true
    @Published private(set) var wifiRSSI: Int = 0
    @Published private(set) var wifiNoise: Int = 0
    @Published private(set) var wifiTransmitRate: Double = 0
    @Published private(set) var publicIP: String = "Fetching…"
    @Published private(set) var pingLatencyMs: Double? = nil
    @Published private(set) var pingHistory: [Double] = []

    /// Accurate online label that never falsely reports "Offline" when macOS redacts CWWiFiClient.ssid().
    var wifiDisplayName: String {
        let trimmed = wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed.lowercased() != "<redacted>" {
            return trimmed
        }
        if isNetworkConnected || pingLatencyMs != nil || wifiRSSI != 0 || wifiTransmitRate > 0 {
            return isUsingWiFiInterface || wifiEnabled ? "Connected" : "Ethernet"
        }
        return "Offline"
    }

    @Published private(set) var bluetoothEnabled: Bool = true
    @Published private(set) var connectedBluetoothDevices: [BluetoothDeviceStatus] = []

    @Published private(set) var frequentApps: [FrequentAppInfo] = []
    @Published private(set) var upcomingEvents: [SyncedCalendarEvent] = []
    @Published private(set) var nextEventTitle: String = "No Upcoming Events"
    @Published private(set) var nextEventTime: String = "All clear today"
    @Published private(set) var nextEventLocation: String = ""
    @Published var photoSourcePath: String = UserDefaults.standard.string(forKey: "photos.defaultFolder") ?? "~/Pictures" {
        didSet {
            UserDefaults.standard.set(photoSourcePath, forKey: "photos.defaultFolder")
            photoCache.removeAll()
            currentPhotoByFolder.removeAll()
            photoCycleSeed &+= 1
        }
    }
    @Published private(set) var photoCycleSeed: Int = 0
    @Published private(set) var lastActionNotice: String?

    // Live RSS News Headlines
    @Published private(set) var newsHeadlines: [NewsHeadline] = []
    @Published private(set) var isRefreshingNews: Bool = false

    // Live Pomodoro Focus Timer
    @Published private(set) var pomodoroRunning: Bool = false
    @Published private(set) var pomodoroIsBreak: Bool = false
    @Published private(set) var pomodoroRemainingSeconds: Int = 25 * 60
    @Published private(set) var pomodoroSessionsCompleted: Int = 0

    // Screen Time & App Usage Tracker
    @Published private(set) var appUsageToday: [AppUsageEntry] = []
    @Published private(set) var totalScreenTimeSeconds: Int = 0

    // Clipboard History
    @Published private(set) var clipboardHistory: [ClipboardHistoryItem] = []

    // World Markets & Crypto Ticker
    @Published private(set) var marketQuotes: [MarketQuote] = [
        MarketQuote(id: "BTC", symbol: "BTC", name: "Bitcoin", price: 96420, changePercent: 2.1, history: [94200, 94850, 95100, 95600, 96050, 96420]),
        MarketQuote(id: "ETH", symbol: "ETH", name: "Ethereum", price: 3420, changePercent: 1.4, history: [3350, 3365, 3390, 3380, 3405, 3420]),
        MarketQuote(id: "SOL", symbol: "SOL", name: "Solana", price: 214, changePercent: 3.2, history: [204, 206, 209, 211, 212, 214]),
        MarketQuote(id: "SPY", symbol: "S&P", name: "S&P 500", price: 5980, changePercent: 0.6, history: [5940, 5952, 5960, 5955, 5972, 5980])
    ]
    @Published private(set) var isRefreshingMarkets: Bool = false

    // Habit & Daily Streak Tracker
    @Published var habits: [HabitItem] = []

    // Event Countdown
    @Published var countdownTitle: String = "New Year"
    @Published var countdownTargetDate: Date = {
        let cal = Calendar.current
        let yr = cal.component(.year, from: Date())
        return cal.date(from: DateComponents(year: yr + 1, month: 1, day: 1)) ?? Date().addingTimeInterval(30 * 86400)
    }()

    // Quote & Word of the Day
    @Published private(set) var quoteIndex: Int = 0

    // Breathing / Wind-Down Guide
    @Published private(set) var breathingRunning: Bool = false
    @Published private(set) var breathingPhaseIndex: Int = 0 // 0 Inhale, 1 Hold, 2 Exhale, 3 Rest
    @Published private(set) var breathingSecondsInPhase: Int = 0
    @Published private(set) var breathingCyclesCompleted: Int = 0
    @Published var bedtimeHour: Int = 23

    private let eventStore = EKEventStore()
    private var iconCache: [String: NSImage] = [:]
    private var appHistory: [String] = [] // most-recent bundle IDs
    private var appUsageSecondsByBundle: [String: Int] = [:]
    private var usageDateKey: String = ""
    private var lastPasteboardChangeCount: Int = -1
    private var photoCache: [String: [URL]] = [:]
    private var currentPhotoByFolder: [String: URL] = [:]
    private var refreshTimer: Timer?
    private var newsTimer: Timer?
    private var marketsTimer: Timer?
    private var pomodoroTimer: Timer?
    private var breathingTimer: Timer?
    private var workspaceObserver: NSObjectProtocol?
    private var pathMonitor: NWPathMonitor?
    private var lastSSIDFallbackEpoch: TimeInterval = 0
    private var wifiDeviceName: String = "en0"
    private let bgQueue = DispatchQueue(label: "com.widgetpane.systemdata", qos: .utility)

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE h:mm a"
        return f
    }()

    private static let fallbackBundleIDs = [
        "com.apple.Safari",
        "com.apple.finder",
        "com.apple.Terminal",
        "com.apple.Music",
        "com.apple.dt.Xcode",
        "com.apple.mail",
        "com.apple.Notes",
        "com.apple.iCal",
        "com.apple.systempreferences"
    ]

    init() {
        detectWiFiDevice()
        loadPersistedHabits()
        loadPersistedCountdown()
        loadPersistedScreenTime()
        quoteIndex = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        GoogleIntegrationService.shared.onCalendarEventsUpdated = { [weak self] in
            self?.refreshNextCalendarEvent()
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleId = app.bundleIdentifier,
                  app.activationPolicy == .regular else { return }
            Task { @MainActor [weak self] in
                self?.recordActiveApp(bundleId)
            }
        }
    }

    deinit {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    func start() {
        startNetworkPathMonitor()
        refreshAll()
        refreshNews()
        refreshMarkets()
        refreshPublicIPAndPing()
        if refreshTimer == nil {
            let t = Timer(timeInterval: 4.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshHardwareAndApps()
                    self?.sampleClipboardHistory()
                    self?.tickScreenTime(deltaSeconds: 4)
                }
            }
            t.tolerance = 0.8
            RunLoop.main.add(t, forMode: .common)
            refreshTimer = t
        }
        if newsTimer == nil {
            let nt = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshNews()
                    self?.refreshPublicIPAndPing()
                }
            }
            nt.tolerance = 30
            RunLoop.main.add(nt, forMode: .common)
            newsTimer = nt
        }
        if marketsTimer == nil {
            let mt = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshMarkets()
                }
            }
            mt.tolerance = 15
            RunLoop.main.add(mt, forMode: .common)
            marketsTimer = mt
        }
    }

    func stop() {
        pathMonitor?.cancel()
        pathMonitor = nil
        refreshTimer?.invalidate()
        refreshTimer = nil
        newsTimer?.invalidate()
        newsTimer = nil
        marketsTimer?.invalidate()
        marketsTimer = nil
        pomodoroTimer?.invalidate()
        pomodoroTimer = nil
        breathingTimer?.invalidate()
        breathingTimer = nil
    }

    func refreshAll() {
        refreshHardwareAndApps()
        refreshNextCalendarEvent()
        sampleClipboardHistory()
    }

    private func startNetworkPathMonitor() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            let isWiFi = path.usesInterfaceType(.wifi)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isNetworkConnected = satisfied
                self.isUsingWiFiInterface = isWiFi
            }
        }
        monitor.start(queue: bgQueue)
        pathMonitor = monitor
    }

    func refreshHardwareAndApps() {
        // Wi-Fi via CoreWLAN (instant, non-blocking)
        if let iface = CWWiFiClient.shared().interface() {
            wifiEnabled = iface.powerOn()
            let coreSSID = iface.ssid() ?? ""
            if !coreSSID.isEmpty && coreSSID.lowercased() != "<redacted>" {
                wifiSSID = coreSSID
            } else if wifiEnabled {
                resolveSSIDFallbackIfNeeded()
            } else {
                wifiSSID = ""
            }
            wifiRSSI = iface.rssiValue()
            wifiNoise = iface.noiseMeasurement()
            wifiTransmitRate = iface.transmitRate()
        }

        // Bluetooth via IOBluetoothHostController + Connected Devices & HID Battery Levels
        if let host = IOBluetoothHostController.default() {
            bluetoothEnabled = (host.powerState == kBluetoothHCIPowerStateON)
        }
        refreshConnectedBluetoothDevices()

        rebuildFrequentApps()
    }

    private func resolveSSIDFallbackIfNeeded() {
        let now = Date().timeIntervalSince1970
        guard now - lastSSIDFallbackEpoch > 20 else { return }
        lastSSIDFallbackEpoch = now
        let dev = wifiDeviceName

        bgQueue.async { [weak self] in
            var resolved: String = ""
            // 1. Try ipconfig getsummary (often exposes SSID cleanly on macOS)
            let p1 = Process()
            p1.executableURL = URL(fileURLWithPath: "/usr/sbin/ipconfig")
            p1.arguments = ["getsummary", dev]
            let pipe1 = Pipe()
            p1.standardOutput = pipe1
            p1.standardError = FileHandle.nullDevice
            if (try? p1.run()) != nil {
                p1.waitUntilExit()
                let out = String(data: pipe1.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                for line in out.components(separatedBy: .newlines) {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("SSID : ") {
                        let candidate = String(t.dropFirst("SSID : ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !candidate.isEmpty && candidate.lowercased() != "<redacted>" {
                            resolved = candidate
                            break
                        }
                    }
                }
            }
            // 2. Fallback: networksetup -getairportnetwork
            if resolved.isEmpty {
                let p2 = Process()
                p2.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
                p2.arguments = ["-getairportnetwork", dev]
                let pipe2 = Pipe()
                p2.standardOutput = pipe2
                p2.standardError = FileHandle.nullDevice
                if (try? p2.run()) != nil {
                    p2.waitUntilExit()
                    let out = String(data: pipe2.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    if let range = out.range(of: "Current Wi-Fi Network: ") {
                        let candidate = String(out[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !candidate.isEmpty && candidate.lowercased() != "<redacted>" && !candidate.contains("not associated") {
                            resolved = candidate
                        }
                    }
                }
            }
            let finalSSID = resolved
            Task { @MainActor [weak self] in
                guard let self, !finalSSID.isEmpty else { return }
                self.wifiSSID = finalSSID
            }
        }
    }

    // MARK: - Wi-Fi & Bluetooth Toggles

    func toggleWiFi() {
        let targetOn = !wifiEnabled
        wifiEnabled = targetOn // optimistic update
        let dev = wifiDeviceName

        bgQueue.async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
            proc.arguments = ["-setairportpower", dev, targetOn ? "on" : "off"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            var ok = false
            do {
                try proc.run()
                proc.waitUntilExit()
                ok = (proc.terminationStatus == 0)
            } catch {
                ok = false
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                if !ok {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") {
                        NSWorkspace.shared.open(url)
                    }
                    self.flashNotice("Opened Wi-Fi Settings")
                } else {
                    self.flashNotice(targetOn ? "Wi-Fi Turned On" : "Wi-Fi Turned Off")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.refreshHardwareAndApps()
                }
            }
        }
    }

    func toggleBluetooth() {
        let targetOn = !bluetoothEnabled
        let blueutilPath = ["/opt/homebrew/bin/blueutil", "/usr/local/bin/blueutil"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }

        guard let blueutilPath else {
            // Documented macOS fallback when blueutil CLI isn't installed
            if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                NSWorkspace.shared.open(url)
            }
            flashNotice("Opened Bluetooth Settings (install blueutil for 1-click toggle)")
            return
        }

        bluetoothEnabled = targetOn // optimistic
        bgQueue.async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: blueutilPath)
            proc.arguments = ["-p", targetOn ? "1" : "0"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            var ok = false
            do {
                try proc.run()
                proc.waitUntilExit()
                ok = (proc.terminationStatus == 0)
            } catch {
                ok = false
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                if ok {
                    self.flashNotice(targetOn ? "Bluetooth Turned On" : "Bluetooth Turned Off")
                } else if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                    NSWorkspace.shared.open(url)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.refreshHardwareAndApps()
                }
            }
        }
    }

    private func detectWiFiDevice() {
        bgQueue.async { [weak self] in
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
            proc.arguments = ["-listallhardwareports"]
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            guard (try? proc.run()) != nil else { return }
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let text = String(data: data, encoding: .utf8) else { return }
            let lines = text.components(separatedBy: .newlines)
            var sawWiFi = false
            for line in lines {
                if line.lowercased().contains("hardware port: wi-fi") || line.lowercased().contains("airport") {
                    sawWiFi = true
                } else if sawWiFi && line.lowercased().hasPrefix("device:") {
                    let dev = line.replacingOccurrences(of: "Device:", with: "").trimmingCharacters(in: .whitespaces)
                    if !dev.isEmpty {
                        Task { @MainActor [weak self] in
                            self?.wifiDeviceName = dev
                        }
                    }
                    break
                }
            }
        }
    }

    // MARK: - Frequent & Running Apps

    private func recordActiveApp(_ bundleId: String) {
        if bundleId == Bundle.main.bundleIdentifier { return }
        appHistory.removeAll { $0 == bundleId }
        appHistory.insert(bundleId, at: 0)
        if appHistory.count > 12 {
            appHistory = Array(appHistory.prefix(12))
        }
        rebuildFrequentApps()
    }

    private func rebuildFrequentApps() {
        var orderedBundleIDs: [String] = []
        var seen = Set<String>()
        let selfID = Bundle.main.bundleIdentifier ?? "com.widgetpane.app"

        func add(_ id: String?) {
            guard let id, !id.isEmpty, id != selfID, !seen.contains(id) else { return }
            guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil else { return }
            seen.insert(id)
            orderedBundleIDs.append(id)
        }

        // 1. Most recently used apps
        for id in appHistory { add(id) }
        // 2. Currently running regular apps
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            add(app.bundleIdentifier)
        }
        // 3. Installed system defaults to always fill up to 6 slots cleanly
        for id in Self.fallbackBundleIDs {
            if orderedBundleIDs.count >= 6 { break }
            add(id)
        }

        let built: [FrequentAppInfo] = orderedBundleIDs.prefix(6).compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            return FrequentAppInfo(
                id: id,
                name: name,
                bundleId: id,
                icon: cachedIcon(for: id, url: url)
            )
        }
        if built.map(\.bundleId) != frequentApps.map(\.bundleId) {
            frequentApps = built
        }
    }

    private func cachedIcon(for bundleId: String, url: URL) -> NSImage {
        if let cached = iconCache[bundleId] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[bundleId] = icon
        return icon
    }

    func frequentApp(at oneBasedIndex: Int) -> FrequentAppInfo? {
        let idx = oneBasedIndex - 1
        guard frequentApps.indices.contains(idx) else { return nil }
        return frequentApps[idx]
    }

    // MARK: - Calendar / EventKit

    func requestCalendarAccess(completion: (() -> Void)? = nil) {
        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToEvents { [weak self] granted, _ in
                Task { @MainActor [weak self] in
                    if granted {
                        self?.refreshNextCalendarEvent()
                    }
                    completion?()
                }
            }
        } else {
            eventStore.requestAccess(to: .event) { [weak self] granted, _ in
                Task { @MainActor [weak self] in
                    if granted {
                        self?.refreshNextCalendarEvent()
                    }
                    completion?()
                }
            }
        }
    }

    func refreshNextCalendarEvent() {
        var combined: [SyncedCalendarEvent] = []

        // 1. Google Calendar API & ICS synced events
        let google = GoogleIntegrationService.shared
        combined.append(contentsOf: google.googleCalendarEvents)
        combined.append(contentsOf: google.icsCalendarEvents)

        // 2. macOS Apple EventKit Calendar events (fallback / merged)
        let hasAccess: Bool
        if #available(macOS 14.0, *) {
            hasAccess = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        } else {
            hasAccess = EKEventStore.authorizationStatus(for: .event) == .authorized
        }

        if hasAccess {
            let now = Date()
            let end = now.addingTimeInterval(90 * 24 * 3600)
            let pred = eventStore.predicateForEvents(withStart: now, end: end, calendars: nil)
            let appleEvents = eventStore.events(matching: pred)
                .filter { !$0.isAllDay || $0.endDate > now }
                .sorted { $0.startDate < $1.startDate }
                .prefix(25)
                .map { ev in
                    SyncedCalendarEvent(
                        id: "apple-\(ev.eventIdentifier ?? UUID().uuidString)-\(Int(ev.startDate.timeIntervalSince1970))",
                        title: ev.title ?? "Untitled Event",
                        startDate: ev.startDate,
                        endDate: ev.endDate,
                        isAllDay: ev.isAllDay,
                        location: ev.location ?? "",
                        source: "Apple"
                    )
                }
            combined.append(contentsOf: appleEvents)
        }

        // Deduplicate by title + startDate minute and sort chronologically
        let now = Date().addingTimeInterval(-3600)
        var seen = Set<String>()
        let sorted = combined
            .filter { ($0.endDate ?? $0.startDate.addingTimeInterval($0.isAllDay ? 86400 : 3600)) >= now }
            .sorted { $0.startDate < $1.startDate }
            .filter { ev in
                let key = "\(ev.title.lowercased())|\(Int(ev.startDate.timeIntervalSince1970 / 60))"
                return seen.insert(key).inserted
            }

        self.upcomingEvents = Array(sorted.prefix(30))

        if let next = sorted.first {
            nextEventTitle = next.title
            nextEventTime = next.formattedTime
            nextEventLocation = next.location
        } else if !hasAccess && !google.isSignedIn && google.icsFeedURL.isEmpty {
            nextEventTitle = "Connect Calendar"
            nextEventTime = "Apple Calendar or Google"
            nextEventLocation = ""
        } else {
            nextEventTitle = "No Upcoming Events"
            nextEventTime = "Clear schedule"
            nextEventLocation = ""
        }
    }

    // MARK: - Local Photo Folder / Image Picker Slideshow

    @discardableResult
    func choosePhotoSourceWithPanel() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose Photo Folder or Image"
        panel.prompt = "Select"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .folder]
        let expanded = (photoSourcePath as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir) {
            panel.directoryURL = isDir.boolValue
                ? URL(fileURLWithPath: expanded, isDirectory: true)
                : URL(fileURLWithPath: expanded).deletingLastPathComponent()
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let chosen = url.path
        photoSourcePath = chosen
        return chosen
    }

    func cycleNextPhoto() {
        photoCycleSeed &+= 1
        currentPhotoByFolder.removeAll()
    }

    func randomPhotoPath(forFolder rawFolder: String? = nil) -> String? {
        let sourcePath = (rawFolder?.isEmpty == false) ? rawFolder! : photoSourcePath
        let expanded = (sourcePath as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir) else {
            return nil
        }

        // Single image file selected directly
        if !isDir.boolValue {
            return expanded
        }

        if let existing = currentPhotoByFolder[expanded], FileManager.default.fileExists(atPath: existing.path) {
            return existing.path
        }

        var files = photoCache[expanded]
        if files == nil {
            let folderURL = URL(fileURLWithPath: expanded, isDirectory: true)
            let allowedExt: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "gif", "tiff"]
            let found = (try? FileManager.default.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ))?.filter { allowedExt.contains($0.pathExtension.lowercased()) } ?? []
            photoCache[expanded] = found
            files = found
        }

        guard let list = files, !list.isEmpty else { return nil }
        let idx = abs(photoCycleSeed) % list.count
        let picked = list[idx]
        currentPhotoByFolder[expanded] = picked
        return picked.path
    }

    // MARK: - Pomodoro Focus Timer

    var pomodoroTotalSeconds: Int { pomodoroIsBreak ? 5 * 60 : 25 * 60 }

    var pomodoroProgress: Double {
        let total = Double(max(1, pomodoroTotalSeconds))
        return min(1.0, max(0.0, 1.0 - Double(pomodoroRemainingSeconds) / total))
    }

    var pomodoroFormattedTime: String {
        let mins = pomodoroRemainingSeconds / 60
        let secs = pomodoroRemainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    func togglePomodoro() {
        if pomodoroRunning {
            pomodoroRunning = false
            pomodoroTimer?.invalidate()
            pomodoroTimer = nil
        } else {
            if pomodoroRemainingSeconds <= 0 {
                pomodoroRemainingSeconds = pomodoroTotalSeconds
            }
            pomodoroRunning = true
            let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.tickPomodoro()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            pomodoroTimer = t
        }
    }

    func resetPomodoro() {
        pomodoroRunning = false
        pomodoroTimer?.invalidate()
        pomodoroTimer = nil
        pomodoroRemainingSeconds = pomodoroTotalSeconds
    }

    func switchPomodoroMode() {
        pomodoroIsBreak.toggle()
        resetPomodoro()
    }

    private func tickPomodoro() {
        guard pomodoroRunning else { return }
        if pomodoroRemainingSeconds > 1 {
            pomodoroRemainingSeconds -= 1
        } else {
            NSSound(named: "Glass")?.play()
            if !pomodoroIsBreak {
                pomodoroSessionsCompleted += 1
            }
            pomodoroIsBreak.toggle()
            pomodoroRemainingSeconds = pomodoroTotalSeconds
            pomodoroRunning = false
            pomodoroTimer?.invalidate()
            pomodoroTimer = nil
        }
    }

    // MARK: - Live RSS News Headlines Parser (Tech & World)

    func refreshNews() {
        guard !isRefreshingNews else { return }
        isRefreshingNews = true

        Task.detached(priority: .utility) { [weak self] in
            let feeds: [(source: String, url: String)] = [
                ("Hacker News", "https://hnrss.org/frontpage?count=6"),
                ("BBC World", "https://feeds.bbci.co.uk/news/world/rss.xml"),
                ("Ars Technica", "https://feeds.arstechnica.com/arstechnica/index")
            ]

            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 12
            let session = URLSession(configuration: config)

            var perFeed: [[(title: String, source: String, url: String)]] = []
            for feed in feeds {
                guard let url = URL(string: feed.url) else { continue }
                var req = URLRequest(url: url)
                req.setValue("WidgetPane/2.1 (macOS)", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await session.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200...299).contains(http.statusCode) {
                    let parsed = SimpleRSSParser.parse(data: data, source: feed.source, limit: 4)
                    if !parsed.isEmpty {
                        perFeed.append(parsed)
                    }
                }
            }

            // Interleave feeds so both Tech and World stories appear near the top
            var combined: [NewsHeadline] = []
            var seen = Set<String>()
            for round in 0..<4 {
                for list in perFeed where round < list.count {
                    let item = list[round]
                    let key = item.title.lowercased()
                    if seen.insert(key).inserted {
                        combined.append(NewsHeadline(
                            id: combined.count + 1,
                            title: item.title,
                            source: item.source,
                            url: item.url
                        ))
                    }
                }
            }

            let finalItems = Array(combined.prefix(8))
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isRefreshingNews = false
                if !finalItems.isEmpty {
                    self.newsHeadlines = finalItems
                }
            }
        }
    }

    // MARK: - Bluetooth Devices & AirPods Battery

    private func refreshConnectedBluetoothDevices() {
        let hidBatteries = readHIDBluetoothBatteries()
        var list: [BluetoothDeviceStatus] = []
        if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for dev in paired where dev.isConnected() {
                let name = dev.name ?? "Bluetooth Device"
                let lower = name.lowercased()
                let icon: String = {
                    if lower.contains("airpod") { return "airpodspro" }
                    if lower.contains("headphone") || lower.contains("beats") || lower.contains("bose") || lower.contains("sony") { return "headphones" }
                    if lower.contains("keyboard") { return "keyboard" }
                    if lower.contains("mouse") { return "magicmouse" }
                    if lower.contains("trackpad") { return "trackpad" }
                    return "wave.3.right"
                }()
                let batt = hidBatteries.first(where: { lower.contains($0.key) || $0.key.contains(lower) })?.value
                list.append(BluetoothDeviceStatus(
                    id: dev.addressString ?? name,
                    name: name,
                    batteryPercent: batt,
                    icon: icon
                ))
            }
        }
        if list != connectedBluetoothDevices {
            connectedBluetoothDevices = list
        }
    }

    private func readHIDBluetoothBatteries() -> [String: Int] {
        var result: [String: Int] = [:]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator) == KERN_SUCCESS else {
            return result
        }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var unmanagedProps: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &unmanagedProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = unmanagedProps?.takeRetainedValue() as? [String: Any],
                  let pct = (dict["BatteryPercent"] as? NSNumber)?.intValue else { continue }
            let product = ((dict["Product"] as? String) ?? "").lowercased()
            if !product.isEmpty {
                result[product] = pct
            }
        }
        return result
    }

    // MARK: - Public IP & Live Ping Monitor

    func refreshPublicIPAndPing() {
        Task.detached(priority: .utility) { [weak self] in
            // 1. Public IP
            var fetchedIP: String?
            if let url = URL(string: "https://api.ipify.org") {
                var req = URLRequest(url: url, timeoutInterval: 6)
                req.setValue("WidgetPane/2.1", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                   let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !str.isEmpty {
                    fetchedIP = str
                }
            }

            // 2. Live ping latency (1.1.1.1)
            let pingRes = await ShellTokenService.runShellWithTimeout("/sbin/ping -c 1 -t 2 1.1.1.1 | awk -F'time=' '/time=/{split($2,a,\" \"); print a[1]}'", timeout: 2.5)
            let latency = Double(pingRes.stdout)
            let finalIP = fetchedIP

            await MainActor.run { [weak self] in
                guard let self else { return }
                if let finalIP { self.publicIP = finalIP }
                if let latency {
                    self.pingLatencyMs = latency
                    self.pingHistory.append(latency)
                    if self.pingHistory.count > 20 {
                        self.pingHistory.removeFirst(self.pingHistory.count - 20)
                    }
                }
            }
        }
    }

    // MARK: - Screen Time & App Usage Tracker

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    private func loadPersistedScreenTime() {
        let today = Self.dayKeyFormatter.string(from: Date())
        usageDateKey = today
        if let saved = UserDefaults.standard.dictionary(forKey: "screentime.\(today)") as? [String: Int] {
            appUsageSecondsByBundle = saved
            rebuildAppUsageList()
        }
    }

    private func tickScreenTime(deltaSeconds: Int) {
        let today = Self.dayKeyFormatter.string(from: Date())
        if today != usageDateKey {
            usageDateKey = today
            appUsageSecondsByBundle.removeAll()
        }
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleId = front.bundleIdentifier,
              front.activationPolicy == .regular else { return }
        appUsageSecondsByBundle[bundleId, default: 0] += deltaSeconds
        UserDefaults.standard.set(appUsageSecondsByBundle, forKey: "screentime.\(today)")
        rebuildAppUsageList()
    }

    private func rebuildAppUsageList() {
        let total = appUsageSecondsByBundle.values.reduce(0, +)
        totalScreenTimeSeconds = total
        let sorted = appUsageSecondsByBundle.sorted { $0.value > $1.value }.prefix(6)
        appUsageToday = sorted.map { bundleId, secs in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
            let name = url?.deletingPathExtension().lastPathComponent ?? bundleId.components(separatedBy: ".").last ?? bundleId
            let icon = url.map { cachedIcon(for: bundleId, url: $0) }
            return AppUsageEntry(id: bundleId, name: name, seconds: secs, icon: icon)
        }
    }

    // MARK: - Clipboard History

    func sampleClipboardHistory() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastPasteboardChangeCount else { return }
        lastPasteboardChangeCount = pb.changeCount
        guard let raw = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return }
        clipboardHistory.removeAll { $0.text == raw }
        clipboardHistory.insert(ClipboardHistoryItem(id: UUID(), text: raw, copiedAt: Date()), at: 0)
        if clipboardHistory.count > 10 {
            clipboardHistory = Array(clipboardHistory.prefix(10))
        }
    }

    func copyFromClipboardHistory(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastPasteboardChangeCount = pb.changeCount
        flashNotice("Copied to Clipboard")
    }

    func clearClipboardHistory() {
        clipboardHistory.removeAll()
    }

    // MARK: - World Markets & Crypto Live Ticker (Free Public APIs)

    func refreshMarkets() {
        guard !isRefreshingMarkets else { return }
        isRefreshingMarkets = true

        Task.detached(priority: .utility) { [weak self] in
            var updated: [MarketQuote] = []
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 8
            let session = URLSession(configuration: config)

            // 1. CoinGecko free public endpoint (BTC, ETH, SOL)
            if let url = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=bitcoin,ethereum,solana&vs_currencies=usd&include_24hr_change=true"),
               let (data, resp) = try? await session.data(from: url),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Double]] {
                let mapping: [(key: String, sym: String, name: String)] = [
                    ("bitcoin", "BTC", "Bitcoin"),
                    ("ethereum", "ETH", "Ethereum"),
                    ("solana", "SOL", "Solana")
                ]
                for m in mapping {
                    if let entry = json[m.key], let price = entry["usd"] {
                        let chg = entry["usd_24h_change"] ?? 0
                        updated.append(MarketQuote(id: m.sym, symbol: m.sym, name: m.name, price: price, changePercent: chg, history: []))
                    }
                }
            }

            // 2. Yahoo Finance public chart API for S&P 500 & AAPL
            let equities: [(ticker: String, sym: String, name: String)] = [
                ("^GSPC", "S&P", "S&P 500"),
                ("AAPL", "AAPL", "Apple")
            ]
            for eq in equities {
                let enc = eq.ticker.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? eq.ticker
                if let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(enc)?range=5d&interval=1h") {
                    var req = URLRequest(url: url)
                    req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
                    if let (data, resp) = try? await session.data(for: req),
                       let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                       let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let chart = root["chart"] as? [String: Any],
                       let results = chart["result"] as? [[String: Any]],
                       let first = results.first,
                       let meta = first["meta"] as? [String: Any],
                       let price = meta["regularMarketPrice"] as? Double {
                        let prev = (meta["chartPreviousClose"] as? Double) ?? price
                        let chg = prev > 0 ? ((price - prev) / prev) * 100.0 : 0
                        var closes: [Double] = []
                        if let ind = first["indicators"] as? [String: Any],
                           let quotes = ind["quote"] as? [[String: Any]],
                           let rawCloses = quotes.first?["close"] as? [Double?] {
                            closes = rawCloses.compactMap { $0 }.suffix(16)
                        }
                        updated.append(MarketQuote(id: eq.sym, symbol: eq.sym, name: eq.name, price: price, changePercent: chg, history: closes))
                    }
                }
            }

            let finalUpdated = updated
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isRefreshingMarkets = false
                guard !finalUpdated.isEmpty else { return }
                var merged = self.marketQuotes
                for fresh in finalUpdated {
                    if let idx = merged.firstIndex(where: { $0.id == fresh.id }) {
                        var hist = fresh.history.isEmpty ? merged[idx].history : fresh.history
                        if fresh.history.isEmpty {
                            hist.append(fresh.price)
                            if hist.count > 16 { hist.removeFirst(hist.count - 16) }
                        }
                        merged[idx] = MarketQuote(id: fresh.id, symbol: fresh.symbol, name: fresh.name, price: fresh.price, changePercent: fresh.changePercent, history: hist)
                    } else {
                        let hist = fresh.history.isEmpty ? Array(repeating: fresh.price, count: 6) : fresh.history
                        merged.append(MarketQuote(id: fresh.id, symbol: fresh.symbol, name: fresh.name, price: fresh.price, changePercent: fresh.changePercent, history: hist))
                    }
                }
                self.marketQuotes = merged
            }
        }
    }

    // MARK: - Habits & Daily Streak Tracker

    private let habitsDefaultsKey = "widgetpane.habits.v1"

    private func loadPersistedHabits() {
        let data = UserDefaults.standard.data(forKey: habitsDefaultsKey)
            ?? UserDefaults.standard.data(forKey: "glasswall.habits.v1")
        if let data,
           let decoded = try? JSONDecoder().decode([HabitItem].self, from: data), !decoded.isEmpty {
            habits = decoded
            return
        }
        habits = [
            HabitItem(id: "hydrate", title: "Hydrate (2L Water)", icon: "drop.fill", completedToday: true, streakDays: 9),
            HabitItem(id: "deepwork", title: "2h Deep Work", icon: "brain.head.profile", completedToday: false, streakDays: 5),
            HabitItem(id: "exercise", title: "Move / Workout", icon: "figure.run", completedToday: false, streakDays: 12),
            HabitItem(id: "read", title: "Read 20 Minutes", icon: "book.fill", completedToday: false, streakDays: 4),
            HabitItem(id: "meditate", title: "Mindful Reset", icon: "leaf.fill", completedToday: false, streakDays: 7)
        ]
    }

    func toggleHabit(id: String) {
        guard let idx = habits.firstIndex(where: { $0.id == id }) else { return }
        habits[idx].completedToday.toggle()
        habits[idx].streakDays = max(0, habits[idx].streakDays + (habits[idx].completedToday ? 1 : -1))
        if let data = try? JSONEncoder().encode(habits) {
            UserDefaults.standard.set(data, forKey: habitsDefaultsKey)
        }
    }

    // MARK: - Event Countdown

    private func loadPersistedCountdown() {
        if let title = UserDefaults.standard.string(forKey: "countdown.title"), !title.isEmpty {
            countdownTitle = title
        }
        let ts = UserDefaults.standard.double(forKey: "countdown.targetTimestamp")
        if ts > 0 {
            countdownTargetDate = Date(timeIntervalSince1970: ts)
        }
    }

    func setCountdown(title: String, targetDate: Date) {
        countdownTitle = title
        countdownTargetDate = targetDate
        UserDefaults.standard.set(title, forKey: "countdown.title")
        UserDefaults.standard.set(targetDate.timeIntervalSince1970, forKey: "countdown.targetTimestamp")
    }

    // MARK: - Inspirational Quote & Word of the Day

    static let curatedQuotesAndWords: [DailyQuoteWord] = [
        DailyQuoteWord(
            quote: "Simplicity is the ultimate sophistication.",
            author: "Leonardo da Vinci",
            word: "Ephemeral",
            phonetic: "/ɪˈfɛm.ər.əl/",
            partOfSpeech: "adj.",
            definition: "Lasting for a very short time; fleeting yet vivid."
        ),
        DailyQuoteWord(
            quote: "Design is not just what it looks like and feels like. Design is how it works.",
            author: "Steve Jobs",
            word: "Serendipity",
            phonetic: "/ˌsɛr.ənˈdɪp.ɪ.ti/",
            partOfSpeech: "noun",
            definition: "Finding valuable or agreeable things not actively sought for."
        ),
        DailyQuoteWord(
            quote: "The details are not the details. They make the design.",
            author: "Charles Eames",
            word: "Luminous",
            phonetic: "/ˈluː.mɪ.nəs/",
            partOfSpeech: "adj.",
            definition: "Full of or shedding steady, radiant light; intellectually bright."
        ),
        DailyQuoteWord(
            quote: "Action is the foundational key to all success.",
            author: "Pablo Picasso",
            word: "Resilience",
            phonetic: "/rɪˈzɪl.jəns/",
            partOfSpeech: "noun",
            definition: "The capacity to recover swiftly from difficulties and adapt."
        ),
        DailyQuoteWord(
            quote: "Make things as simple as possible, but no simpler.",
            author: "Albert Einstein",
            word: "Clarity",
            phonetic: "/ˈklær.ɪ.ti/",
            partOfSpeech: "noun",
            definition: "The quality of being coherent, intelligible, and transparent."
        ),
        DailyQuoteWord(
            quote: "Well done is better than well said.",
            author: "Benjamin Franklin",
            word: "Equanimity",
            phonetic: "/ˌiː.kwəˈnɪm.ɪ.ti/",
            partOfSpeech: "noun",
            definition: "Mental calmness, composure, and evenness of temper under stress."
        )
    ]

    var currentQuoteAndWord: DailyQuoteWord {
        let list = Self.curatedQuotesAndWords
        return list[abs(quoteIndex) % list.count]
    }

    func nextQuoteAndWord() {
        quoteIndex &+= 1
    }

    // MARK: - Sleep / Focus Wind-Down & Breathing Guide (4-4-4-4 Box Breathing)

    var breathingPhaseLabel: String {
        guard breathingRunning else { return "Ready" }
        switch breathingPhaseIndex {
        case 0: return "Inhale"
        case 1: return "Hold"
        case 2: return "Exhale"
        default: return "Hold"
        }
    }

    var breathingScale: CGFloat {
        guard breathingRunning else { return 0.62 }
        switch breathingPhaseIndex {
        case 0: return 0.55 + CGFloat(breathingSecondsInPhase) / 4.0 * 0.45
        case 1: return 1.0
        case 2: return 1.0 - CGFloat(breathingSecondsInPhase) / 4.0 * 0.45
        default: return 0.55
        }
    }

    func toggleBreathing() {
        if breathingRunning {
            breathingRunning = false
            breathingTimer?.invalidate()
            breathingTimer = nil
        } else {
            breathingRunning = true
            breathingPhaseIndex = 0
            breathingSecondsInPhase = 0
            let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.tickBreathing()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            breathingTimer = t
        }
    }

    private func tickBreathing() {
        guard breathingRunning else { return }
        breathingSecondsInPhase += 1
        if breathingSecondsInPhase >= 4 {
            breathingSecondsInPhase = 0
            breathingPhaseIndex = (breathingPhaseIndex + 1) % 4
            if breathingPhaseIndex == 0 {
                breathingCyclesCompleted += 1
            }
        }
    }

    private func flashNotice(_ message: String) {
        lastActionNotice = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.lastActionNotice == message {
                self?.lastActionNotice = nil
            }
        }
    }
}

// MARK: - Lightweight RSS / Atom XML Parser

private final class SimpleRSSParser: NSObject, XMLParserDelegate {
    private let source: String
    private let limit: Int
    private var items: [(title: String, source: String, url: String)] = []
    private var insideItem = false
    private var currentTag = ""
    private var currentTitle = ""
    private var currentLink = ""

    private init(source: String, limit: Int) {
        self.source = source
        self.limit = limit
    }

    static func parse(data: Data, source: String, limit: Int) -> [(title: String, source: String, url: String)] {
        let delegate = SimpleRSSParser(source: source, limit: limit)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let tag = elementName.lowercased()
        currentTag = tag
        if tag == "item" || tag == "entry" {
            insideItem = true
            currentTitle = ""
            currentLink = ""
        } else if insideItem && tag == "link", let href = attributeDict["href"], !href.isEmpty {
            currentLink = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideItem else { return }
        if currentTag == "title" {
            currentTitle += string
        } else if currentTag == "link" {
            currentLink += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let tag = elementName.lowercased()
        if tag == "item" || tag == "entry" {
            let cleanTitle = currentTitle
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanLink = currentLink.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty && items.count < limit {
                items.append((title: cleanTitle, source: source, url: cleanLink.isEmpty ? "https://news.ycombinator.com" : cleanLink))
            }
            insideItem = false
        }
        currentTag = ""
    }
}
