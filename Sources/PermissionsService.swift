import Foundation
import AppKit
import Combine
import CoreGraphics
import ApplicationServices
import Carbon
import CoreLocation
import EventKit
import ScreenCaptureKit

enum PermissionKind: String, CaseIterable, Identifiable {
    case screenAudio
    case accessibility
    case automation
    case location
    case calendar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenAudio: return "Screen & System Audio"
        case .accessibility: return "Accessibility"
        case .automation: return "Automation (System Events)"
        case .location: return "Location"
        case .calendar: return "Calendar"
        }
    }

    var shortTitle: String {
        switch self {
        case .screenAudio: return "Screen & Audio"
        case .accessibility: return "Accessibility"
        case .automation: return "Automation"
        case .location: return "Location"
        case .calendar: return "Calendar"
        }
    }

    var description: String {
        switch self {
        case .screenAudio:
            return "Powers the live FFT music visualizer using system audio capture."
        case .accessibility:
            return "Enables reliable media key fallback and global desktop shortcuts."
        case .automation:
            return "Lets WidgetPane inspect upcoming tracks and run System Events actions."
        case .location:
            return "Automatically detects your city for live Open-Meteo weather forecasts."
        case .calendar:
            return "Displays your upcoming events inside Up Next Calendar widgets."
        }
    }

    var iconName: String {
        switch self {
        case .screenAudio: return "waveform.circle.fill"
        case .accessibility: return "accessibility"
        case .automation: return "gearshape.2.fill"
        case .location: return "location.fill"
        case .calendar: return "calendar"
        }
    }

    var badgeColorHex: String {
        switch self {
        case .screenAudio: return "#FF375F"
        case .accessibility: return "#0A84FF"
        case .automation: return "#BF5AF2"
        case .location: return "#30D158"
        case .calendar: return "#FF9F0A"
        }
    }

    var settingsURLString: String {
        switch self {
        case .screenAudio:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .automation:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
        case .location:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices"
        case .calendar:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
        }
    }

    var isCoreSystemPermission: Bool {
        switch self {
        case .screenAudio, .accessibility, .automation: return true
        case .location, .calendar: return false
        }
    }
}

enum PermissionStatus: Equatable {
    case granted
    case notDetermined
    case denied
    case unknown

    var isGranted: Bool { self == .granted }

    var label: String {
        switch self {
        case .granted: return "Granted"
        case .notDetermined: return "Not Set"
        case .denied: return "Needs Access"
        case .unknown: return "Check Settings"
        }
    }
}

@MainActor
final class PermissionsService: ObservableObject {
    @Published private(set) var screenAudio: PermissionStatus = .notDetermined
    @Published private(set) var accessibility: PermissionStatus = .notDetermined
    @Published private(set) var automation: PermissionStatus = .notDetermined
    @Published private(set) var location: PermissionStatus = .notDetermined
    @Published private(set) var calendar: PermissionStatus = .notDetermined

    private var activeObserver: NSObjectProtocol?
    private weak var audioAnalyzer: AudioAnalyzerService?
    private weak var weatherService: WeatherService?
    private weak var systemDataService: SystemDataService?

    init() {
        refreshAll()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAll()
            }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    func attachServices(
        audioAnalyzer: AudioAnalyzerService,
        weatherService: WeatherService,
        systemDataService: SystemDataService
    ) {
        self.audioAnalyzer = audioAnalyzer
        self.weatherService = weatherService
        self.systemDataService = systemDataService
    }

    var allCoreGranted: Bool {
        screenAudio.isGranted && accessibility.isGranted && automation.isGranted
    }

    var missingCorePermissions: [PermissionKind] {
        PermissionKind.allCases.filter { $0.isCoreSystemPermission && !status(for: $0).isGranted }
    }

