import Foundation
import AppKit
import Combine
import Network
import Security
import CommonCrypto

// MARK: - Synced Models

struct SyncedCalendarEvent: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date?
    let isAllDay: Bool
    let location: String
    let source: String // "Google", "ICS", "Apple"

    var formattedTime: String {
        let cal = Calendar.current
        if isAllDay {
            if cal.isDateInToday(startDate) { return "All Day • Today" }
            if cal.isDateInTomorrow(startDate) { return "All Day • Tomorrow" }
            return Self.dayOnlyFormatter.string(from: startDate) + " • All Day"
        }
        if cal.isDateInToday(startDate) {
            return Self.timeFormatter.string(from: startDate)
        }
        if cal.isDateInTomorrow(startDate) {
            return "Tomorrow " + Self.timeFormatter.string(from: startDate)
        }
        return Self.dayTimeFormatter.string(from: startDate)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d • h:mm a"
        return f
    }()

    private static let dayOnlyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d"
        return f
    }()
}

struct GoogleTaskItem: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var isCompleted: Bool
    var dueDate: Date?
    var notes: String
    var isGoogleSynced: Bool
}

// MARK: - Keychain Token Storage

private struct GoogleOAuthTokenBundle: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var accountEmail: String?
}

private enum GoogleKeychainStore {
    private static let service = "com.widgetpane.google.oauth"
    private static let account = "primary-google-account"

