import SwiftUI
import AppKit

// MARK: - 17. Bluetooth Devices & AirPods Battery Hub (NEW — 7 Bespoke Sizes)

struct StockBluetoothHubView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let devices = systemData.connectedBluetoothDevices
        switch size {
        case .size1x1:
            VStack(spacing: 6) {
                Image(systemName: devices.first?.icon ?? "airpodspro").font(.system(size: 28)).foregroundStyle(.blue)
                Text(devices.first?.name ?? (systemData.bluetoothEnabled ? "No Devices" : "BT Off"))
                    .font(.system(size: 12, weight: .bold)).lineLimit(1)
                if let pct = devices.first?.batteryPercent {
                    Text("\(pct)%").font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundStyle(.green)
                } else {
                    Text("\(devices.count) connected").font(.system(size: 11)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
            }
            .padding(14)

        case .size2x1, .size3x1:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("BLUETOOTH HUB", systemImage: "airpodspro").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.blue)
                    Spacer()
                    Text("\(devices.count) connected").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                if devices.isEmpty {
                    Spacer(minLength: 0)
                    Text(systemData.bluetoothEnabled ? "No Bluetooth accessories connected" : "Bluetooth is turned off")
                        .font(.system(size: 12.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                    Spacer(minLength: 0)
                } else {
                    HStack(spacing: 8) {
                        ForEach(devices.prefix(size == .size3x1 ? 4 : 2)) { dev in
                            deviceCard(dev)
                        }
                    }
                }
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Bluetooth & AirPods", systemImage: "airpodspro").font(.system(size: 14, weight: .bold)).foregroundStyle(.blue)
                    Spacer()
                    Button(systemData.bluetoothEnabled ? "On" : "Off") { systemData.toggleBluetooth() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(systemData.bluetoothEnabled ? Color.blue.opacity(0.28) : theme.adaptiveForegroundColor.opacity(0.10)))
                        .help("Toggle Bluetooth power")
                }
                Divider().opacity(0.14)
                if devices.isEmpty {
                    Spacer(minLength: 0)
                    VStack(spacing: 8) {
                        Image(systemName: "wave.3.right").font(.system(size: 32)).foregroundStyle(theme.adaptiveSecondaryColor)
                        Text("Connect AirPods, keyboard, or mouse to view live battery levels.")
                            .font(.system(size: 12.5)).foregroundStyle(theme.adaptiveSecondaryColor).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                } else {
                    ForEach(devices.prefix(6)) { dev in
                        HStack(spacing: 10) {
                            Image(systemName: dev.icon).font(.system(size: 18)).foregroundStyle(.blue).frame(width: 26)
                            Text(dev.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                            Spacer()
                            if let pct = dev.batteryPercent {
                                Text("\(pct)%").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(pct > 20 ? .green : .red)
                            } else {
                                Text("Connected").font(.system(size: 11.5)).foregroundStyle(.green)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(20)
        }
    }

    private func deviceCard(_ dev: BluetoothDeviceStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: dev.icon).foregroundStyle(.blue)
                Spacer()
                if let pct = dev.batteryPercent {
                    Text("\(pct)%").font(.system(size: 12.5, weight: .bold).monospacedDigit()).foregroundStyle(.green)
                }
            }
            Text(dev.name).font(.system(size: 12, weight: .bold)).lineLimit(1)
            ProgressView(value: Double(dev.batteryPercent ?? 100) / 100.0).tint(.blue)
        }
        .padding(10).frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 13).fill(theme.adaptiveForegroundColor.opacity(0.08)))
    }
}

// MARK: - 18. Wi-Fi Signal, Local/Public IP & Ping Monitor (NEW — 7 Bespoke Sizes)

struct StockWiFiSignalPingView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject private var theme = GlassThemeStore.shared

    private var signalBars: Int {
        let rssi = systemData.wifiRSSI
        if rssi != 0 {
            if rssi >= -55 { return 4 }
            if rssi >= -67 { return 3 }
            if rssi >= -75 { return 2 }
            return 1
        }
        if systemData.isNetworkConnected || systemData.pingLatencyMs != nil {
            if let ms = systemData.pingLatencyMs {
                if ms <= 25 { return 4 }
                if ms <= 60 { return 3 }
                if ms <= 120 { return 2 }
                return 1
            }
            return 3
        }
        return 0
    }

    private var pingText: String {
        if let ms = systemData.pingLatencyMs { return String(format: "%.0f ms", ms) }
        return "—"
    }

    var body: some View {
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "wifi").foregroundStyle(.teal)
                    Spacer()
                    signalBarGlyph
                }
                Text(pingText).font(.system(size: 28, weight: .bold).monospacedDigit())
                Spacer(minLength: 0)
                Text(systemData.wifiDisplayName).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                Text(metrics.localIPAddress).font(.system(size: 10).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
            }
            .padding(14)
            .onTapGesture { systemData.refreshPublicIPAndPing() }

        case .size2x1, .size3x1:
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "antenna.radiowaves.left.and.right").foregroundStyle(.teal)
                        Text(systemData.wifiDisplayName).font(.system(size: 14, weight: .bold)).lineLimit(1).truncationMode(.tail)
                    }
                    Text("LAN \(metrics.localIPAddress)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                    Text("WAN \(systemData.publicIP)").font(.system(size: 11.5).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    signalBarGlyph
                    Text(pingText).font(.system(size: 22, weight: .bold).monospacedDigit()).foregroundStyle(.teal)
                    Text("\(systemData.wifiRSSI) dBm • \(Int(systemData.wifiTransmitRate)) Mbps")
                        .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
            }
            .padding(16)
            .onTapGesture { systemData.refreshPublicIPAndPing() }

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(systemData.wifiDisplayName, systemImage: "wifi").font(.system(size: 15, weight: .bold)).lineLimit(1).truncationMode(.tail)
                    Spacer()
                    signalBarGlyph
                    Button { systemData.refreshPublicIPAndPing() } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 26, height: 26).background(Circle().fill(theme.adaptiveForegroundColor.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help("Refresh public IP and ping latency")
                }
                HStack(spacing: 10) {
                    netStat("LOCAL IP", metrics.localIPAddress)
                    netStat("PUBLIC IP", systemData.publicIP)
                    netStat("PING 1.1.1.1", pingText)
                }
                HStack(spacing: 10) {
                    netStat("SIGNAL RSSI", systemData.wifiRSSI != 0 ? "\(systemData.wifiRSSI) dBm" : "—")
                    netStat("LINK RATE", "\(Int(systemData.wifiTransmitRate)) Mbps")
                }
                StockSparklineView(values: systemData.pingHistory.isEmpty ? [12, 14, 13, 15] : systemData.pingHistory, color: .teal, style: "area", unit: "ms", showMinMax: true)
                    .frame(maxHeight: .infinity)
            }
            .padding(20)
        }
    }

    private var signalBarGlyph: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(1...4, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(idx <= signalBars ? Color.teal : theme.adaptiveForegroundColor.opacity(0.20))
                    .frame(width: 4, height: CGFloat(idx * 4 + 2))
            }
        }
    }

    private func netStat(_ title: String, _ val: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
            Text(val).font(.system(size: 13, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.adaptiveForegroundColor.opacity(0.08)))
    }
}