    func status(for kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .screenAudio: return screenAudio
        case .accessibility: return accessibility
        case .automation: return automation
        case .location: return location
        case .calendar: return calendar
        }
    }

    func refreshAll() {
        let preflightScreen = CGPreflightScreenCaptureAccess()
        screenAudio = preflightScreen ? .granted : .denied
        accessibility = AXIsProcessTrusted() ? .granted : .denied
        automation = checkAutomationStatus()
        location = checkLocationStatus()
        calendar = checkCalendarStatus()

        // Live ScreenCaptureKit verification for Screen & System Audio on macOS 14–26
        SCShareableContent.getExcludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        ) { [weak self] content, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let liveGranted = (error == nil && content != nil)
                self.screenAudio = (liveGranted || CGPreflightScreenCaptureAccess()) ? .granted : .denied
                DiagnosticsLogger.shared.log(
                    "PERMS",
                    "SCShareableContent live check: granted=\(liveGranted) preflight=\(CGPreflightScreenCaptureAccess()) err=\(error?.localizedDescription ?? "none")"
                )
            }
        }
    }

    func grant(_ kind: PermissionKind) {
        switch kind {
        case .screenAudio:
            NSApp.activate(ignoringOtherApps: true)
            if !CGPreflightScreenCaptureAccess() {
                _ = CGRequestScreenCaptureAccess()
            }
            SCShareableContent.getExcludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            ) { [weak self] content, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.audioAnalyzer?.requestPermissionAndRetry()
                    let liveOK = (error == nil && content != nil)
                    self.screenAudio = (liveOK || CGPreflightScreenCaptureAccess()) ? .granted : .denied
                    if !self.screenAudio.isGranted {
                        self.openSettingsPane(for: .screenAudio)
                    }
                }
            }

        case .accessibility:
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            openSettingsPane(for: kind)

        case .automation:
            NSApp.activate(ignoringOtherApps: true)
            Task.detached(priority: .userInitiated) {
                // Ensure System Events is running so AEDeterminePermissionToAutomateTarget can prompt reliably
                if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systemevents").isEmpty,
                   let sysEventsURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systemevents") {
                    let cfg = NSWorkspace.OpenConfiguration()
                    cfg.activates = false
                    cfg.hides = true
                    _ = try? await NSWorkspace.shared.openApplication(at: sysEventsURL, configuration: cfg)
                }

                // Trigger native macOS Automation TCC consent dialogs via AEDeterminePermissionToAutomateTarget(askUserIfNeeded: true)
                let sysTarget = NSAppleEventDescriptor(bundleIdentifier: "com.apple.systemevents")
                let sysStatus = AEDeterminePermissionToAutomateTarget(
                    sysTarget.aeDesc,
                    typeWildCard,
                    typeWildCard,
                    true
                )

                let finderTarget = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
                let finderStatus = AEDeterminePermissionToAutomateTarget(
                    finderTarget.aeDesc,
                    typeWildCard,
                    typeWildCard,
                    true
                )

                await MainActor.run { [weak self] in
                    guard let self else { return }
                    DiagnosticsLogger.shared.log(
                        "PERMS",
                        "AEDeterminePermissionToAutomateTarget(ask=true): systemevents=\(sysStatus) finder=\(finderStatus)"
                    )
                    if sysStatus == noErr {
                        self.automation = .granted
                    } else if sysStatus == OSStatus(errAEEventNotPermitted) {
                        self.automation = .denied
                        self.openSettingsPane(for: .automation)
                    } else {
                        self.automation = self.checkAutomationStatus()
                        if !self.automation.isGranted {
                            self.openSettingsPane(for: .automation)
                        }
                    }
                }
            }

        case .location:
            if let weatherService {
                weatherService.requestLocationPermission()
            }
            let st = CLLocationManager().authorizationStatus
            if st == .denied || st == .restricted {
                openSettingsPane(for: kind)
            }

        case .calendar:
            if let systemDataService {
                systemDataService.requestCalendarAccess { [weak self] in
                    self?.refreshAll()
                }
            } else {
                openSettingsPane(for: kind)
            }
        }

        // Refresh after a short delay to reflect immediate prompt changes
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refreshAll()
        }
    }

    func openSettingsPane(for kind: PermissionKind) {
        guard let url = URL(string: kind.settingsURLString) else { return }
        NSWorkspace.shared.open(url)
    }

    private func checkAutomationStatus() -> PermissionStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.systemevents")
        let result = AEDeterminePermissionToAutomateTarget(
            target.aeDesc,
            typeWildCard,
            typeWildCard,
            false
        )
        switch result {
        case noErr:
            return .granted
        case OSStatus(errAEEventWouldRequireUserConsent):
            return .notDetermined
        case OSStatus(errAEEventNotPermitted):
            return .denied
        case OSStatus(procNotFound):
            return .notDetermined
        default:
            return .notDetermined
        }
    }

    private func checkLocationStatus() -> PermissionStatus {
        let st = CLLocationManager().authorizationStatus
        switch st {
        case .authorizedAlways, .authorized:
            return .granted
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        @unknown default:
            return .unknown
        }
    }

    private func checkCalendarStatus() -> PermissionStatus {
        let st = EKEventStore.authorizationStatus(for: .event)
        switch st {
        case .fullAccess, .writeOnly, .authorized:
            return .granted
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        @unknown default:
            return .unknown
        }
    }
}
