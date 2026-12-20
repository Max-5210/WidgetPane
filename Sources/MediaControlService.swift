import Foundation
import AppKit
import Combine

@MainActor
final class MediaControlService: ObservableObject {
    @Published private(set) var track = NowPlayingTrack()
    /// Continuously interpolated playback position (not `@Published` so 60Hz ticks never trigger
    /// full-widget SwiftUI body re-evaluations; progress bars read `liveInterpolatedElapsed(at:)`
    /// inside an isolated `TimelineView(.animation)`).
    private(set) var elapsedTime: TimeInterval = 0
    /// Incremented only on explicit seeks or paused-state position updates so isolated progress
    /// bars snap immediately even when their 60fps `TimelineView` is paused.
    @Published private(set) var seekRevision: UInt64 = 0
    @Published private(set) var lyricsState: LyricsState = .idle
    @Published private(set) var activeLyricIndex: Int?
    @Published private(set) var artworkImage: NSImage?
    @Published private(set) var sourceAppIcon: NSImage?
    @Published private(set) var isMediaControlAvailable: Bool = true
    @Published private(set) var optimisticIsPlaying: Bool?
    @Published private(set) var activeTimeScale: Double = 1.0
    @Published private(set) var manualSyncOffset: TimeInterval = 0.0
    private(set) var effectiveLyricsTime: TimeInterval = 0.0

    /// Convenience state reflecting immediate optimistic tap feedback before the player confirms.
    var effectiveIsPlaying: Bool {
        optimisticIsPlaying ?? track.isPlaying
    }

    func nudgeSync(by delta: TimeInterval) {
        manualSyncOffset = ((manualSyncOffset + delta) * 100).rounded() / 100
        updateActiveLyricIndex()
    }

    func resetSyncOffset() {
        manualSyncOffset = 0.0
        updateActiveLyricIndex()
    }

    private let lyricsService = LyricsService()
    private var streamProcess: Process?
    private var stdoutPipe: Pipe?
    private let parserQueue = DispatchQueue(label: "com.widgetpane.media-control.parser", qos: .utility)
    private let commandQueue = DispatchQueue(label: "com.widgetpane.media-control.commands", qos: .userInitiated)
    private let prefetchQueue = DispatchQueue(label: "com.widgetpane.lyrics.prefetch", qos: .utility)
    private let streamParser = StreamParser()

    /// Wall-clock anchor for drift-free 100ms interpolation.
    private var anchorElapsed: TimeInterval = 0
    private var anchorTimestampEpoch: TimeInterval = Date().timeIntervalSince1970
    private var tickTimer: Timer?
    private var lyricsTask: Task<Void, Never>?
    private var optimisticClearTask: Task<Void, Never>?
    private var fallbackCheckTask: Task<Void, Never>?
    private var restartWorkItem: DispatchWorkItem?
    private var isShuttingDown = false

    private var lastSongKey: String = ""
    private var prefetchedForSongKey: String = ""
    private var lastOfficialDuration: TimeInterval?
    private var lastArtworkData: Data?
    private var lastBundleID: String?
    private var appIconCache: [String: NSImage] = [:]
    private var streamEventSequence: UInt64 = 0
    private var smartLyricsFinderEnabled: Bool = true
    private var lastSeekEpoch: TimeInterval = 0
    private var lastSeekTarget: TimeInterval = 0

    func setSmartLyricsFinderEnabled(_ enabled: Bool) {
        guard smartLyricsFinderEnabled != enabled else { return }
        smartLyricsFinderEnabled = enabled
        prefetchedForSongKey = ""
        if !track.isEmpty {
            activeLyricIndex = nil
            manualSyncOffset = 0.0
            activeTimeScale = 1.0
            lastOfficialDuration = nil
            triggerLyricsFetch(for: track)
        }
    }

    // macOS NX media key codes
    private nonisolated static let nxKeyTypePlay: Int32 = 16
    private nonisolated static let nxKeyTypeNext: Int32 = 17
    private nonisolated static let nxKeyTypePrevious: Int32 = 18