// MARK: - 19. Up Next Calendar Events (Google Calendar + ICS + Apple EventKit — 7 Bespoke Sizes)

struct StockCalendarView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var google = GoogleIntegrationService.shared
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let now = Date()
        let events = systemData.upcomingEvents
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 3) {
                Text(now, format: .dateTime.weekday(.wide)).textCase(.uppercase)
                    .font(.system(size: 9.5, weight: .bold)).foregroundStyle(.red).lineLimit(1)
                Text(now, format: .dateTime.day())
                    .font(.system(size: 36, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(systemData.nextEventTitle)
                    .font(.system(size: 11, weight: .bold)).lineLimit(2).truncationMode(.tail).minimumScaleFactor(0.8)
                Text(systemData.nextEventTime)
                    .font(.system(size: 10)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).truncationMode(.tail)
            }
            .padding(12)
            .onTapGesture { openCalendar() }

        case .size2x1, .size3x1:
            HStack(spacing: 14) {
                dateBadge(width: 78, height: 104)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("UP NEXT").font(.system(size: 10, weight: .bold)).foregroundStyle(.red)
                        if let src = events.first?.source {
                            sourcePill(src)
                        }
                        Spacer(minLength: 0)
                    }
                    Text(systemData.nextEventTitle)
                        .font(.system(size: 15.5, weight: .bold)).lineLimit(2).truncationMode(.tail).minimumScaleFactor(0.8)
                    Text(systemData.nextEventTime)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).truncationMode(.tail)
                    if !systemData.nextEventLocation.isEmpty {
                        Label(systemData.nextEventLocation, systemImage: "mappin.and.ellipse")
                            .font(.system(size: 10.5)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).truncationMode(.tail)
                    }
                }
                if size == .size3x1 && events.count > 1 {
                    Divider().opacity(0.16)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("LATER").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                        ForEach(events.dropFirst().prefix(2)) { ev in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ev.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                                Text(ev.formattedTime).font(.system(size: 10)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: 148, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .onTapGesture { openCalendar() }

        case .size2x2, .size3x2, .size3x3, .size4x3:
            let maxRows = (size == .size2x2 || size == .size3x2) ? 3 : 6
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    dateBadge(width: 82, height: 98)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(now, format: .dateTime.month(.wide).year()).textCase(.uppercase)
                                .font(.system(size: 10.5, weight: .bold)).foregroundStyle(.red).lineLimit(1)
                            if google.isSignedIn || !google.icsCalendarEvents.isEmpty {
                                sourcePill("Google")
                            }
                        }
                        Text(systemData.nextEventTitle)
                            .font(.system(size: size == .size4x3 ? 22 : 17, weight: .bold)).lineLimit(2).truncationMode(.tail).minimumScaleFactor(0.8)
                        Text(systemData.nextEventTime)
                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Divider().opacity(0.14)
                if events.count > 1 {
                    VStack(spacing: 6) {
                        ForEach(events.dropFirst().prefix(maxRows)) { ev in
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 2).fill(ev.source == "Google" ? Color.blue : Color.red).frame(width: 3, height: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ev.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                                    Text(ev.formattedTime).font(.system(size: 10.5)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                sourcePill(ev.source)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 10).fill(theme.adaptiveForegroundColor.opacity(0.07)))
                        }
                    }
                } else {
                    HStack {
                        Label(systemData.nextEventLocation.isEmpty ? "Click to open Calendar" : systemData.nextEventLocation, systemImage: "calendar")
                            .font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).truncationMode(.tail)
                        Spacer()
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .onTapGesture { openCalendar() }
        }
    }

    private func sourcePill(_ source: String) -> some View {
        Text(source.uppercased())
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(source == "Google" ? .blue : .red)
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(Capsule().fill((source == "Google" ? Color.blue : Color.red).opacity(0.16)))
    }

    private func dateBadge(width: CGFloat, height: CGFloat) -> some View {
        let now = Date()
        return VStack(spacing: 1) {
            Text(now, format: .dateTime.weekday(.abbreviated)).textCase(.uppercase).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.red).lineLimit(1)
            Text(now, format: .dateTime.day()).font(.system(size: 34, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            Text(now, format: .dateTime.month(.abbreviated)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
        }
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.adaptiveForegroundColor.opacity(0.11)))
    }

    private func openCalendar() {
        if google.isSignedIn, let url = URL(string: "https://calendar.google.com") {
            NSWorkspace.shared.open(url)
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

// MARK: - 20. Interactive To-Do Checklist (Google Tasks + Inline Creation — 7 Bespoke Sizes)

struct StockTodoChecklistView: View {
    let size: WidgetSize
    @ObservedObject var stateStore: WidgetLocalStateStore
    @ObservedObject private var google = GoogleIntegrationService.shared
    @ObservedObject private var theme = GlassThemeStore.shared

    private var draftBinding: Binding<String> {
        Binding(
            get: { stateStore.get("draftTask") ?? "" },
            set: { stateStore.set("draftTask", value: $0) }
        )
    }

    var body: some View {
        let maxTasks: Int = {
            switch size {
            case .size1x1: return 3
            case .size2x1, .size3x1: return 2
            case .size2x2, .size3x2: return 5
            case .size3x3, .size4x3: return 8
            }
        }()
        let allTasks = google.tasks
        let visibleTasks = Array(allTasks.prefix(maxTasks))
        let doneCount = allTasks.filter(\.isCompleted).count
        let currentDraft = stateStore.get("draftTask") ?? ""

        VStack(alignment: .leading, spacing: size == .size1x1 ? 5 : 8) {
            HStack(spacing: 6) {
                Label(google.isSignedIn ? "Google Tasks" : "To-Do", systemImage: "checklist")
                    .font(.system(size: size == .size1x1 ? 11.5 : 13.5, weight: .bold))
                    .foregroundStyle(google.isSignedIn ? .blue : .green)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text("\(doneCount)/\(allTasks.count)")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(theme.adaptiveSecondaryColor)
                if google.isSignedIn && size != .size1x1 {
                    Button { google.syncAll() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(theme.adaptiveForegroundColor.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help("Sync tasks with Google Tasks")
                }
            }

            if size != .size1x1 {
                HStack(spacing: 6) {
                    TextField("Add a task…", text: draftBinding)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .focusEffectDisabled(true)
                        .onSubmit { submitNewTask() }
                    Button { submitNewTask() } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(google.isSignedIn ? .blue : .green)
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Create new task")
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 9).fill(theme.adaptiveForegroundColor.opacity(0.10)))
            }

            if visibleTasks.isEmpty {
                Spacer(minLength: 0)
                Text("No tasks yet — type above to add one.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.adaptiveSecondaryColor)
                    .lineLimit(2)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: size == .size1x1 ? 4 : 6) {
                    ForEach(visibleTasks) { item in
                        Button { google.toggleTask(item) } label: {
                            HStack(spacing: 7) {
                                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: size == .size1x1 ? 13 : 16))
                                    .foregroundStyle(item.isCompleted ? (google.isSignedIn ? .blue : .green) : theme.adaptiveSecondaryColor)
                                Text(item.title)
                                    .font(.system(size: size == .size1x1 ? 10.5 : 12.5, weight: .medium))
                                    .strikethrough(item.isCompleted)
                                    .opacity(item.isCompleted ? 0.55 : 0.95)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .minimumScaleFactor(0.85)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, size == .size1x1 ? 3 : 8)
                            .padding(.vertical, size == .size1x1 ? 2.5 : 5.5)
                            .background(RoundedRectangle(cornerRadius: 9).fill(theme.adaptiveForegroundColor.opacity(size == .size1x1 ? 0 : 0.08)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Toggle '\(item.title)'")
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(size == .size1x1 ? 11 : 15)
    }

    private func submitNewTask() {
        let trimmed = (stateStore.get("draftTask") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        google.addTask(title: trimmed)
        stateStore.set("draftTask", value: "")
    }
}

// MARK: - 21. Pomodoro Focus Timer (7 Bespoke Sizes)

struct StockPomodoroView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let accent: Color = systemData.pomodoroIsBreak ? .mint : Color(red: 0.96, green: 0.25, blue: 0.37)
        switch size {
        case .size1x1:
            VStack(spacing: 6) {
                StockRingView(progress: systemData.pomodoroProgress, color: accent, diameter: 96, lineWidth: 9, centerLabel: systemData.pomodoroFormattedTime)
                    .onTapGesture { systemData.togglePomodoro() }
                Text(systemData.pomodoroRunning ? "Tap to Pause" : "Tap to Start").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(accent)
            }
            .padding(14)

        case .size2x1, .size3x1:
            HStack(spacing: 16) {
                StockRingView(progress: systemData.pomodoroProgress, color: accent, diameter: 108, lineWidth: 10, centerLabel: systemData.pomodoroFormattedTime)
                VStack(alignment: .leading, spacing: 8) {
                    Text(systemData.pomodoroIsBreak ? "SHORT BREAK" : "DEEP FOCUS").font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
                    Text("Sessions completed: \(systemData.pomodoroSessionsCompleted)").font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor)
                    HStack(spacing: 8) {
                        pomoBtn(systemData.pomodoroRunning ? "Pause" : "Start", icon: systemData.pomodoroRunning ? "pause.fill" : "play.fill", tint: accent) { systemData.togglePomodoro() }
                        pomoBtn("Reset", icon: "arrow.counterclockwise", tint: nil) { systemData.resetPomodoro() }
                        if size == .size3x1 {
                            pomoBtn("Mode", icon: "cup.and.saucer.fill", tint: nil) { systemData.switchPomodoroMode() }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(18)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            let ringD: CGFloat = size == .size2x2 ? 168 : (size == .size4x3 ? 250 : 210)
            VStack(spacing: 14) {
                HStack {
                    Label(systemData.pomodoroIsBreak ? "SHORT BREAK" : "DEEP FOCUS", systemImage: "timer").font(.system(size: 13, weight: .bold)).foregroundStyle(accent)
                    Spacer()
                    Text("Done: \(systemData.pomodoroSessionsCompleted)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer(minLength: 0)
                StockRingView(progress: systemData.pomodoroProgress, color: accent, diameter: ringD, lineWidth: 13, centerLabel: systemData.pomodoroFormattedTime)
                    .onTapGesture { systemData.togglePomodoro() }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    pomoBtn("Reset", icon: "arrow.counterclockwise", tint: nil) { systemData.resetPomodoro() }
                    pomoBtn(systemData.pomodoroRunning ? "Pause" : "Start", icon: systemData.pomodoroRunning ? "pause.fill" : "play.fill", tint: accent) { systemData.togglePomodoro() }
                    pomoBtn(systemData.pomodoroIsBreak ? "Focus" : "Break", icon: "cup.and.saucer.fill", tint: nil) { systemData.switchPomodoroMode() }
                }
            }
            .padding(20)
        }
    }

    private func pomoBtn(_ label: String, icon: String, tint: Color?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint != nil ? Color.white : theme.adaptiveForegroundColor)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 12).fill(tint ?? theme.adaptiveForegroundColor.opacity(0.12)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(label) Pomodoro timer")
    }
}

// MARK: - 22. Desktop Calculator (7 Bespoke Sizes)

struct StockCalculatorView: View {
    let size: WidgetSize
    @ObservedObject var stateStore: WidgetLocalStateStore
    @ObservedObject private var theme = GlassThemeStore.shared

    private var expr: String { stateStore.get("expr") ?? "0" }

    var body: some View {
        let rows: [[(label: String, action: String, color: Color?)]] = [
            [("C", "clear", .gray), ("⌫", "bs", .gray), ("%", "%", .gray), ("÷", "/", .orange)],
            [("7", "7", nil), ("8", "8", nil), ("9", "9", nil), ("×", "*", .orange)],
            [("4", "4", nil), ("5", "5", nil), ("6", "6", nil), ("−", "-", .orange)],
            [("1", "1", nil), ("2", "2", nil), ("3", "3", nil), ("+", "+", .orange)],
            [("0", "0", nil), (".", ".", nil), ("(", "(", nil), ("=", "eval", .blue)]
        ]

        VStack(spacing: size == .size1x1 ? 4 : 7) {
            HStack {
                Spacer()
                Text(expr)
                    .font(.system(size: size == .size1x1 ? 18 : (size == .size4x3 ? 42 : 28), weight: .semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .padding(.horizontal, 10).padding(.vertical, size == .size1x1 ? 4 : 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.22)))

            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: size == .size1x1 ? 3 : 6) {
                    ForEach(row, id: \.label) { btn in
                        Button {
                            switch btn.action {
                            case "clear": stateStore.set("expr", value: "0")
                            case "bs": stateStore.backspace("expr")
                            case "eval": stateStore.evaluateMath("expr")
                            default: stateStore.append("expr", text: btn.action)
                            }
                        } label: {
                            Text(btn.label)
                                .font(.system(size: size == .size1x1 ? 11 : 15, weight: .bold))
                                .foregroundStyle(btn.color != nil ? Color.white : theme.adaptiveForegroundColor)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(RoundedRectangle(cornerRadius: size == .size1x1 ? 6 : 11).fill(btn.color?.opacity(0.85) ?? theme.adaptiveForegroundColor.opacity(0.14)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(size == .size1x1 ? 8 : 14)
    }
}

// MARK: - 23. Tech & World News Feed (7 Bespoke Sizes)

struct StockNewsFeedView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let count: Int = {
            switch size {
            case .size1x1: return 1
            case .size2x1, .size3x1: return 2
            case .size2x2, .size3x2: return 4
            case .size3x3, .size4x3: return 6
            }
        }()

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("TOP HEADLINES", systemImage: "newspaper.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.orange)
                Spacer()
                Button { systemData.refreshNews() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11)).frame(width: 24, height: 24)
                        .background(Circle().fill(theme.adaptiveForegroundColor.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Refresh live RSS headlines")
            }
            if systemData.newsHeadlines.isEmpty {
                Spacer(minLength: 0)
                Text("Fetching live Tech & World headlines…").font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor)
                Spacer(minLength: 0)
            } else {
                ForEach(systemData.newsHeadlines.prefix(count)) { item in
                    Button {
                        if let url = URL(string: item.url) { NSWorkspace.shared.open(url) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.source.uppercased()).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.orange)
                            Text(item.title).font(.system(size: size == .size1x1 ? 11.5 : 12.5, weight: .semibold)).lineLimit(size == .size1x1 ? 3 : 2).multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 11).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Open story in browser: \(item.title)")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(size == .size1x1 ? 12 : 16)
    }
}

// MARK: - 24. Quick Note / Scratchpad (7 Bespoke Sizes)

struct StockQuickNoteView: View {
    let size: WidgetSize
    @ObservedObject var stateStore: WidgetLocalStateStore
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let binding = Binding<String>(
            get: { stateStore.get("note") ?? "Type quick notes directly on your desktop…" },
            set: { stateStore.set("note", value: $0) }
        )

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Scratchpad", systemImage: "note.text").font(.system(size: size == .size1x1 ? 12 : 14, weight: .bold)).foregroundStyle(.yellow)
                Spacer()
                if size != .size1x1 {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(binding.wrappedValue, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc").frame(width: 26, height: 24).background(RoundedRectangle(cornerRadius: 7).fill(theme.adaptiveForegroundColor.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help("Copy note text to clipboard")
                    Button { stateStore.set("note", value: "") } label: {
                        Image(systemName: "trash").frame(width: 26, height: 24).background(RoundedRectangle(cornerRadius: 7).fill(theme.adaptiveForegroundColor.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help("Clear scratchpad")
                }
            }
            Divider().opacity(0.14)
            TextEditor(text: binding)
                .font(.system(size: size == .size1x1 ? 11.5 : 13.5))
                .foregroundStyle(theme.adaptiveForegroundColor)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .focusEffectDisabled(true)
        }
        .padding(size == .size1x1 ? 12 : 16)
    }
}

// MARK: - 25. Ask AI Mini-Assistant (7 Bespoke Sizes)

struct StockAskAIView: View {
    let size: WidgetSize
    @ObservedObject var stateStore: WidgetLocalStateStore
    let aiService: AIService
    @ObservedObject private var theme = GlassThemeStore.shared

    private var reply: String { stateStore.get("reply") ?? "Ask anything below." }

    var body: some View {
        let promptBinding = Binding<String>(
            get: { stateStore.get("prompt") ?? "" },
            set: { stateStore.set("prompt", value: $0) }
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Ask AI", systemImage: "sparkles").font(.system(size: size == .size1x1 ? 12 : 14.5, weight: .bold)).foregroundStyle(.purple)
                Spacer()
            }
            ScrollView(.vertical, showsIndicators: false) {
                Text(reply).font(.system(size: size == .size1x1 ? 11 : 13, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                TextField("Ask anything…", text: promptBinding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focusEffectDisabled(true)
                    .onSubmit { ask(promptBinding.wrappedValue) }
                Button { ask(promptBinding.wrappedValue) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 20)).foregroundStyle(.purple)
                }
                .buttonStyle(.plain)
                .help("Send prompt to AI")
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.adaptiveForegroundColor.opacity(0.11)))
        }
        .padding(size == .size1x1 ? 12 : 16)
    }

    private func ask(_ prompt: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stateStore.set("reply", value: "Thinking…")
        Task { @MainActor in
            let ans = await aiService.query(prompt: trimmed)
            stateStore.set("reply", value: ans)
        }
    }
}

// MARK: - 26. Clipboard History Quick-Paste (NEW — 7 Bespoke Sizes)

struct StockClipboardHistoryView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let count: Int = {
            switch size {
            case .size1x1: return 2
            case .size2x1, .size3x1: return 3
            case .size2x2, .size3x2: return 5
            case .size3x3, .size4x3: return 8
            }
        }()

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("CLIPBOARD", systemImage: "doc.on.clipboard.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.cyan)
                Spacer()
                if !systemData.clipboardHistory.isEmpty && size != .size1x1 {
                    Button("Clear") { systemData.clearClipboardHistory() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                        .help("Clear saved clipboard history")
                }
            }
            if systemData.clipboardHistory.isEmpty {
                Spacer(minLength: 0)
                Text("Copy any text with ⌘C to build your quick-paste history.").font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor)
                Spacer(minLength: 0)
            } else {
                ForEach(systemData.clipboardHistory.prefix(count)) { item in
                    Button { systemData.copyFromClipboardHistory(item.text) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.on.doc").font(.system(size: 10.5)).foregroundStyle(.cyan)
                            Text(item.text.replacingOccurrences(of: "\n", with: " "))
                                .font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Click to copy snippet back to clipboard")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(size == .size1x1 ? 12 : 16)
    }
}

// MARK: - 27. Habit & Daily Streak Tracker (NEW — 7 Bespoke Sizes)

struct StockHabitTrackerView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let done = systemData.habits.filter(\.completedToday).count
        let total = max(1, systemData.habits.count)
        let topStreak = systemData.habits.map(\.streakDays).max() ?? 0

        switch size {
        case .size1x1:
            VStack(spacing: 6) {
                StockRingView(progress: Double(done) / Double(total), color: .orange, diameter: 94, lineWidth: 9, centerLabel: "\(done)/\(total)", subLabel: "HABITS")
                Label("\(topStreak)d streak", systemImage: "flame.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.orange)
            }
            .padding(14)

        case .size2x1, .size3x1:
            HStack(spacing: 14) {
                StockRingView(progress: Double(done) / Double(total), color: .orange, diameter: 100, lineWidth: 9, centerLabel: "\(done)/\(total)")
                VStack(alignment: .leading, spacing: 6) {
                    Label("HABIT STREAKS", systemImage: "flame.fill").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.orange)
                    ForEach(systemData.habits.prefix(3)) { h in habitRow(h, compact: true) }
                }
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Daily Habit Streaks", systemImage: "flame.fill").font(.system(size: 14.5, weight: .bold)).foregroundStyle(.orange)
                    Spacer()
                    Text("\(done)/\(total) today").font(.system(size: 12, weight: .bold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Divider().opacity(0.14)
                ForEach(systemData.habits) { h in habitRow(h, compact: false) }
                Spacer(minLength: 0)
            }
            .padding(18)
        }
    }

    private func habitRow(_ h: HabitItem, compact: Bool) -> some View {
        Button { systemData.toggleHabit(id: h.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: h.completedToday ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: compact ? 14 : 17)).foregroundStyle(h.completedToday ? .orange : theme.adaptiveSecondaryColor)
                Text(h.title).font(.system(size: compact ? 11.5 : 13, weight: .semibold)).lineLimit(1)
                Spacer()
                Label("\(h.streakDays)d", systemImage: "flame.fill")
                    .font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(.orange)
            }
            .padding(.horizontal, compact ? 4 : 10).padding(.vertical, compact ? 2 : 7)
            .background(RoundedRectangle(cornerRadius: 10).fill(theme.adaptiveForegroundColor.opacity(compact ? 0 : 0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Toggle '\(h.title)' for today")
    }
}

// MARK: - 28. Countdown / Event Days-Until Card (NEW — 7 Bespoke Sizes)

struct StockEventCountdownView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60.0)) { ctx in
            countdownContent(now: ctx.date)
        }
    }

    @ViewBuilder
    private func countdownContent(now: Date) -> some View {
        let delta = max(0, systemData.countdownTargetDate.timeIntervalSince(now))
        let days = Int(delta / 86400)
        let hours = Int(delta.truncatingRemainder(dividingBy: 86400) / 3600)
        let mins = Int(delta.truncatingRemainder(dividingBy: 3600) / 60)

        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 3) {
                Label("COUNTDOWN", systemImage: "calendar.badge.clock")
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(.pink).lineLimit(1)
                Text("\(days)")
                    .font(.system(size: 40, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                Text("DAYS LEFT")
                    .font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                Spacer(minLength: 0)
                Text(systemData.countdownTitle)
                    .font(.system(size: 11.5, weight: .bold)).lineLimit(2).truncationMode(.tail).minimumScaleFactor(0.8)
            }
            .padding(12)

        case .size2x1, .size3x1:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("DAYS UNTIL", systemImage: "calendar.badge.clock")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(.pink).lineLimit(1)
                    Text(systemData.countdownTitle)
                        .font(.system(size: 16, weight: .bold)).lineLimit(2).truncationMode(.tail).minimumScaleFactor(0.8)
                    Text(systemData.countdownTargetDate, format: .dateTime.month(.abbreviated).day().year())
                        .font(.system(size: 11)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    unitTile("\(days)", "DAYS")
                    unitTile("\(hours)", "HRS")
                    if size == .size3x1 { unitTile("\(mins)", "MIN") }
                }
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("EVENT COUNTDOWN", systemImage: "calendar.badge.clock")
                        .font(.system(size: 11.5, weight: .bold)).foregroundStyle(.pink).lineLimit(1)
                    Spacer()
                    Text(systemData.countdownTargetDate, format: .dateTime.month(.abbreviated).day().year())
                        .font(.system(size: 11.5)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                }
                Text(systemData.countdownTitle)
                    .font(.system(size: size == .size4x3 ? 30 : 20, weight: .bold)).lineLimit(2).truncationMode(.tail).minimumScaleFactor(0.8)
                HStack(spacing: 10) {
                    unitTile("\(days)", "DAYS")
                    unitTile("\(hours)", "HOURS")
                    unitTile("\(mins)", "MINS")
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    presetBtn("New Year") {
                        let yr = Calendar.current.component(.year, from: Date())
                        let d = Calendar.current.date(from: DateComponents(year: yr + 1, month: 1, day: 1)) ?? Date().addingTimeInterval(86400 * 30)
                        systemData.setCountdown(title: "New Year \(yr + 1)", targetDate: d)
                    }
                    presetBtn("+30 Days") {
                        systemData.setCountdown(title: "30-Day Sprint", targetDate: Date().addingTimeInterval(86400 * 30))
                    }
                    presetBtn("+90 Days") {
                        systemData.setCountdown(title: "Quarter Goal", targetDate: Date().addingTimeInterval(86400 * 90))
                    }
                }
            }
            .padding(18)
        }
    }

    private func unitTile(_ val: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(val).font(.system(size: 28, weight: .bold).monospacedDigit())
            Text(label).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
        }
        .frame(minWidth: 64, maxWidth: .infinity).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(theme.adaptiveForegroundColor.opacity(0.09)))
    }

    private func presetBtn(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(RoundedRectangle(cornerRadius: 9).fill(theme.adaptiveForegroundColor.opacity(0.10)))
            .contentShape(Rectangle())
            .help("Set countdown target to \(title)")
    }
}

// MARK: - 29. World Markets & Crypto Live Ticker (NEW — 7 Bespoke Sizes)

struct StockMarketsTickerView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let quotes = systemData.marketQuotes
        switch size {
        case .size1x1:
            if let btc = quotes.first {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(btc.symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
                        Spacer()
                        changeBadge(btc.changePercent)
                    }
                    Text(formatUSD(btc.price)).font(.system(size: 22, weight: .bold).monospacedDigit()).minimumScaleFactor(0.7).lineLimit(1)
                    StockSparklineView(values: btc.history, color: btc.changePercent >= 0 ? .green : .red, style: "area", unit: "$", prefixUnit: true, showMinMax: false)
                        .frame(maxHeight: .infinity)
                }
                .padding(14)
                .onTapGesture { systemData.refreshMarkets() }
            }

        case .size2x1, .size3x1:
            HStack(spacing: 10) {
                ForEach(quotes.prefix(size == .size3x1 ? 4 : 2)) { q in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(q.symbol).font(.system(size: 12.5, weight: .bold))
                            Spacer()
                            changeBadge(q.changePercent)
                        }
                        Text(formatUSD(q.price)).font(.system(size: 17, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
                        StockSparklineView(values: q.history, color: q.changePercent >= 0 ? .green : .red, style: "area", unit: "$", prefixUnit: true, showMinMax: false)
                            .frame(height: 44)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                }
            }
            .padding(14)
            .onTapGesture { systemData.refreshMarkets() }

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("MARKETS & CRYPTO", systemImage: "chart.line.uptrend.xyaxis").font(.system(size: 12, weight: .bold)).foregroundStyle(.green)
                    Spacer()
                    Button { systemData.refreshMarkets() } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24).background(Circle().fill(theme.adaptiveForegroundColor.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help("Refresh live market prices")
                }
                ForEach(quotes.prefix(size == .size2x2 ? 4 : 5)) { q in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(q.symbol).font(.system(size: 13.5, weight: .bold))
                            Text(q.name).font(.system(size: 10.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                        }
                        .frame(width: 72, alignment: .leading)
                        StockSparklineView(values: q.history, color: q.changePercent >= 0 ? .green : .red, style: "line", unit: "$", prefixUnit: true, showMinMax: false)
                            .frame(height: 30)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(formatUSD(q.price)).font(.system(size: 13.5, weight: .bold).monospacedDigit())
                            changeBadge(q.changePercent)
                        }
                        .frame(minWidth: 74, alignment: .trailing)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.adaptiveForegroundColor.opacity(0.07)))
                }
                Spacer(minLength: 0)
            }
            .padding(18)
        }
    }

    private func changeBadge(_ pct: Double) -> some View {
        let up = pct >= 0
        return Text(String(format: "%+.1f%%", pct))
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(up ? .green : .red)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill((up ? Color.green : Color.red).opacity(0.18)))
    }

    private func formatUSD(_ val: Double) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = val >= 100 ? 0 : 2
        return "$" + (nf.string(from: NSNumber(value: val)) ?? String(format: "%.0f", val))
    }
}

// MARK: - 30. Inspirational Quote & Word of the Day (NEW — 7 Bespoke Sizes)

struct StockQuoteWordView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let item = systemData.currentQuoteAndWord
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 6) {
                Text("WORD OF DAY").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.indigo)
                Text(item.word).font(.system(size: 18, weight: .bold)).minimumScaleFactor(0.75).lineLimit(1)
                Text(item.definition).font(.system(size: 11)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(4)
                Spacer(minLength: 0)
            }
            .padding(14)
            .onTapGesture { systemData.nextQuoteAndWord() }
            .help("Tap for next quote & word")

        case .size2x1, .size3x1:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("DAILY QUOTE", systemImage: "quote.bubble.fill").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.indigo)
                    Spacer()
                    Text(item.word).font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(Color.indigo.opacity(0.24)))
                }
                Text("“\(item.quote)”").font(.system(size: 14, weight: .semibold)).lineLimit(3)
                Spacer(minLength: 0)
                Text("— \(item.author)").font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
            }
            .padding(16)
            .onTapGesture { systemData.nextQuoteAndWord() }
            .help("Tap for next quote & word")

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("INSPIRATION & WORD OF THE DAY", systemImage: "quote.bubble.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.indigo)
                    Spacer()
                    Button("Next") { systemData.nextQuoteAndWord() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(theme.adaptiveForegroundColor.opacity(0.12)))
                        .help("Show next quote and word")
                }
                Text("“\(item.quote)”").font(.system(size: size == .size4x3 ? 26 : 18, weight: .semibold))
                Text("— \(item.author)").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
                Divider().opacity(0.14)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.word).font(.system(size: size == .size4x3 ? 28 : 20, weight: .bold))
                        Text(item.phonetic).font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor)
                        Text(item.partOfSpeech).font(.system(size: 11, weight: .semibold)).foregroundStyle(.indigo)
                    }
                    Text(item.definition).font(.system(size: 13)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer(minLength: 0)
            }
            .padding(22)
        }
    }
}