    static func save(_ bundle: GoogleOAuthTokenBundle) {
        guard let data = try? JSONEncoder().encode(bundle) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func load() -> GoogleOAuthTokenBundle? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(GoogleOAuthTokenBundle.self, from: data)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Google Integration Service (OAuth2 Loopback + Keychain + ICS + Tasks + Calendar)

@MainActor
final class GoogleIntegrationService: ObservableObject {
    static let shared = GoogleIntegrationService()

    private enum Keys {
        static let clientID = "google.oauth.clientID"
        static let clientSecret = "google.oauth.clientSecret"
        static let icsFeedURL = "google.calendar.icsFeedURL"
        static let localTasks = "widgetpane.todo.localTasks.v1"
        static let importedICSContent = "google.calendar.importedICSContent"
    }

    private let defaults: UserDefaults

    @Published var clientID: String {
        didSet { defaults.set(clientID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.clientID) }
    }

    @Published var clientSecret: String {
        didSet { defaults.set(clientSecret.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.clientSecret) }
    }

    @Published var icsFeedURL: String {
        didSet { defaults.set(icsFeedURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.icsFeedURL) }
    }

    @Published private(set) var isSignedIn: Bool = false
    @Published private(set) var accountEmail: String = ""
    @Published private(set) var isAuthenticating: Bool = false
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var statusMessage: String = ""
    @Published private(set) var lastSyncDate: Date?

    @Published private(set) var tasks: [GoogleTaskItem] = []
    @Published private(set) var googleCalendarEvents: [SyncedCalendarEvent] = []
    @Published private(set) var icsCalendarEvents: [SyncedCalendarEvent] = []

    var onCalendarEventsUpdated: (() -> Void)?

    private var tokenBundle: GoogleOAuthTokenBundle?
    private var activeListener: NWListener?
    private var syncTimer: Timer?
    private var localTasksCache: [GoogleTaskItem] = []

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.clientID = defaults.string(forKey: Keys.clientID) ?? ""
        self.clientSecret = defaults.string(forKey: Keys.clientSecret) ?? ""
        self.icsFeedURL = defaults.string(forKey: Keys.icsFeedURL) ?? ""

        loadLocalTasks()
        if let saved = GoogleKeychainStore.load() {
            self.tokenBundle = saved
            self.isSignedIn = true
            self.accountEmail = saved.accountEmail ?? "Google Account"
        } else {
            self.tasks = localTasksCache
        }

        if let cachedICS = defaults.string(forKey: Keys.importedICSContent), !cachedICS.isEmpty {
            self.icsCalendarEvents = Self.parseICS(cachedICS, source: "ICS")
        }
    }

    func start() {
        syncAll()
        if syncTimer == nil {
            let t = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncAll()
                }
            }
            t.tolerance = 20
            RunLoop.main.add(t, forMode: .common)
            syncTimer = t
        }
    }

    func stop() {
        syncTimer?.invalidate()
        syncTimer = nil
        activeListener?.cancel()
        activeListener = nil
    }

    func syncAll() {
        Task { @MainActor in
            isSyncing = true
            defer {
                isSyncing = false
                lastSyncDate = Date()
                onCalendarEventsUpdated?()
            }
            if isSignedIn {
                await fetchGoogleTasks()
                await fetchGoogleCalendarEvents()
            }
            if !icsFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                await refreshICSFeed()
            }
        }
    }

    // MARK: - Local Tasks Persistence (Used when Google isn't connected)

    private func loadLocalTasks() {
        if let data = defaults.data(forKey: Keys.localTasks),
           let decoded = try? JSONDecoder().decode([GoogleTaskItem].self, from: data),
           !decoded.isEmpty {
            localTasksCache = decoded
            return
        }
        localTasksCache = [
            GoogleTaskItem(id: "local-1", title: "Arrange desktop widgets on 7-size grid", isCompleted: false, dueDate: nil, notes: "", isGoogleSynced: false),
            GoogleTaskItem(id: "local-2", title: "Review today's calendar & priorities", isCompleted: false, dueDate: nil, notes: "", isGoogleSynced: false),
            GoogleTaskItem(id: "local-3", title: "Complete 2 Pomodoro focus blocks", isCompleted: false, dueDate: nil, notes: "", isGoogleSynced: false),
            GoogleTaskItem(id: "local-4", title: "Connect Google Tasks in Settings", isCompleted: false, dueDate: nil, notes: "", isGoogleSynced: false)
        ]
    }

    private func saveLocalTasks() {
        if let data = try? JSONEncoder().encode(localTasksCache) {
            defaults.set(data, forKey: Keys.localTasks)
        }
    }

    // MARK: - OAuth2 PKCE + Loopback Authentication

    func beginGoogleSignIn() {
        let cid = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            statusMessage = "Enter your Google OAuth Client ID first (Desktop App client in Google Cloud Console)."
            return
        }

        activeListener?.cancel()
        activeListener = nil
        isAuthenticating = true
        statusMessage = "Starting local OAuth callback listener…"

        let verifier = Self.randomURLSafeString(byteCount: 48)
        let challenge = Self.sha256Base64URL(verifier)
        let state = Self.randomURLSafeString(byteCount: 16)

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params, on: .any)
            self.activeListener = listener

            listener.stateUpdateHandler = { [weak self] newState in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch newState {
                    case .ready:
                        guard let port = listener.port?.rawValue else {
                            self.isAuthenticating = false
                            self.statusMessage = "Could not allocate loopback port."
                            return
                        }
                        let redirectURI = "http://127.0.0.1:\(port)/oauth2callback"
                        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
                        comps.queryItems = [
                            URLQueryItem(name: "client_id", value: cid),
                            URLQueryItem(name: "redirect_uri", value: redirectURI),
                            URLQueryItem(name: "response_type", value: "code"),
                            URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/tasks https://www.googleapis.com/auth/calendar.readonly https://www.googleapis.com/auth/userinfo.email"),
                            URLQueryItem(name: "code_challenge", value: challenge),
                            URLQueryItem(name: "code_challenge_method", value: "S256"),
                            URLQueryItem(name: "access_type", value: "offline"),
                            URLQueryItem(name: "prompt", value: "consent"),
                            URLQueryItem(name: "state", value: state)
                        ]
                        if let authURL = comps.url {
                            self.statusMessage = "Waiting for Google sign-in in your browser…"
                            NSWorkspace.shared.open(authURL)
                        }
                    case .failed(let err):
                        self.isAuthenticating = false
                        self.statusMessage = "OAuth listener failed: \(err.localizedDescription)"
                    default:
                        break
                    }
                }
            }

            listener.newConnectionHandler = { [weak self] conn in
                conn.start(queue: .global(qos: .userInitiated))
                conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
                    let reqText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let firstLine = reqText.components(separatedBy: "\r\n").first ?? ""
                    let pathPart = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                    let port = listener.port?.rawValue ?? 0
                    let redirectURI = "http://127.0.0.1:\(port)/oauth2callback"

                    let html: String
                    var authCode: String?
                    var authError: String?

                    if let url = URL(string: "http://127.0.0.1\(pathPart)"),
                       let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
                        let returnedState = items.first(where: { $0.name == "state" })?.value
                        if let err = items.first(where: { $0.name == "error" })?.value {
                            authError = err
                        } else if returnedState != state {
                            authError = "State mismatch"
                        } else {
                            authCode = items.first(where: { $0.name == "code" })?.value
                        }
                    }

                    if authCode != nil {
                        html = """
                        <html><body style="font-family:-apple-system,sans-serif;background:#0d1321;color:#fff;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;">
                        <div style="text-align:center;padding:32px;border-radius:18px;background:rgba(255,255,255,0.08);border:1px solid rgba(255,255,255,0.18);">
                        <h2>Connected to WidgetPane</h2>
                        <p style="opacity:0.75;">Google Tasks &amp; Google Calendar are now linked. You may close this browser tab.</p>
                        </div></body></html>
                        """
                    } else {
                        html = """
                        <html><body style="font-family:-apple-system,sans-serif;background:#1a0d12;color:#fff;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;">
                        <div style="text-align:center;padding:32px;border-radius:18px;background:rgba(255,255,255,0.08);">
                        <h2>Sign-In Cancelled</h2>
                        <p style="opacity:0.75;">\(authError ?? "Authorization was not completed.")</p>
                        </div></body></html>
                        """
                    }

                    let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\nContent-Length: \(html.utf8.count)\r\n\r\n\(html)"
                    conn.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                        conn.cancel()
                    })

                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.activeListener?.cancel()
                        self.activeListener = nil
                        if let code = authCode {
                            await self.exchangeCodeForTokens(code: code, verifier: verifier, redirectURI: redirectURI)
                        } else {
                            self.isAuthenticating = false
                            self.statusMessage = "Google sign-in failed: \(authError ?? "cancelled")"
                        }
                    }
                }
            }

            listener.start(queue: .global(qos: .userInitiated))
        } catch {
            isAuthenticating = false
            statusMessage = "Unable to start OAuth listener: \(error.localizedDescription)"
        }
    }

    func cancelSignIn() {
        activeListener?.cancel()
        activeListener = nil
        isAuthenticating = false
        statusMessage = "Sign-in cancelled."
    }

    func signOut() {
        GoogleKeychainStore.clear()
        tokenBundle = nil
        isSignedIn = false
        accountEmail = ""
        googleCalendarEvents = []
        tasks = localTasksCache
        statusMessage = "Signed out of Google Account."
        onCalendarEventsUpdated?()
    }

    private func exchangeCodeForTokens(code: String, verifier: String, redirectURI: String) async {
        statusMessage = "Exchanging authorization code…"
        let cid = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var bodyItems: [URLQueryItem] = [
            URLQueryItem(name: "client_id", value: cid),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "code_verifier", value: verifier),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI)
        ]
        if !secret.isEmpty {
            bodyItems.append(URLQueryItem(name: "client_secret", value: secret))
        }
        var comps = URLComponents()
        comps.queryItems = bodyItems
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let codeStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(codeStatus),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let accessToken = json["access_token"] as? String else {
                let errBody = String(data: data, encoding: .utf8) ?? "HTTP \(codeStatus)"
                isAuthenticating = false
                statusMessage = "Token exchange failed: \(errBody.prefix(120))"
                return
            }

            let refreshToken = json["refresh_token"] as? String
            let expiresIn = (json["expires_in"] as? Double) ?? 3500
            let email = await fetchAccountEmail(accessToken: accessToken)

            let bundle = GoogleOAuthTokenBundle(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: Date().addingTimeInterval(max(60, expiresIn - 60)),
                accountEmail: email
            )
            GoogleKeychainStore.save(bundle)
            self.tokenBundle = bundle
            self.isSignedIn = true
            self.accountEmail = email ?? "Google Account"
            self.isAuthenticating = false
            self.statusMessage = "Connected as \(self.accountEmail)"
            DiagnosticsLogger.shared.log("GOOGLE", "Signed in as \(self.accountEmail)")
            syncAll()
        } catch {
            isAuthenticating = false
            statusMessage = "OAuth request error: \(error.localizedDescription)"
        }
    }

    private func validAccessToken() async -> String? {
        guard var bundle = tokenBundle else { return nil }
        if bundle.expiresAt > Date().addingTimeInterval(30) {
            return bundle.accessToken
        }
        guard let refreshToken = bundle.refreshToken, !refreshToken.isEmpty else {
            return bundle.accessToken
        }
        let cid = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else { return bundle.accessToken }

        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var items = [
            URLQueryItem(name: "client_id", value: cid),
            URLQueryItem(name: "refresh_token", value: refreshToken),
            URLQueryItem(name: "grant_type", value: "refresh_token")
        ]
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        if !secret.isEmpty {
            items.append(URLQueryItem(name: "client_secret", value: secret))
        }
        var comps = URLComponents()
        comps.queryItems = items
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)

        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let newToken = json["access_token"] as? String {
            let expiresIn = (json["expires_in"] as? Double) ?? 3500
            bundle.accessToken = newToken
            bundle.expiresAt = Date().addingTimeInterval(max(60, expiresIn - 60))
            self.tokenBundle = bundle
            GoogleKeychainStore.save(bundle)
            return newToken
        }
        return bundle.accessToken
    }

    private func fetchAccountEmail(accessToken: String) async -> String? {
        var req = URLRequest(url: URL(string: "https://www.googleapis.com/oauth2/v2/userinfo")!)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let email = json["email"] as? String {
            return email
        }
        return nil
    }

    // MARK: - Google Tasks Sync & Mutations

    func fetchGoogleTasks() async {
        guard let token = await validAccessToken() else { return }
        var req = URLRequest(url: URL(string: "https://tasks.googleapis.com/tasks/v1/lists/@default/tasks?showCompleted=true&showHidden=false&maxResults=40")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 10

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                statusMessage = "Google Tasks sync HTTP \(status)"
                return
            }
            let items = (json["items"] as? [[String: Any]]) ?? []
            let iso = ISO8601DateFormatter()
            let parsed: [GoogleTaskItem] = items.compactMap { item in
                guard let id = item["id"] as? String,
                      let title = item["title"] as? String,
                      !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return nil
                }
                let completed = (item["status"] as? String) == "completed"
                let dueStr = item["due"] as? String
                let due = dueStr.flatMap { iso.date(from: $0) }
                let notes = item["notes"] as? String ?? ""
                return GoogleTaskItem(id: id, title: title, isCompleted: completed, dueDate: due, notes: notes, isGoogleSynced: true)
            }
            self.tasks = parsed
            DiagnosticsLogger.shared.log("GOOGLE", "Synced \(parsed.count) Google Tasks")
        } catch {
            statusMessage = "Google Tasks sync error: \(error.localizedDescription)"
        }
    }

    func toggleTask(_ item: GoogleTaskItem) {
        guard let idx = tasks.firstIndex(where: { $0.id == item.id }) else { return }
        let newCompleted = !tasks[idx].isCompleted
        tasks[idx].isCompleted = newCompleted

        if !isSignedIn || !item.isGoogleSynced {
            localTasksCache = tasks
            saveLocalTasks()
            return
        }

        Task { @MainActor in
            guard let token = await validAccessToken(),
                  let url = URL(string: "https://tasks.googleapis.com/tasks/v1/lists/@default/tasks/\(item.id)") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var payload: [String: Any] = ["status": newCompleted ? "completed" : "needsAction"]
            if !newCompleted {
                payload["completed"] = NSNull()
            }
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    func addTask(title rawTitle: String) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }

        if !isSignedIn {
            let newItem = GoogleTaskItem(
                id: "local-\(UUID().uuidString.prefix(8))",
                title: title,
                isCompleted: false,
                dueDate: nil,
                notes: "",
                isGoogleSynced: false
            )
            tasks.insert(newItem, at: 0)
            localTasksCache = tasks
            saveLocalTasks()
            return
        }

        let tempID = "pending-\(UUID().uuidString.prefix(8))"
        let optimistic = GoogleTaskItem(id: tempID, title: title, isCompleted: false, dueDate: nil, notes: "", isGoogleSynced: true)
        tasks.insert(optimistic, at: 0)

        Task { @MainActor in
            guard let token = await validAccessToken(),
                  let url = URL(string: "https://tasks.googleapis.com/tasks/v1/lists/@default/tasks") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["title": title])
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let st = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(st),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let realID = json["id"] as? String {
                if let idx = self.tasks.firstIndex(where: { $0.id == tempID }) {
                    self.tasks[idx] = GoogleTaskItem(id: realID, title: title, isCompleted: false, dueDate: nil, notes: "", isGoogleSynced: true)
                }
            }
        }
    }

    func deleteTask(_ item: GoogleTaskItem) {
        tasks.removeAll { $0.id == item.id }
        if !isSignedIn || !item.isGoogleSynced {
            localTasksCache = tasks
            saveLocalTasks()
            return
        }
        Task { @MainActor in
            guard let token = await validAccessToken(),
                  let url = URL(string: "https://tasks.googleapis.com/tasks/v1/lists/@default/tasks/\(item.id)") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    // MARK: - Google Calendar API Sync

    func fetchGoogleCalendarEvents() async {
        guard let token = await validAccessToken() else { return }
        let iso = ISO8601DateFormatter()
        let now = Date()
        let timeMin = iso.string(from: now)
        let timeMax = iso.string(from: now.addingTimeInterval(90 * 24 * 3600))

        var comps = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/primary/events")!
        comps.queryItems = [
            URLQueryItem(name: "timeMin", value: timeMin),
            URLQueryItem(name: "timeMax", value: timeMax),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "30")
        ]
        guard let url = comps.url else { return }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 10

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                statusMessage = "Google Calendar sync HTTP \(status)"
                return
            }
            let items = (json["items"] as? [[String: Any]]) ?? []
            let dayFmt = DateFormatter()
            dayFmt.dateFormat = "yyyy-MM-dd"
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

            let parsed: [SyncedCalendarEvent] = items.compactMap { item in
                guard let id = item["id"] as? String else { return nil }
                let title = (item["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanTitle = (title?.isEmpty == false) ? title! : "Untitled Event"
                let location = item["location"] as? String ?? ""
                guard let startObj = item["start"] as? [String: Any] else { return nil }

                var startDate: Date?
                var isAllDay = false
                if let dt = startObj["dateTime"] as? String {
                    startDate = iso.date(from: dt) ?? isoFrac.date(from: dt)
                } else if let d = startObj["date"] as? String {
                    startDate = dayFmt.date(from: d)
                    isAllDay = true
                }
                guard let start = startDate else { return nil }

                var endDate: Date?
                if let endObj = item["end"] as? [String: Any] {
                    if let dt = endObj["dateTime"] as? String {
                        endDate = iso.date(from: dt) ?? isoFrac.date(from: dt)
                    } else if let d = endObj["date"] as? String {
                        endDate = dayFmt.date(from: d)
                    }
                }

                return SyncedCalendarEvent(
                    id: "gcal-\(id)",
                    title: cleanTitle,
                    startDate: start,
                    endDate: endDate,
                    isAllDay: isAllDay,
                    location: location,
                    source: "Google"
                )
            }
            self.googleCalendarEvents = parsed.sorted { $0.startDate < $1.startDate }
            DiagnosticsLogger.shared.log("GOOGLE", "Synced \(parsed.count) Google Calendar events")
        } catch {
            statusMessage = "Google Calendar sync error: \(error.localizedDescription)"
        }
    }

    // MARK: - Zero-Setup Google Calendar Private .ics URL & Local .ics File Import

    func refreshICSFeed() async {
        let trimmed = icsFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return }

        var req = URLRequest(url: url)
        req.setValue("WidgetPane/2.1 (macOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let st = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(st), let text = String(data: data, encoding: .utf8) else {
                statusMessage = "ICS feed error (HTTP \(st))"
                return
            }
            let events = Self.parseICS(text, source: "Google")
            self.icsCalendarEvents = events
            defaults.set(text, forKey: Keys.importedICSContent)
            statusMessage = "Synced \(events.count) upcoming events from .ics feed"
            onCalendarEventsUpdated?()
        } catch {
            statusMessage = "ICS feed error: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func importICSFile(from url: URL) -> Int {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            statusMessage = "Could not read .ics file"
            return 0
        }
        let events = Self.parseICS(text, source: "ICS")
        self.icsCalendarEvents = events
        defaults.set(text, forKey: Keys.importedICSContent)
        statusMessage = "Imported \(events.count) upcoming events from \(url.lastPathComponent)"
        onCalendarEventsUpdated?()
        return events.count
    }

    func clearICSFeed() {
        icsFeedURL = ""
        icsCalendarEvents = []
        defaults.removeObject(forKey: Keys.importedICSContent)
        statusMessage = "Cleared .ics calendar feed."
        onCalendarEventsUpdated?()
    }

    // MARK: - RFC 5545 .ics Parser

    static func parseICS(_ raw: String, source: String) -> [SyncedCalendarEvent] {
        // Unfold RFC 5545 continuation lines (CRLF/LF followed by space or tab)
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")

        let lines = normalized.components(separatedBy: "\n")
        var events: [SyncedCalendarEvent] = []
        var inEvent = false
        var uid = ""
        var summary = ""
        var location = ""
        var startDate: Date?
        var endDate: Date?
        var isAllDay = false
        let now = Date().addingTimeInterval(-3600) // include events started within the last hour

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "BEGIN:VEVENT" {
                inEvent = true
                uid = ""
                summary = ""
                location = ""
                startDate = nil
                endDate = nil
                isAllDay = false
                continue
            }
            if trimmed == "END:VEVENT" {
                if inEvent, let start = startDate, !summary.isEmpty {
                    let effectiveEnd = endDate ?? start.addingTimeInterval(isAllDay ? 86400 : 3600)
                    if effectiveEnd >= now {
                        events.append(SyncedCalendarEvent(
                            id: "ics-\(uid.isEmpty ? UUID().uuidString : uid)-\(Int(start.timeIntervalSince1970))",
                            title: unescapeICS(summary),
                            startDate: start,
                            endDate: endDate,
                            isAllDay: isAllDay,
                            location: unescapeICS(location),
                            source: source
                        ))
                    }
                }
                inEvent = false
                continue
            }
            guard inEvent, let colonIdx = line.firstIndex(of: ":") else { continue }
            let propPart = String(line[..<colonIdx])
            let valPart = String(line[line.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
            let propName = propPart.split(separator: ";").first.map(String.init)?.uppercased() ?? ""

            switch propName {
            case "UID":
                uid = valPart
            case "SUMMARY":
                summary = valPart
            case "LOCATION":
                location = valPart
            case "DTSTART":
                let parsed = parseICSDate(propPart: propPart, value: valPart)
                startDate = parsed.date
                isAllDay = parsed.isAllDay
            case "DTEND":
                endDate = parseICSDate(propPart: propPart, value: valPart).date
            default:
                break
            }
        }

        return events.sorted { $0.startDate < $1.startDate }
    }

    private static func parseICSDate(propPart: String, value: String) -> (date: Date?, isAllDay: Bool) {
        let upper = propPart.uppercased()
        // All-day date: YYYYMMDD
        if upper.contains("VALUE=DATE") || value.count == 8 {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = .current
            df.dateFormat = "yyyyMMdd"
            return (df.date(from: String(value.prefix(8))), true)
        }

        // Date-time: YYYYMMDDTHHMMSS[Z]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        if value.hasSuffix("Z") {
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return (df.date(from: value), false)
        }
        // Check TZID parameter
        if let tzRange = propPart.range(of: "TZID=", options: .caseInsensitive) {
            let after = propPart[tzRange.upperBound...]
            let tzName = after.split(separator: ";").first.map(String.init) ?? ""
            df.timeZone = TimeZone(identifier: tzName) ?? .current
        } else {
            df.timeZone = .current
        }
        df.dateFormat = "yyyyMMdd'T'HHmmss"
        return (df.date(from: value), false)
    }

    private static func unescapeICS(_ str: String) -> String {
        str.replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    // MARK: - PKCE Crypto Helpers

    private static func randomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func sha256Base64URL(_ input: String) -> String {
        let data = Data(input.utf8)
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { buf in
            _ = CC_SHA256(buf.baseAddress, CC_LONG(data.count), &hash)
        }
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