    private lazy var mediaControlURL: URL? = {
        var candidates: [String] = []
        if let bundledPath = Bundle.main.resourceURL?
            .appendingPathComponent("media-control", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("media-control")
            .path {
            candidates.append(bundledPath)
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/media-control",
            "/usr/local/bin/media-control",
            "/usr/bin/media-control"
        ])
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = "\(dir)/media-control"
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return URL(fileURLWithPath: candidate)
                }
            }
        }
        return nil
    }()

    func start() {
        isShuttingDown = false
        guard mediaControlURL != nil else {
            isMediaControlAvailable = false
            return
        }
        isMediaControlAvailable = true
        startTickTimer()
        startStream()
    }

    func shutdown() {
        isShuttingDown = true
        restartWorkItem?.cancel()
        restartWorkItem = nil
        tickTimer?.invalidate()
        tickTimer = nil
        lyricsTask?.cancel()
        lyricsTask = nil
        optimisticClearTask?.cancel()
        optimisticClearTask = nil
        fallbackCheckTask?.cancel()
        fallbackCheckTask = nil

        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        if let proc = streamProcess, proc.isRunning {
            proc.terminate()
        }
        streamProcess = nil
        stdoutPipe = nil
    }

    /// Dispatches transport command via `/opt/homebrew/bin/media-control`, falling back automatically
    /// to macOS CGEvent system media keys if `media-control` fails or the active player doesn't respond.
    func perform(_ action: MediaControlAction) {
        let seqBefore = streamEventSequence
        let now = Date().timeIntervalSince1970

        // Immediate optimistic UI feedback for Play/Pause
        if action == .togglePlayPause {
            let currentPlaying = effectiveIsPlaying
            let targetPlaying = !currentPlaying
            let frozenElapsed = currentInterpolatedElapsed(at: now)
            anchorElapsed = frozenElapsed
            anchorTimestampEpoch = now
            optimisticIsPlaying = targetPlaying

            optimisticClearTask?.cancel()
            optimisticClearTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                self?.optimisticIsPlaying = nil
            }
        }

        let binary = mediaControlURL
        let expectedBundle = track.effectiveBundleIdentifier?.lowercased() ?? ""
        let isBrowserPlayer = expectedBundle.contains("chrome")
            || expectedBundle.contains("safari")
            || expectedBundle.contains("firefox")
            || expectedBundle.contains("brave")
            || expectedBundle.contains("arc")
            || expectedBundle.contains("edge")

        fallbackCheckTask?.cancel()

        commandQueue.async { [weak self] in
            var cliSucceeded = false
            if let binary {
                let proc = Process()
                proc.executableURL = binary
                proc.arguments = [action.rawValue]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    cliSucceeded = (proc.terminationStatus == 0)
                } catch {
                    cliSucceeded = false
                }
            }

            if !cliSucceeded {
                NSLog("WidgetPane: media-control %@ failed; falling back to CGEvent media key.", action.rawValue)
                Self.postSystemMediaKey(for: action)
                return
            }

            // If a browser/player silently accepts the CLI call without updating playback state,
            // fall back cleanly to a hardware media key event.
            let waitNs: UInt64 = isBrowserPlayer ? 380_000_000 : 520_000_000
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.fallbackCheckTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: waitNs)
                    guard !Task.isCancelled, let self else { return }
                    if self.streamEventSequence == seqBefore {
                        NSLog("WidgetPane: No player update after media-control %@; dispatching CGEvent media key fallback.", action.rawValue)
                        Self.postSystemMediaKey(for: action)
                    }
                }
            }
        }
    }

    func seekToLyricLine(at lyricTime: TimeInterval, lineIndex: Int? = nil) {
        let scale = activeTimeScale > 0.05 ? activeTimeScale : 1.0
        let playbackTime = max(0, (lyricTime - manualSyncOffset) / scale)
        seek(to: playbackTime, forcedLyricIndex: lineIndex)
    }

    func seek(to seconds: TimeInterval, forcedLyricIndex: Int? = nil) {
        let clamped = max(0, track.duration > 0 ? min(seconds, track.duration) : seconds)
        let now = Date().timeIntervalSince1970
        lastSeekEpoch = now
        lastSeekTarget = clamped
        anchorElapsed = clamped
        anchorTimestampEpoch = now
        elapsedTime = clamped
        seekRevision &+= 1

        if let forcedLyricIndex {
            activeLyricIndex = forcedLyricIndex
            effectiveLyricsTime = max(0, (clamped * activeTimeScale) + manualSyncOffset + 0.15)
        } else {
            updateActiveLyricIndex()
        }

        guard let binary = mediaControlURL else { return }
        commandQueue.async {
            let proc = Process()
            proc.executableURL = binary
            proc.arguments = ["seek", String(format: "%.2f", clamped)]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                // Ignore transient errors
            }
        }
    }

    // MARK: - CGEvent System Media Key Fallback

    private nonisolated static func postSystemMediaKey(for action: MediaControlAction) {
        let keyCode: Int32
        switch action {
        case .togglePlayPause: keyCode = nxKeyTypePlay
        case .nextTrack: keyCode = nxKeyTypeNext
        case .previousTrack: keyCode = nxKeyTypePrevious
        }

        func send(keyDown: Bool) {
            let flagsValue: UInt = keyDown ? 0x0A00 : 0x0B00
            let data1 = (Int(keyCode) << 16) | ((keyDown ? 0x0A : 0x0B) << 8)
            guard let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: flagsValue),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) else { return }
            event.cgEvent?.post(tap: .cghidEventTap)
        }

        send(keyDown: true)
        send(keyDown: false)
    }

    // MARK: - Stream Management

    private func startStream() {
        guard !isShuttingDown, let binary = mediaControlURL else { return }

        if let existing = streamProcess, existing.isRunning {
            existing.terminate()
        }
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil

        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = binary
        proc.arguments = ["stream", "--micros"]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        let parser = self.streamParser
        parserQueue.async {
            parser.reset()
        }

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            guard let self else { return }
            let localParser = self.streamParser
            self.parserQueue.async { [weak self] in
                let snapshots = localParser.ingest(data)
                guard !snapshots.isEmpty else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    for snapshot in snapshots {
                        self.applySnapshot(snapshot)
                    }
                }
            }
        }

        proc.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isShuttingDown else { return }
                self.scheduleStreamRestart()
            }
        }

        do {
            try proc.run()
            self.streamProcess = proc
            self.stdoutPipe = pipe
        } catch {
            scheduleStreamRestart()
        }
    }

    private func scheduleStreamRestart() {
        restartWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isShuttingDown else { return }
            self.startStream()
        }
        restartWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    private func applySnapshot(_ snapshot: StreamSnapshot) {
        streamEventSequence &+= 1
        fallbackCheckTask?.cancel()

        let now = Date().timeIntervalSince1970
        let updatedTrack = snapshot.track
        let rawElapsed = snapshot.rawElapsed
        let rawTimestamp = snapshot.rawTimestamp
        let artworkData = updatedTrack.artworkData
        let songChanged = updatedTrack.songKey != lastSongKey

        // Player confirmed state — clear optimistic override
        if optimisticIsPlaying != nil {
            optimisticClearTask?.cancel()
            optimisticIsPlaying = nil
        }

        if updatedTrack.isEmpty {
            anchorElapsed = 0
            anchorTimestampEpoch = now
            elapsedTime = 0
            effectiveLyricsTime = 0
            activeTimeScale = 1.0
            manualSyncOffset = 0.0
            activeLyricIndex = nil
            lyricsState = .idle
            lyricsTask?.cancel()
            artworkImage = nil
            sourceAppIcon = nil
            lastArtworkData = nil
            lastBundleID = nil
            lastSongKey = updatedTrack.songKey
            prefetchedForSongKey = ""
            lastOfficialDuration = nil
            track = updatedTrack
            return
        }

        // Update wall-clock anchor for smooth interpolation
        if let elapsed = rawElapsed {
            let ts = rawTimestamp ?? now
            let rate = updatedTrack.isPlaying ? (updatedTrack.playbackRate > 0 ? updatedTrack.playbackRate : 1.0) : 0
            let estimated = elapsed + max(0, now - ts) * rate
            let clamped = updatedTrack.duration > 0 ? min(max(0, estimated), updatedTrack.duration) : max(0, estimated)
            // Ignore stale pre-seek snapshots arriving briefly after a user tap-to-seek
            let isStaleAfterSeek = !songChanged
                && (now - lastSeekEpoch) < 0.6
                && abs(clamped - lastSeekTarget) > 1.5
            if !isStaleAfterSeek {
                anchorElapsed = clamped
                anchorTimestampEpoch = now
                elapsedTime = clamped
                if !updatedTrack.isPlaying || songChanged {
                    seekRevision &+= 1
                }
            }
        } else if songChanged {
            anchorElapsed = 0
            anchorTimestampEpoch = now
            elapsedTime = 0
            seekRevision &+= 1
        } else {
            let current = currentInterpolatedElapsed(at: now)
            anchorElapsed = current
            anchorTimestampEpoch = now
            elapsedTime = current
        }

        track = updatedTrack

        if artworkData != lastArtworkData {
            lastArtworkData = artworkData
            if let artworkData, let image = NSImage(data: artworkData) {
                artworkImage = image
            } else {
                artworkImage = nil
            }
        }

        let effectiveBundle = updatedTrack.effectiveBundleIdentifier
        if effectiveBundle != lastBundleID {
            lastBundleID = effectiveBundle
            sourceAppIcon = effectiveBundle.flatMap { cachedAppIcon(for: $0) }
        }

        if songChanged {
            lastSongKey = updatedTrack.songKey
            activeLyricIndex = nil
            // Auto-reset manual sync offset and time-stretch on every new track
            manualSyncOffset = 0.0
            activeTimeScale = 1.0
            lastOfficialDuration = nil
            triggerLyricsFetch(for: updatedTrack)
        } else {
            recomputeTimeScaleIfNeeded(playingDuration: updatedTrack.duration)
            updateActiveLyricIndex()
        }
    }

    // MARK: - Smooth 60fps (16.6ms) Local Playback Interpolation Timer

    private func startTickTimer() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTick()
            }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func onTick() {
        guard !track.isEmpty else { return }
        if effectiveIsPlaying {
            let now = Date().timeIntervalSince1970
            elapsedTime = currentInterpolatedElapsed(at: now)
            updateActiveLyricIndex()
            maybePrefetchNextTrack()
        }
    }

    func liveInterpolatedElapsed(at date: Date = Date()) -> TimeInterval {
        currentInterpolatedElapsed(at: date.timeIntervalSince1970)
    }

    private func currentInterpolatedElapsed(at now: TimeInterval) -> TimeInterval {
        guard effectiveIsPlaying else { return anchorElapsed }
        let rate = track.playbackRate > 0 ? track.playbackRate : 1.0
        let raw = anchorElapsed + max(0, now - anchorTimestampEpoch) * rate
        if track.duration > 0 {
            return min(max(0, raw), track.duration)
        }
        return max(0, raw)
    }

    // MARK: - Lyrics Coordination, Auto Time-Stretch & Anticipation (+0.15s)

    private func triggerLyricsFetch(for track: NowPlayingTrack) {
        lyricsTask?.cancel()
        let requestedKey = track.songKey
        let playingDuration = track.duration
        let smartEnabled = smartLyricsFinderEnabled

        lyricsTask = Task { [weak self] in
            guard let self else { return }
            if let cached = await self.lyricsService.cachedLyrics(for: requestedKey, smartEnabled: smartEnabled) {
                guard !Task.isCancelled, self.lastSongKey == requestedKey, self.smartLyricsFinderEnabled == smartEnabled else { return }
                self.applyLyricsLookup(cached, playingDuration: playingDuration)
                return
            }

            self.lyricsState = .loading
            let result = await self.lyricsService.fetchLyrics(for: track, smartEnabled: smartEnabled)
            guard !Task.isCancelled, self.lastSongKey == requestedKey, self.smartLyricsFinderEnabled == smartEnabled else { return }
            self.applyLyricsLookup(result, playingDuration: playingDuration)
        }
    }

    private func applyLyricsLookup(_ lookup: LyricsLookupResult, playingDuration: TimeInterval) {
        lastOfficialDuration = lookup.officialDuration
        recomputeTimeScaleIfNeeded(playingDuration: playingDuration > 10 ? playingDuration : track.duration, matchedViaAI: lookup.matchedViaAI)
        lyricsState = lookup.state
        updateActiveLyricIndex()
    }

    private func recomputeTimeScaleIfNeeded(playingDuration: TimeInterval, matchedViaAI: Bool = false) {
        guard let officialDuration = lastOfficialDuration,
              officialDuration > 10,
              playingDuration > 10 else {
            if activeTimeScale != 1.0 { activeTimeScale = 1.0 }
            return
        }
        let relativeDiff = abs(officialDuration - playingDuration) / officialDuration
        if relativeDiff >= 0.03 && relativeDiff <= 0.25 {
            let scale = officialDuration / playingDuration
            if abs(scale - activeTimeScale) > 0.005 {
                activeTimeScale = scale
                NSLog("WidgetPane: Auto time-stretch enabled (%.3fx, official=%.1fs, playing=%.1fs, ai=%@).",
                      scale, officialDuration, playingDuration, matchedViaAI ? "yes" : "no")
            }
        } else if activeTimeScale != 1.0 {
            activeTimeScale = 1.0
        }
    }

    private func updateActiveLyricIndex() {
        // Apple Music–style +0.15s anticipation + auto time-stretch + manual sync nudge
        let targetTime = max(0, (elapsedTime * activeTimeScale) + manualSyncOffset + 0.15)
        effectiveLyricsTime = targetTime

        guard case .synced(let lines) = lyricsState, !lines.isEmpty else {
            if activeLyricIndex != nil { activeLyricIndex = nil }
            return
        }

        var low = 0
        var high = lines.count - 1
        var match: Int?

        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= targetTime {
                match = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        if match != activeLyricIndex {
            activeLyricIndex = match
        }
    }

    // MARK: - Next Track Pre-fetch at 75% Progress

    private func maybePrefetchNextTrack() {
        guard track.duration > 10,
              elapsedTime / track.duration >= 0.75,
              prefetchedForSongKey != lastSongKey else {
            return
        }
        prefetchedForSongKey = lastSongKey

        let bundle = track.effectiveBundleIdentifier?.lowercased() ?? ""
        let service = self.lyricsService
        let smartEnabled = smartLyricsFinderEnabled
        prefetchQueue.async {
            guard let nextInfo = Self.queryUpcomingTrack(bundleHint: bundle) else { return }
            Task {
                await service.prefetchLyrics(
                    title: nextInfo.title,
                    artist: nextInfo.artist,
                    album: nextInfo.album,
                    duration: nextInfo.duration,
                    smartEnabled: smartEnabled
                )
            }
        }
    }

    private nonisolated static func queryUpcomingTrack(bundleHint: String) -> (title: String, artist: String, album: String, duration: TimeInterval)? {
        // AppleScript best-effort lookup for upcoming queue item in Apple Music / Spotify
        let scriptSource: String?
        if bundleHint.contains("com.apple.music") {
            scriptSource = """
            if application "Music" is running then
                tell application "Music"
                    try
                        set curIdx to index of current track
                        set nextTrk to track (curIdx + 1) of current playlist
                        return (name of nextTrk) & "|||" & (artist of nextTrk) & "|||" & (album of nextTrk) & "|||" & (duration of nextTrk as string)
                    end try
                end tell
            end if
            """
        } else {
            scriptSource = nil
        }

        guard let scriptSource,
              let script = NSAppleScript(source: scriptSource) else {
            return nil
        }

        var error: NSDictionary?
        let output = script.executeAndReturnError(&error)
        guard error == nil, let raw = output.stringValue else { return nil }

        let parts = raw.components(separatedBy: "|||")
        guard parts.count >= 2 else { return nil }
        let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let album = parts.count >= 3 ? parts[2].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let duration = parts.count >= 4 ? (Double(parts[3]) ?? 0) : 0
        guard !title.isEmpty else { return nil }
        return (title, artist, album, duration)
    }

    // MARK: - Helpers

    private func cachedAppIcon(for bundleID: String) -> NSImage? {
        if let cached = appIconCache[bundleID] {
            return cached
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        appIconCache[bundleID] = icon
        return icon
    }
}

private struct StreamSnapshot: Sendable {
    let track: NowPlayingTrack
    let rawElapsed: TimeInterval?
    let rawTimestamp: TimeInterval?
}

/// Strictly accessed on `parserQueue` to assemble NDJSON chunks and decode artwork off the main thread.
private final class StreamParser: @unchecked Sendable {
    private var lineBuffer = Data()
    private var mergedPayload: [String: Any] = [:]
    private var cachedBase64: String = ""
    private var cachedArtworkData: Data?

    private let isoFormatterWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let isoFormatterBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func reset() {
        lineBuffer.removeAll(keepingCapacity: true)
        mergedPayload.removeAll()
        cachedBase64 = ""
        cachedArtworkData = nil
    }

    func ingest(_ data: Data) -> [StreamSnapshot] {
        lineBuffer.append(data)
        let newline = Data([0x0A])
        var snapshots: [StreamSnapshot] = []

        while let range = lineBuffer.range(of: newline) {
            let lineData = lineBuffer.subdata(in: lineBuffer.startIndex..<range.lowerBound)
            lineBuffer.removeSubrange(lineBuffer.startIndex..<range.upperBound)
            guard !lineData.isEmpty else { continue }
            if let snapshot = parseLine(lineData) {
                snapshots.append(snapshot)
            }
        }
        return snapshots
    }

    private func parseLine(_ data: Data) -> StreamSnapshot? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let isDiff = (object["diff"] as? Bool) ?? false

        if let payload = object["payload"] as? [String: Any] {
            if isDiff {
                for (key, value) in payload {
                    if value is NSNull {
                        mergedPayload.removeValue(forKey: key)
                    } else {
                        mergedPayload[key] = value
                    }
                }
            } else {
                mergedPayload = payload
            }
        } else if object["payload"] is NSNull {
            mergedPayload = [:]
        } else if !isDiff {
            mergedPayload = object
        }

        let title = (mergedPayload["title"] as? String) ?? ""
        let artist = (mergedPayload["artist"] as? String) ?? ""
        let album = (mergedPayload["album"] as? String) ?? ""
        let bundleID = mergedPayload["bundleIdentifier"] as? String
        let parentBundleID = mergedPayload["parentApplicationBundleIdentifier"] as? String
        let mimeType = mergedPayload["artworkMimeType"] as? String

        let duration = Self.readSeconds(
            from: mergedPayload,
            microsKey: "durationMicros",
            secondsKey: "duration"
        ) ?? 0

        let rawElapsed = Self.readSeconds(
            from: mergedPayload,
            microsKey: "elapsedTimeMicros",
            secondsKey: "elapsedTime"
        )

        let rawTimestamp = readTimestampEpoch(from: mergedPayload)

        let playbackRate = (mergedPayload["playbackRate"] as? NSNumber)?.doubleValue ?? 0
        let playingFlag = mergedPayload["playing"] as? Bool
        let isPlaying = playingFlag ?? (playbackRate > 0)

        var artworkData: Data?
        if let base64 = mergedPayload["artworkData"] as? String, !base64.isEmpty {
            if base64 == cachedBase64 {
                artworkData = cachedArtworkData
            } else {
                let decoded = Data(base64Encoded: base64, options: .ignoreUnknownCharacters)
                cachedBase64 = base64
                cachedArtworkData = decoded
                artworkData = decoded
            }
        } else {
            cachedBase64 = ""
            cachedArtworkData = nil
        }

        let track = NowPlayingTrack(
            title: title,
            artist: artist,
            album: album,
            duration: max(0, duration),
            elapsedTime: max(0, rawElapsed ?? 0),
            playbackRate: playbackRate,
            isPlaying: isPlaying,
            bundleIdentifier: bundleID,
            parentBundleIdentifier: parentBundleID,
            artworkData: artworkData,
            artworkMimeType: mimeType
        )

        return StreamSnapshot(
            track: track,
            rawElapsed: rawElapsed,
            rawTimestamp: rawTimestamp
        )
    }

    private static func readSeconds(from dict: [String: Any], microsKey: String, secondsKey: String) -> TimeInterval? {
        if let micros = (dict[microsKey] as? NSNumber)?.doubleValue {
            return micros / 1_000_000.0
        }
        if let secs = (dict[secondsKey] as? NSNumber)?.doubleValue {
            return secs
        }
        return nil
    }

    private func readTimestampEpoch(from dict: [String: Any]) -> TimeInterval? {
        if let micros = (dict["timestampEpochMicros"] as? NSNumber)?.doubleValue {
            return micros / 1_000_000.0
        }
        if let epoch = (dict["timestamp"] as? NSNumber)?.doubleValue {
            return epoch
        }
        if let iso = dict["timestamp"] as? String {
            if let d = isoFormatterWithFractional.date(from: iso) {
                return d.timeIntervalSince1970
            }
            if let d = isoFormatterBasic.date(from: iso) {
                return d.timeIntervalSince1970
            }
        }
        return nil
    }
}
