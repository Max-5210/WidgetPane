import AppKit
import Carbon
import Foundation
import ServiceManagement

/// Manages instant native macOS login startup via a high-priority Aqua LaunchAgent
/// (`~/Library/LaunchAgents/com.widgetpane.app.plist`) so WidgetPane launches in parallel
/// with WindowServer/Finder before the desktop finishes appearing, running silently in the
/// background with desktop widgets ready immediately.
@MainActor
final class LaunchAtLoginManager: ObservableObject {
    static let shared = LaunchAtLoginManager()

    static let backgroundArgument = "--background"
    static let loginLaunchArgument = "--login-launch"
    static let openMainWindowNotification = Notification.Name("com.widgetpane.app.openMainWindow")

    @Published private(set) var isAgentInstalled: Bool = false
    @Published private(set) var statusDetail: String = "Checking startup status…"
    @Published private(set) var lastError: String?

    private let fileManager = FileManager.default

    var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.widgetpane.app"
    }

    var launchAgentsDirectoryURL: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
    }

    var plistURL: URL {
        launchAgentsDirectoryURL.appendingPathComponent("\(bundleIdentifier).plist")
    }

    /// Resolves the canonical installed WidgetPane executable path so the LaunchAgent
    /// always points to `/Applications/WidgetPane.app` when installed there.
    var resolvedExecutablePath: String {
        let canonical = "/Applications/WidgetPane.app/Contents/MacOS/WidgetPane"
        if fileManager.isExecutableFile(atPath: canonical) {
            return canonical
        }
        if let bundleExec = Bundle.main.executablePath, fileManager.isExecutableFile(atPath: bundleExec) {
            return bundleExec
        }
        return ProcessInfo.processInfo.arguments.first ?? canonical
    }

    private init() {
        refreshStatus()
    }

    // MARK: - Launch Detection & Single-Instance Guard

    /// Returns true if WidgetPane was started silently by our LaunchAgent (`--background`)
    /// or as a macOS Login Item (`keyAELaunchedAsLogInItem`).
    static func detectBackgroundLaunch(startInBackgroundPreference: Bool) -> Bool {
        let args = ProcessInfo.processInfo.arguments
        if args.contains(backgroundArgument) || args.contains(loginLaunchArgument) {
            return true
        }
        if startInBackgroundPreference && wasLaunchedAsMacOSLoginItem() {
            return true
        }
        return false
    }

    /// Checks Apple Event launch metadata to detect if macOS launched the app as a Login Item.
    static func wasLaunchedAsMacOSLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else {
            return false
        }
        guard event.eventID == AEEventID(kAEOpenApplication) else {
            return false
        }
        guard let propData = event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData)) else {
            return false
        }
        return propData.enumCodeValue == DescType(keyAELaunchedAsLogInItem)
    }

    /// Prevents duplicate instances if `launchd` started WidgetPane directly and the user later
    /// opens `WidgetPane.app` via Finder/Spotlight. When a manual launch detects an already-running
    /// instance, it notifies that instance to open the Control App window and returns `true`.
    static func handleDuplicateInstanceIfNeeded(isBackgroundLaunch: Bool) -> Bool {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.widgetpane.app"
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { $0.processIdentifier != currentPID && !$0.isTerminated })

        guard let runningApp = existing else {
            return false
        }

        if !isBackgroundLaunch {
            DistributedNotificationCenter.default().postNotificationName(
                openMainWindowNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            runningApp.activate()
        }
        return true
    }

    // MARK: - LaunchAgent Sync & Lifecycle

    /// Synchronizes the Aqua LaunchAgent plist and macOS Resume policy with user preferences.
    func sync(enabled: Bool, startInBackground: Bool) {
        lastError = nil

        if enabled {
            // Prevent macOS LoginWindow Resume ("Reopen windows when logging back in")
            // from double-launching or foreground-activating the app after our LaunchAgent starts it.
            NSApp.disableRelaunchOnLogin()
            unregisterLegacySMAppServiceIfNeeded()
            installOrUpdateAgentPlist(startInBackground: startInBackground)
        } else {
            NSApp.enableRelaunchOnLogin()
            unregisterLegacySMAppServiceIfNeeded()
            removeAgentPlist()
        }

        refreshStatus(startInBackground: startInBackground)
    }

    func refreshStatus(startInBackground: Bool = true) {
        let exists = fileManager.fileExists(atPath: plistURL.path)
        isAgentInstalled = exists
        if exists {
            if startInBackground {
                statusDetail = "Active • Instant background widgets on every login"
            } else {
                statusDetail = "Active • Launches at login with Control App window"
            }
        } else {
            statusDetail = "Disabled • Manual launch required after reboot"
        }
    }

    func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Private Plist Management

    private func installOrUpdateAgentPlist(startInBackground: Bool) {
        let executablePath = resolvedExecutablePath
        var programArgs = [executablePath]
        if startInBackground {
            programArgs.append(Self.backgroundArgument)
        }

        let plistDict: [String: Any] = [
            "Label": bundleIdentifier,
            "AssociatedBundleIdentifiers": bundleIdentifier,
            "ProgramArguments": programArgs,
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive",
            "LegacyTimers": true
        ]

        do {
            try fileManager.createDirectory(
                at: launchAgentsDirectoryURL,
                withIntermediateDirectories: true,
                attributes: nil
            )

            let data = try PropertyListSerialization.data(
                fromPropertyList: plistDict,
                format: .xml,
                options: 0
            )

            // Only rewrite disk if missing or changed to avoid redundant BTM notifications
            if let existing = try? Data(contentsOf: plistURL), existing == data {
                DiagnosticsLogger.shared.log(
                    "STARTUP",
                    "Verified Aqua LaunchAgent at \(plistURL.path) (background=\(startInBackground))"
                )
                return
            }

            try data.write(to: plistURL, options: .atomic)
            DiagnosticsLogger.shared.log(
                "STARTUP",
                "Installed Aqua LaunchAgent at \(plistURL.path) -> \(programArgs.joined(separator: " "))"
            )
        } catch {
            lastError = error.localizedDescription
            DiagnosticsLogger.shared.log(
                "STARTUP-ERR",
                "Failed to write LaunchAgent plist: \(error.localizedDescription)"
            )
        }
    }

    private func removeAgentPlist() {
        guard fileManager.fileExists(atPath: plistURL.path) else { return }
        do {
            try fileManager.removeItem(at: plistURL)
            DiagnosticsLogger.shared.log("STARTUP", "Removed Aqua LaunchAgent at \(plistURL.path)")
        } catch {
            lastError = error.localizedDescription
            DiagnosticsLogger.shared.log(
                "STARTUP-ERR",
                "Failed to remove LaunchAgent plist: \(error.localizedDescription)"
            )
        }
    }

    /// Removes any old SMAppService.mainApp registration so macOS does not launch WidgetPane twice
    /// (once via our high-priority Aqua LaunchAgent and again via Login Items).
    private func unregisterLegacySMAppServiceIfNeeded() {
        if #available(macOS 13.0, *) {
            if SMAppService.mainApp.status == .enabled {
                do {
                    try SMAppService.mainApp.unregister()
                    DiagnosticsLogger.shared.log("STARTUP", "Unregistered legacy SMAppService.mainApp to prevent duplicate login launch")
                } catch {
                    DiagnosticsLogger.shared.log("STARTUP", "Note: could not unregister legacy SMAppService.mainApp: \(error.localizedDescription)")
                }
            }
        }
    }
}
