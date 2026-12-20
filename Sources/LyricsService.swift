import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

actor LyricsService {
    private struct LRCLibRecord: Decodable, Sendable {
        let id: Int?
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private struct CleanedTrackInfo: Sendable, Decodable {
        let trackName: String
        let artistName: String
    }

    private struct LyricsOVHResponse: Decodable, Sendable {
        let lyrics: String?
    }

    private enum RacePriority: Int, Comparable, Sendable {
        case webFallback = 0
        case lrclibFallback = 1
        case syncedSearch = 2
        case syncedExact = 3
        static func < (lhs: RacePriority, rhs: RacePriority) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    private struct RaceCandidate: Sendable {
        let result: LyricsLookupResult
        let priority: RacePriority
    }

    private let session: URLSession
    private var cache: [String: LyricsLookupResult] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheEntries = 30
    private static let userAgent = "WidgetPane v2.1"

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.httpMaximumConnectionsPerHost = 8
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpAdditionalHeaders = [
            "User-Agent": Self.userAgent,
            "Accept": "application/json"
        ]
        self.session = URLSession(configuration: config)
    }

    func cachedLyrics(for songKey: String, smartEnabled: Bool) -> LyricsLookupResult? {
        let key = Self.cacheKey(for: songKey, smartEnabled: smartEnabled)
        guard let existing = cache[key] else { return nil }
        touchLRU(key: key)
        return existing
    }

    func prefetchLyrics(
        title: String,
        artist: String,
        album: String = "",
        duration: TimeInterval = 0,
        smartEnabled: Bool
    ) async {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let tempTrack = NowPlayingTrack(
            title: trimmedTitle,
            artist: artist.trimmingCharacters(in: .whitespacesAndNewlines),
            album: album.trimmingCharacters(in: .whitespacesAndNewlines),
            duration: duration
        )
        let key = Self.cacheKey(for: tempTrack.songKey, smartEnabled: smartEnabled)
        if cache[key] != nil {
            touchLRU(key: key)
            return
        }
        _ = await fetchLyrics(for: tempTrack, smartEnabled: smartEnabled)
    }

    private static func cacheKey(for songKey: String, smartEnabled: Bool) -> String {
        "\(songKey)|smart:\(smartEnabled ? 1 : 0)"
    }

    /// Fetches lyrics for `track`.
    /// - When `smartEnabled` is `false`: only queries LRCLIB with raw track/artist metadata.
    /// - When `smartEnabled` is `true`: tries raw LRCLIB first; on miss (or no synced hit), runs smart
    ///   regex cleanup + on-device `FoundationModels` (`SystemLanguageModel`) alias resolution in parallel,
    ///   then falls back to LRCLIB plain unsynced lyrics or `lyrics.ovh` web fallback.
    func fetchLyrics(for track: NowPlayingTrack, smartEnabled: Bool) async -> LyricsLookupResult {
        let key = Self.cacheKey(for: track.songKey, smartEnabled: smartEnabled)
        if let cached = cache[key] {
            touchLRU(key: key)
            return cached
        }

        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let album = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = track.duration

        guard !title.isEmpty else {
            return LyricsLookupResult(state: .idle, officialDuration: nil, matchedViaAI: false)
        }

        // Phase 1: Raw LRCLIB lookup (used in both Smart ON and Smart OFF modes)
        let rawWinner = await queryLRCLibCandidate(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            targetDuration: duration,
            matchedViaAI: false
        )

        if Task.isCancelled {
            return LyricsLookupResult(state: .idle, officialDuration: nil, matchedViaAI: false)
        }

        // When Smart AI Lyrics Finder is OFF, strictly return raw LRCLIB result or notFound.
        if !smartEnabled {
            let finalResult = rawWinner?.result
                ?? LyricsLookupResult(state: .notFound, officialDuration: nil, matchedViaAI: false)
            storeCache(finalResult, for: key)
            return finalResult
        }

        // Fast path: if raw LRCLIB already returned synced lyrics (or instrumental), return immediately.
        if let rawWinner {
            if rawWinner.priority >= .syncedSearch || rawWinner.result.state == .instrumental {
                storeCache(rawWinner.result, for: key)
                return rawWinner.result
            }
        }

        // Phase 2: Smart regex cleanup + on-device FoundationModels alias resolver
        var bestCandidate: RaceCandidate? = rawWinner
        let regexClean = Self.buildRegexCleanedCandidates(title: title, artist: artist)
        let aiAliases = await Self.resolveAliasesWithOnDeviceAI(title: title, artist: artist)

        if Task.isCancelled {
            return LyricsLookupResult(state: .idle, officialDuration: nil, matchedViaAI: false)
        }

        // Deduplicate candidates (skipping raw exact pair already queried)
        let rawSignature = "\(title.lowercased())|\(artist.lowercased())"
        var seen = Set<String>([rawSignature])
        var queries: [(info: CleanedTrackInfo, isAI: Bool)] = []

        for item in regexClean {
            let sig = "\(item.trackName.lowercased())|\(item.artistName.lowercased())"
            if !item.trackName.isEmpty && seen.insert(sig).inserted {
                queries.append((item, false))
            }
        }
        for item in aiAliases {
            let sig = "\(item.trackName.lowercased())|\(item.artistName.lowercased())"
            if !item.trackName.isEmpty && seen.insert(sig).inserted {
                queries.append((item, true))
            }
        }

        // Fire parallel LRCLIB lookups for cleaned titles & AI-generated aliases
        if !queries.isEmpty {
            let smartWinner = await withTaskGroup(of: RaceCandidate?.self, returning: RaceCandidate?.self) { group in
                for entry in queries {
                    group.addTask { [weak self] in
                        guard let self, !Task.isCancelled else { return nil }
                        return await self.queryLRCLibCandidate(
                            title: entry.info.trackName,
                            artist: entry.info.artistName,
                            album: "",
                            duration: 0,
                            targetDuration: duration,
                            matchedViaAI: entry.isAI
                        )
                    }
                }

                var localBest: RaceCandidate?
                for await candidate in group {
                    if Task.isCancelled {
                        group.cancelAll()
                        return nil
                    }
                    guard let candidate else { continue }
                    if candidate.priority == .syncedExact {
                        group.cancelAll()
                        return candidate
                    }
                    if localBest == nil || candidate.priority > localBest!.priority {
                        localBest = candidate
                    }
                }
                return localBest
            }

            if Task.isCancelled {
                return LyricsLookupResult(state: .idle, officialDuration: nil, matchedViaAI: false)
            }

            if let smartWinner, bestCandidate == nil || smartWinner.priority > bestCandidate!.priority {
                bestCandidate = smartWinner
            }
        }

        // Phase 3: If no synced lyrics yet, keep any LRCLIB plain unsynced lyrics;
        // otherwise fall back to lightweight web lyrics search (lyrics.ovh).
        if bestCandidate == nil {
            var webCandidates: [(info: CleanedTrackInfo, isAI: Bool)] = []
            if !artist.isEmpty {
                webCandidates.append((CleanedTrackInfo(trackName: title, artistName: artist), false))
            }
            webCandidates.append(contentsOf: queries.filter { !$0.info.artistName.isEmpty })

            if !webCandidates.isEmpty {
                let webWinner = await withTaskGroup(of: RaceCandidate?.self, returning: RaceCandidate?.self) { group in
                    for entry in webCandidates.prefix(4) {
                        group.addTask { [weak self] in
                            guard let self, !Task.isCancelled else { return nil }
                            guard let lines = await self.fetchLyricsOVH(title: entry.info.trackName, artist: entry.info.artistName) else {
                                return nil
                            }
                            return RaceCandidate(
                                result: LyricsLookupResult(
                                    state: .plain(lines),
                                    officialDuration: nil,
                                    matchedViaAI: entry.isAI
                                ),
                                priority: .webFallback
                            )
                        }
                    }

                    for await candidate in group {
                        if Task.isCancelled {
                            group.cancelAll()
                            return nil
                        }
                        if let candidate {
                            group.cancelAll()
                            return candidate
                        }
                    }
                    return nil
                }
                if let webWinner {
                    bestCandidate = webWinner
                }
            }
        }

        if Task.isCancelled {
            return LyricsLookupResult(state: .idle, officialDuration: nil, matchedViaAI: false)
        }

        let finalResult = bestCandidate?.result
            ?? LyricsLookupResult(state: .notFound, officialDuration: nil, matchedViaAI: false)

        storeCache(finalResult, for: key)
        return finalResult
    }

    private func queryLRCLibCandidate(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        targetDuration: TimeInterval,
        matchedViaAI: Bool
    ) async -> RaceCandidate? {
        await withTaskGroup(of: RaceCandidate?.self, returning: RaceCandidate?.self) { group in
            // Exact /api/get
            group.addTask { [weak self] in
                guard let self, !Task.isCancelled else { return nil }
                guard let record = await self.fetchExact(title: title, artist: artist, album: album, duration: duration),
                      let state = Self.stateFromRecord(record) else {
                    return nil
                }
                let isSynced: Bool = {
                    if case .synced = state { return true }
                    return false
                }()
                return RaceCandidate(
                    result: LyricsLookupResult(state: state, officialDuration: record.duration, matchedViaAI: matchedViaAI),
                    priority: isSynced ? .syncedExact : .lrclibFallback
                )
            }

            // /api/search
            group.addTask { [weak self] in
                guard let self, !Task.isCancelled else { return nil }
                let query = artist.isEmpty ? title : "\(artist) \(title)"
                let records = await self.fetchSearch(queryItems: [URLQueryItem(name: "q", value: query)])
                if let bestSynced = Self.bestMatch(in: records, targetDuration: targetDuration, requireSynced: true),
                   let state = Self.stateFromRecord(bestSynced) {
                    return RaceCandidate(
                        result: LyricsLookupResult(state: state, officialDuration: bestSynced.duration, matchedViaAI: matchedViaAI),
                        priority: .syncedSearch
                    )
                }
                if let bestAny = Self.bestMatch(in: records, targetDuration: targetDuration, requireSynced: false),
                   let state = Self.stateFromRecord(bestAny) {
                    return RaceCandidate(
                        result: LyricsLookupResult(state: state, officialDuration: bestAny.duration, matchedViaAI: matchedViaAI),
                        priority: .lrclibFallback
                    )
                }
                return nil
            }

            var best: RaceCandidate?
            for await candidate in group {
                if Task.isCancelled {
                    group.cancelAll()
                    return nil
                }
                guard let candidate else { continue }
                if candidate.priority == .syncedExact {
                    group.cancelAll()
                    return candidate
                }
                if best == nil || candidate.priority > best!.priority {
                    best = candidate
                }
            }
            return best
        }
    }

    // MARK: - On-Device FoundationModels Alias Resolver (macOS 26+)

    private static func resolveAliasesWithOnDeviceAI(title: String, artist: String) async -> [CleanedTrackInfo] {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { return [] }
            let instructions = """
            You are a music metadata resolver that converts messy YouTube, meme, or streaming titles into canonical song/artist pairs for LRCLIB lyrics lookup.
            1. Strip filler words like "full song", "full video", "lyrics", "official", "official video", "official audio", "mv", "audio", "hd", "4k", "(Slowed + Reverb)", "(Sped Up)", "(Nightcore)", "(Live)", "- Topic", "VEVO", and featuring tags.
            2. If the title is a nickname, meme name, english alias, or romanization of a well-known song (especially C-pop/K-pop/J-pop), include its original canonical title and artist (for example: "Super idol full song" -> "热爱105°C的你" by "A Si", and "Super Idol" by "De Xian Rong").
            Respond ONLY with a valid JSON array of up to 4 objects (no markdown, no explanation):
            [{"trackName":"...","artistName":"..."}]
            """
            let prompt = "Raw title: \"\(title)\"\nRaw artist: \"\(artist)\""
            do {
                let session = LanguageModelSession(model: .default, instructions: instructions)
                let response = try await session.respond(to: prompt)
                return extractAliasesJSON(from: response.content)
            } catch {
                NSLog("WidgetPane: On-device AI alias resolution failed: %@", error.localizedDescription)
                return []
            }
        }
        #endif
        return []
    }

    private static func extractAliasesJSON(from raw: String) -> [CleanedTrackInfo] {
        // Prefer JSON array
        if let start = raw.firstIndex(of: "["),
           let end = raw.lastIndex(of: "]"),
           start < end,
           let data = String(raw[start...end]).data(using: .utf8),
           let list = try? JSONDecoder().decode([CleanedTrackInfo].self, from: data) {
            return list
                .map {
                    CleanedTrackInfo(
                        trackName: $0.trackName.trimmingCharacters(in: .whitespacesAndNewlines),
                        artistName: $0.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
                .filter { !$0.trackName.isEmpty }
        }
        // Fallback: single JSON object
        if let start = raw.firstIndex(of: "{"),
           let end = raw.lastIndex(of: "}"),
           start < end,
           let data = String(raw[start...end]).data(using: .utf8),
           let single = try? JSONDecoder().decode(CleanedTrackInfo.self, from: data) {
            let t = single.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
            let a = single.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty {
                return [CleanedTrackInfo(trackName: t, artistName: a)]
            }
        }
        return []
    }

    private static func buildRegexCleanedCandidates(title: String, artist: String) -> [CleanedTrackInfo] {
        let cleanedTitle = cleanTitle(title)
        let cleanedArtist = cleanArtist(artist)
        var candidates: [CleanedTrackInfo] = []

        if !cleanedTitle.isEmpty {
            candidates.append(CleanedTrackInfo(trackName: cleanedTitle, artistName: cleanedArtist))
            // Also try title-only when artist looks like a YouTube channel or didn't match
            if !cleanedArtist.isEmpty {
                candidates.append(CleanedTrackInfo(trackName: cleanedTitle, artistName: ""))
            }
        }

        // If the title itself contains "Artist - Song", split it as an extra candidate
        let separators = [" - ", " – ", " — "]
        for sep in separators {
            if let range = cleanedTitle.range(of: sep) {
                let left = String(cleanedTitle[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(cleanedTitle[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty && !right.isEmpty {
                    candidates.append(CleanedTrackInfo(trackName: right, artistName: left))
                    candidates.append(CleanedTrackInfo(trackName: left, artistName: right))
                }
                break
            }
        }

        return candidates
    }

    // MARK: - In-RAM LRU Cache (30 tracks)

    private func touchLRU(key: String) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cacheOrder.append(key)
    }

    private func storeCache(_ result: LyricsLookupResult, for key: String) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cacheOrder.append(key)
        cache[key] = result
        while cacheOrder.count > maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    // MARK: - Network Requests

    private func fetchExact(title: String, artist: String, album: String, duration: TimeInterval) async -> LRCLibRecord? {
        guard var components = URLComponents(string: "https://lrclib.net/api/get") else { return nil }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "track_name", value: title)
        ]
        if !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        if !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if duration > 1 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        components.queryItems = items
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(LRCLibRecord.self, from: data)
        } catch {
            return nil
        }
    }

    private func fetchSearch(queryItems: [URLQueryItem]) async -> [LRCLibRecord] {
        guard var components = URLComponents(string: "https://lrclib.net/api/search") else { return [] }
        components.queryItems = queryItems
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return []
            }
            return try JSONDecoder().decode([LRCLibRecord].self, from: data)
        } catch {
            return []
        }
    }

    private func fetchLyricsOVH(title: String, artist: String) async -> [String]? {
        let encodedArtist = artist.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? artist
        let encodedTitle = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
        guard let url = URL(string: "https://api.lyrics.ovh/v1/\(encodedArtist)/\(encodedTitle)") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return nil
            }
            let decoded = try JSONDecoder().decode(LyricsOVHResponse.self, from: data)
            guard let raw = decoded.lyrics else { return nil }
            let lines = raw
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return lines.isEmpty ? nil : lines
        } catch {
            return nil
        }
    }

    private static func stateFromRecord(_ record: LRCLibRecord) -> LyricsState? {
        if let synced = record.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = Self.parseLRC(synced)
            if !parsed.isEmpty {
                return .synced(parsed)
            }
        }
        if record.instrumental == true {
            return .instrumental
        }
        if let plain = record.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !lines.isEmpty {
                return .plain(lines)
            }
        }
        return nil
    }

    private static func bestMatch(in records: [LRCLibRecord], targetDuration: TimeInterval, requireSynced: Bool) -> LRCLibRecord? {
        let candidates = records.filter { record in
            if requireSynced {
                guard let synced = record.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return false
                }
                return true
            } else {
                return (record.instrumental == true)
                    || !(record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                    || !(record.syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            }
        }
        guard !candidates.isEmpty else { return nil }
        guard targetDuration > 1 else { return candidates.first }

        return candidates.min { lhs, rhs in
            let lDiff = abs((lhs.duration ?? targetDuration) - targetDuration)
            let rDiff = abs((rhs.duration ?? targetDuration) - targetDuration)
            return lDiff < rDiff
        }
    }

    // MARK: - LRC Parser

    static func parseLRC(_ raw: String) -> [LyricLine] {
        var offsetSeconds: TimeInterval = 0
        var entries: [(time: TimeInterval, text: String)] = []

        let tagPattern = #"\[([^\]]+)\]"#
        guard let tagRegex = try? NSRegularExpression(pattern: tagPattern) else { return [] }

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let nsLine = line as NSString
            let matches = tagRegex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            var timestamps: [TimeInterval] = []
            var lastTagEnd = 0

            for match in matches {
                let tagRange = match.range(at: 1)
                let content = nsLine.substring(with: tagRange).trimmingCharacters(in: .whitespaces)

                if let time = parseTimestamp(content) {
                    timestamps.append(time)
                    lastTagEnd = max(lastTagEnd, match.range.location + match.range.length)
                } else if let offsetMs = parseOffsetTag(content) {
                    offsetSeconds = offsetMs / 1000.0
                }
            }

            if timestamps.isEmpty { continue }

            let lyricText = nsLine
                .substring(from: min(lastTagEnd, nsLine.length))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            for time in timestamps {
                let adjusted = max(0, time - offsetSeconds)
                entries.append((time: adjusted, text: lyricText.isEmpty ? "♪" : lyricText))
            }
        }

        entries.sort { $0.time < $1.time }
        return entries.enumerated().map { idx, item in
            LyricLine(id: idx, time: item.time, text: item.text)
        }
    }

    private static func parseTimestamp(_ content: String) -> TimeInterval? {
        let pattern = #"^(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: content, range: NSRange(location: 0, length: (content as NSString).length)) else {
            return nil
        }

        let ns = content as NSString
        guard let minutes = Double(ns.substring(with: match.range(at: 1))),
              let seconds = Double(ns.substring(with: match.range(at: 2))) else {
            return nil
        }

        var fraction: Double = 0
        if match.range(at: 3).location != NSNotFound {
            let fracStr = ns.substring(with: match.range(at: 3))
            if let fracVal = Double(fracStr) {
                fraction = fracVal / pow(10.0, Double(fracStr.count))
            }
        }

        return minutes * 60.0 + seconds + fraction
    }

    private static func parseOffsetTag(_ content: String) -> Double? {
        let lower = content.lowercased()
        guard lower.hasPrefix("offset:") else { return nil }
        let value = lower.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces)
        return Double(value)
    }

    // MARK: - Deterministic Regex Fork/Remix Cleaner

    private static func cleanTitle(_ title: String) -> String {
        var result = title
        let patterns = [
            // Parenthetical or bracketed clutter
            #"\s*[\(\[]\s*(?:full\s*(?:song|video|audio|version)|official\s*(?:music\s*)?(?:video|audio|lyric\s*video|lyrics?|mv)|lyric\s*video|lyrics?|audio|visualizer|hd|4k|hq|mv|remastered(?:\s*\d{4})?|explicit|clean|live|mono|stereo|slowed(?:\s*(?:\+|&|and)\s*reverb)?|sped\s*up|speed\s*up|nightcore|daycore|8d\s*audio|bass\s*boosted|tiktok\s*version|karaoke|instrumental|acoustic(?:\s*version)?|[^)\]]*\bremix\b[^)\]]*|[^)\]]*\bflip\b[^)\]]*|[^)\]]*\bbootleg\b[^)\]]*)[^\)\]]*[\)\]]"#,
            #"\s*[\(\[]\s*(?:feat\.?|ft\.?|featuring)\s+[^\)\]]+[\)\]]"#,
            #"\s+[-|–—]\s+(?:full\s*(?:song|video|audio|version)|official\s*(?:music\s*)?(?:video|audio|mv)|lyrics?|slowed(?:\s*(?:\+|&|and)\s*reverb)?|sped\s*up|speed\s*up|nightcore|remastered(?:\s*\d{4})?|single\s*version|radio\s*edit|acoustic(?:\s*version)?|live.*|.*remix.*)$"#,
            #"\s*\|.*$"#,
            // Bare inline / trailing YouTube filler phrases (e.g., "Super idol full song")
            #"\s*\b(?:full\s+(?:song|video|audio|version|track|lyrics?)|official\s+(?:music\s+)?(?:video|audio|lyric\s+video|lyrics?|mv)|lyric\s+video|lyrics?\s+video|music\s+video|audio\s+only|with\s+lyrics|slowed\s*(?:\+|&|and)\s*reverb|sped\s+up|speed\s+up|bass\s+boosted|radio\s+edit|clean\s+version|explicit\s+version|original\s+mix)\b\s*"#,
            #"\s+\b(?:lyrics?|official|mv|visualizer|audio|nightcore|hd|4k|hq)\b(?=\s*$)"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (result as NSString).length)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: " ")
            }
        }
        // Collapse repeated whitespace left behind after stripping filler words
        result = result.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—|:")))
    }

    private static func cleanArtist(_ artist: String) -> String {
        var result = artist
        let patterns = [
            #"\s*-\s*Topic$"#,
            #"\s+VEVO$"#,
            #"\s+Official$"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (result as NSString).length)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
            }
        }
        if let range = result.range(of: " feat. ", options: .caseInsensitive) {
            result = String(result[..<range.lowerBound])
        } else if let range = result.range(of: " ft. ", options: .caseInsensitive) {
            result = String(result[..<range.lowerBound])
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
