import Foundation
import AppKit
import Combine

@MainActor
final class DiagnosticsLogger: ObservableObject {
    static let shared = DiagnosticsLogger()

    struct Entry: Identifiable {
        let id = UUID()
        let timestamp: Date
        let category: String
        let message: String
    }

    @Published private(set) var entries: [Entry] = []
    private let maxEntries = 1000

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private static let fileDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    private init() {
        log("APP", "DiagnosticsLogger initialized (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))")
    }

    func log(_ category: String, _ message: String) {
        let entry = Entry(timestamp: Date(), category: category, message: message)
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    func logWindowState(_ label: String, window: NSWindow) {
        let expectedLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
        let normalLevel = NSWindow.Level.normal.rawValue
        let belowNormal = window.level.rawValue < normalLevel
        let isFloating = window.isFloatingPanel
        let hasKeyApp: Bool = {
            if let desktopWin = window as? DesktopWidgetWindow {
                return desktopWin.hasKeyAppearance
            }
            return window.isKeyWindow
        }()
        let f = window.frame
        let statusTag = (belowNormal && !isFloating) ? "OK" : "VIOLATION"
        log(
            "WINDOW",
            "[\(statusTag)] \(label) (\(type(of: window))): visible=\(window.isVisible) " +
            "level=\(window.level.rawValue) (desktopIcon+1=\(expectedLevel), normal=\(normalLevel), belowNormal=\(belowNormal)) " +
            "isFloatingPanel=\(isFloating) isKeyWindow=\(window.isKeyWindow) hasKeyAppearance=\(hasKeyApp) " +
            "canBecomeKey=\(window.canBecomeKey) canBecomeMain=\(window.canBecomeMain) " +
            "collectionBehavior=\(window.collectionBehavior.rawValue) " +
            "frame=(\(Int(f.origin.x)),\(Int(f.origin.y)),\(Int(f.width))x\(Int(f.height)))"
        )
    }

    func generateReport(
        windowSnapshots: [String],
        audioStatus: String,
        permissionsSummary: [String]
    ) -> String {
        let theme = GlassThemeStore.shared
        let expectedDesktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
        let normalLevel = NSWindow.Level.normal.rawValue
        var lines: [String] = []
        lines.append("=== WidgetPane Diagnostic Report ===")
        lines.append("Generated: \(ISO8601DateFormatter().string(from: Date()))")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Bundle: \(Bundle.main.bundleIdentifier ?? "com.widgetpane.app") v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.1")")
        lines.append("App Active: \(NSApp.isActive)")
        lines.append("")
        lines.append("--- GlassThemeStore ---")
        lines.append("mode: \(theme.mode.rawValue) (\(theme.mode.displayName))")
        lines.append("accentHex: \(theme.accentHex)")
        lines.append("tintStrength: \(String(format: "%.2f", theme.tintStrength))")
        lines.append("glassBlurAmount: \(String(format: "%.2f", theme.glassBlurAmount))")
        lines.append("cornerRadius: \(Int(theme.cornerRadius))")
        lines.append("preferredColorScheme: \(theme.preferredColorScheme)")
        lines.append("")
        lines.append("--- Audio / ScreenCaptureKit ---")
        lines.append("AudioAnalyzer status: \(audioStatus)")
        lines.append("")
        lines.append("--- Permissions ---")
        for p in permissionsSummary {
            lines.append("• \(p)")
        }
        lines.append("")
        lines.append("--- Active Desktop Widget Windows (expected desktopIconWindow+1 = \(expectedDesktopLevel), normal = \(normalLevel)) ---")
        if windowSnapshots.isEmpty {
            lines.append("(none)")
        } else {
            for snap in windowSnapshots {
                lines.append("• \(snap)")
            }
        }
        lines.append("")
        lines.append("--- Event Log (\(entries.count) entries) ---")
        for e in entries {
            let ts = Self.timeFormatter.string(from: e.timestamp)
            lines.append("[\(ts)] [\(e.category)] \(e.message)")
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    @discardableResult
    func exportToFile(
        windowSnapshots: [String],
        audioStatus: String,
        permissionsSummary: [String]
    ) -> URL? {
        let report = generateReport(
            windowSnapshots: windowSnapshots,
            audioStatus: audioStatus,
            permissionsSummary: permissionsSummary
        )
        let filename = "WidgetPane-Diagnostics-\(Self.fileDateFormatter.string(from: Date())).txt"
        let fm = FileManager.default
        let candidateDirs = [
            fm.urls(for: .desktopDirectory, in: .userDomainMask).first,
            fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
        ].compactMap { $0 }

        for dir in candidateDirs {
            let fileURL = dir.appendingPathComponent(filename)
            do {
                try report.write(to: fileURL, atomically: true, encoding: .utf8)
                log("EXPORT", "Saved diagnostic log to \(fileURL.path)")
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                return fileURL
            } catch {
                continue
            }
        }
        return nil
    }

    func copyToClipboard(
        windowSnapshots: [String],
        audioStatus: String,
        permissionsSummary: [String]
    ) {
        let report = generateReport(
            windowSnapshots: windowSnapshots,
            audioStatus: audioStatus,
            permissionsSummary: permissionsSummary
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        log("EXPORT", "Copied diagnostic log (\(report.count) chars) to clipboard")
    }
}