// MARK: - 31. Sleep / Focus Wind-Down & Breathing Guide (NEW — 7 Bespoke Sizes)

struct StockBreathingWindDownView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let orbSize: CGFloat = {
            switch size {
            case .size1x1: return 86
            case .size2x1, .size3x1: return 96
            case .size2x2: return 154
            case .size3x2, .size3x3: return 190
            case .size4x3: return 220
            }
        }()

        switch size {
        case .size1x1:
            VStack(spacing: 8) {
                breathingOrb(diameter: orbSize)
                Text(systemData.breathingPhaseLabel).font(.system(size: 12, weight: .bold)).foregroundStyle(.teal)
            }
            .padding(14)
            .onTapGesture { systemData.toggleBreathing() }

        case .size2x1, .size3x1:
            HStack(spacing: 18) {
                breathingOrb(diameter: orbSize)
                VStack(alignment: .leading, spacing: 6) {
                    Label("WIND-DOWN BREATHING", systemImage: "wind").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.teal)
                    Text(systemData.breathingRunning ? systemData.breathingPhaseLabel : "4-4-4-4 Box Breathing").font(.system(size: 18, weight: .bold))
                    Text("Cycles completed: \(systemData.breathingCyclesCompleted)").font(.system(size: 11.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                    Button(systemData.breathingRunning ? "Stop Session" : "Start Breathing") { systemData.toggleBreathing() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(Color.teal))
                        .help("Start or stop guided breathing")
                }
                Spacer(minLength: 0)
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(spacing: 14) {
                HStack {
                    Label("FOCUS WIND-DOWN & BREATHING", systemImage: "wind").font(.system(size: 11.5, weight: .bold)).foregroundStyle(.teal)
                    Spacer()
                    Text("\(systemData.breathingCyclesCompleted) cycles").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer(minLength: 0)
                breathingOrb(diameter: orbSize)
                    .onTapGesture { systemData.toggleBreathing() }
                Text(systemData.breathingRunning ? "\(systemData.breathingPhaseLabel) (4s)" : "Tap orb to begin 4-4-4-4 Box Breathing")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                Spacer(minLength: 0)
                Button(systemData.breathingRunning ? "Pause Breathing" : "Begin Wind-Down") { systemData.toggleBreathing() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.teal))
                    .help("Start or pause guided box breathing")
            }
            .padding(22)
        }
    }

    private func breathingOrb(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [.teal.opacity(0.55), .cyan.opacity(0.18), .clear], center: .center, startRadius: 4, endRadius: diameter * 0.55))
                .frame(width: diameter, height: diameter)
                .scaleEffect(systemData.breathingScale)
                .animation(.easeInOut(duration: 0.95), value: systemData.breathingScale)
            Circle()
                .strokeBorder(Color.teal.opacity(0.5), lineWidth: 1.5)
                .frame(width: diameter * 0.85, height: diameter * 0.85)
            Text(systemData.breathingPhaseLabel)
                .font(.system(size: max(12, diameter * 0.14), weight: .bold))
        }
        .frame(width: diameter, height: diameter)
    }
}
