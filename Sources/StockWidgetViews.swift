import SwiftUI
import AppKit

// MARK: - Bespoke 7-Size Stock Widget Router

struct StockWidgetContentRouter: View {
    let kind: StockWidgetKind
    let gridSize: WidgetSize
    let mediaService: MediaControlService
    let audioAnalyzer: AudioAnalyzerService
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var stateStore: WidgetLocalStateStore
    let aiService: AIService

    var body: some View {
        switch kind {
        case .miniNowPlaying:
            StockMiniNowPlayingView(size: gridSize, media: mediaService, audio: audioAnalyzer)
        case .liveWeather:
            StockLiveWeatherView(size: gridSize, weather: weatherService)
        case .hourlyWeather:
            StockHourlyWeatherView(size: gridSize, weather: weatherService)
        case .analogDigitalClock:
            StockAnalogDigitalClockView(size: gridSize)
        case .minimalDeskClock:
            StockMinimalDeskClockView(size: gridSize)
        case .worldClock:
            StockWorldClockView(size: gridSize)
        case .sunArcProgress:
            StockSunArcProgressView(size: gridSize)
        case .photoFrame:
            StockPhotoFrameView(size: gridSize, systemData: systemData)
        case .gpuCpuGraphs:
            StockGPUCPUGraphsView(size: gridSize, metrics: metrics)
        case .batteryPower:
            StockBatteryPowerView(size: gridSize, metrics: metrics)
        case .systemVitals:
            StockSystemVitalsView(size: gridSize, metrics: metrics)
        case .networkDisk:
            StockNetworkDiskView(size: gridSize, metrics: metrics)
        case .wifiBluetooth:
            StockWiFiBluetoothView(size: gridSize, systemData: systemData, metrics: metrics)
        case .frequentApps:
            StockFrequentAppsView(size: gridSize, systemData: systemData)
        case .screenTimeTracker:
            StockScreenTimeView(size: gridSize, systemData: systemData)
        case .audioVolumeMixer:
            StockAudioMixerView(size: gridSize, metrics: metrics)
        case .bluetoothDevicesHub:
            StockBluetoothHubView(size: gridSize, systemData: systemData)
        case .wifiSignalPing:
            StockWiFiSignalPingView(size: gridSize, systemData: systemData, metrics: metrics)
        case .upNextCalendar:
            StockCalendarView(size: gridSize, systemData: systemData)
        case .todoChecklist:
            StockTodoChecklistView(size: gridSize, stateStore: stateStore)
        case .pomodoroTimer:
            StockPomodoroView(size: gridSize, systemData: systemData)
        case .calculator:
            StockCalculatorView(size: gridSize, stateStore: stateStore)
        case .newsFeed:
            StockNewsFeedView(size: gridSize, systemData: systemData)
        case .quickNote:
            StockQuickNoteView(size: gridSize, stateStore: stateStore)
        case .askAI:
            StockAskAIView(size: gridSize, stateStore: stateStore, aiService: aiService)
        case .clipboardHistory:
            StockClipboardHistoryView(size: gridSize, systemData: systemData)
        case .habitStreakTracker:
            StockHabitTrackerView(size: gridSize, systemData: systemData)
        case .eventCountdown:
            StockEventCountdownView(size: gridSize, systemData: systemData)
        case .marketsCryptoTicker:
            StockMarketsTickerView(size: gridSize, systemData: systemData)
        case .quoteWordOfDay:
            StockQuoteWordView(size: gridSize, systemData: systemData)
        case .breathingWindDown:
            StockBreathingWindDownView(size: gridSize, systemData: systemData)
        }
    }
}

// MARK: - 1. Mini Now Playing Pill (7 Bespoke Sizes)

private struct StockMiniNowPlayingView: View {
    let size: WidgetSize
    @ObservedObject var media: MediaControlService
    let audio: AudioAnalyzerService
    @ObservedObject private var theme = GlassThemeStore.shared

    private var isPlaying: Bool { media.effectiveIsPlaying && !media.track.isEmpty }
    private func progress(at date: Date) -> Double {
        guard media.track.duration > 0 else { return 0 }
        return min(1, max(0, media.liveInterpolatedElapsed(at: date) / media.track.duration))
    }

    var body: some View {
        switch size {
        case .size1x1:
            VStack(spacing: 6) {
                artwork(dim: 58, radius: 13)
                Text(media.track.isEmpty ? "Not Playing" : media.track.title)
                    .font(.system(size: 11.5, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 10) {
                    transportBtn("backward.fill", size: 11, help: "Previous track") { media.perform(.previousTrack) }
                    transportBtn(isPlaying ? "pause.fill" : "play.fill", size: 12.5, prominent: true, help: isPlaying ? "Pause" : "Play") { media.perform(.togglePlayPause) }
                    transportBtn("forward.fill", size: 11, help: "Next track") { media.perform(.nextTrack) }
                }
            }
            .padding(12)

        case .size2x1:
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    artwork(dim: 64, radius: 14)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(media.track.isEmpty ? "Not Playing" : media.track.title)
                            .font(.system(size: 15, weight: .bold)).lineLimit(1)
                        Text(media.track.artist.isEmpty ? "Waiting for media" : media.track.artist)
                            .font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                        HStack(spacing: 8) {
                            MusicVisualizerView(audioAnalyzer: audio, isPlaying: isPlaying, barCount: 5, barWidth: 2.6, barSpacing: 2, maxHeight: 14, glowIntensity: 0.25)
                                .frame(width: 24, height: 14)
                            Spacer()
                            transportBtn("backward.fill", size: 12, help: "Previous track") { media.perform(.previousTrack) }
                            transportBtn(isPlaying ? "pause.fill" : "play.fill", size: 13.5, prominent: true, help: isPlaying ? "Pause" : "Play") { media.perform(.togglePlayPause) }
                            transportBtn("forward.fill", size: 12, help: "Next track") { media.perform(.nextTrack) }
                        }
                    }
                }
                Spacer(minLength: 0)
                progressBar
            }
            .padding(16)

        case .size3x1:
            HStack(spacing: 16) {
                artwork(dim: 98, radius: 18)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(media.track.isEmpty ? "Not Playing" : media.track.title)
                                .font(.system(size: 17, weight: .bold)).lineLimit(1)
                            Text(media.track.artist.isEmpty ? "Waiting for media" : media.track.artist)
                                .font(.system(size: 13.5, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                        }
                        Spacer()
                        MusicVisualizerView(audioAnalyzer: audio, isPlaying: isPlaying, barCount: 8, barWidth: 3, barSpacing: 2.5, maxHeight: 22, glowIntensity: 0.25)
                            .frame(width: 44, height: 22)
                    }
                    progressBar
                    HStack(spacing: 16) {
                        elapsedLabel
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                        Spacer()
                        transportBtn("backward.fill", size: 14, help: "Previous track") { media.perform(.previousTrack) }
                        transportBtn(isPlaying ? "pause.fill" : "play.fill", size: 15, prominent: true, help: isPlaying ? "Pause" : "Play") { media.perform(.togglePlayPause) }
                        transportBtn("forward.fill", size: 14, help: "Next track") { media.perform(.nextTrack) }
                        Spacer()
                        Text(media.track.duration > 0 ? WidgetTokenContext.formatTime(media.track.duration) : "--:--")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                    }
                }
            }
            .padding(18)

        case .size2x2:
            VStack(spacing: 12) {
                artwork(dim: 156, radius: 20)
                VStack(spacing: 3) {
                    Text(media.track.isEmpty ? "Not Playing" : media.track.title)
                        .font(.system(size: 16.5, weight: .bold)).lineLimit(1)
                    Text(media.track.artist.isEmpty ? "Waiting for media" : media.track.artist)
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                }
                progressBar
                HStack(spacing: 22) {
                    transportBtn("backward.fill", size: 16, help: "Previous track") { media.perform(.previousTrack) }
                    transportBtn(isPlaying ? "pause.fill" : "play.fill", size: 18, prominent: true, help: isPlaying ? "Pause" : "Play") { media.perform(.togglePlayPause) }
                    transportBtn("forward.fill", size: 16, help: "Next track") { media.perform(.nextTrack) }
                }
            }
            .padding(18)

        case .size3x2, .size3x3, .size4x3:
            let artDim: CGFloat = size == .size3x2 ? 176 : (size == .size3x3 ? 210 : 250)
            HStack(spacing: 22) {
                VStack(spacing: 14) {
                    artwork(dim: artDim, radius: 22)
                    MusicVisualizerView(audioAnalyzer: audio, isPlaying: isPlaying, barCount: 14, barWidth: 3.5, barSpacing: 3, maxHeight: 28, glowIntensity: 0.3)
                        .frame(width: artDim * 0.72, height: 30)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Spacer(minLength: 0)
                    Text(isPlaying ? "NOW PLAYING" : "MEDIA DECK")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(Color(red: 1.0, green: 0.32, blue: 0.48))
                    Text(media.track.isEmpty ? "Not Playing" : media.track.title)
                        .font(.system(size: size == .size4x3 ? 28 : 22, weight: .bold)).lineLimit(2)
                    Text(media.track.artist.isEmpty ? "Start playing Apple Music or Spotify" : media.track.artist)
                        .font(.system(size: size == .size4x3 ? 18 : 15, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                    if !media.track.album.isEmpty {
                        Text(media.track.album)
                            .font(.system(size: 13)).foregroundStyle(theme.adaptiveSecondaryColor.opacity(0.72)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    progressBar
                    HStack {
                        elapsedLabel.font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                        Spacer()
                        Text(media.track.duration > 0 ? WidgetTokenContext.formatTime(media.track.duration) : "--:--").font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                    }
                    HStack(spacing: 20) {
                        transportBtn("backward.fill", size: 18, help: "Previous track") { media.perform(.previousTrack) }
                        transportBtn(isPlaying ? "pause.fill" : "play.fill", size: 20, prominent: true, help: isPlaying ? "Pause" : "Play") { media.perform(.togglePlayPause) }
                        transportBtn("forward.fill", size: 18, help: "Next track") { media.perform(.nextTrack) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24)
        }
    }

    private func artwork(dim: CGFloat, radius: CGFloat) -> some View {
        Group {
            if let img = media.artworkImage {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [.pink.opacity(0.5), .purple.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: dim * 0.36, weight: .semibold))
                }
            }
        }
        .frame(width: dim, height: dim)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func transportBtn(_ icon: String, size: CGFloat, prominent: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .frame(width: prominent ? size * 2.1 : size * 1.7, height: prominent ? size * 2.1 : size * 1.7)
                .background(Circle().fill(theme.adaptiveForegroundColor.opacity(prominent ? 0.20 : 0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var elapsedLabel: some View {
        let _ = media.seekRevision
        return TimelineView(.periodic(from: .now, by: isPlaying ? 0.5 : 3600.0)) { context in
            Text(WidgetTokenContext.formatTime(media.liveInterpolatedElapsed(at: context.date)))
        }
    }

    private var progressBar: some View {
        let _ = media.seekRevision
        return GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { context in
                let p = progress(at: context.date)
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.adaptiveForegroundColor.opacity(0.18)).frame(height: 5)
                    Capsule().fill(theme.adaptiveForegroundColor).frame(width: max(5, geo.size.width * p), height: 5)
                }
                .drawingGroup()
            }
            .contentShape(Rectangle())
            .onTapGesture { loc in
                guard media.track.duration > 0 else { return }
                let frac = min(1, max(0, loc.x / max(1, geo.size.width)))
                media.seek(to: frac * media.track.duration)
            }
        }
        .frame(height: 8)
    }
}

// MARK: - 2. Live Local Weather & 4-Day Forecast (7 Bespoke Sizes)

private struct StockLiveWeatherView: View {
    let size: WidgetSize
    @ObservedObject var weather: WeatherService
    @ObservedObject private var theme = GlassThemeStore.shared

    private var snap: WeatherSnapshot { weather.snapshot }
    private var tempStr: String { snap.isLoaded ? weather.formattedTemp(snap.temperature) : "--°" }

    var body: some View {
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(snap.city).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).truncationMode(.tail).minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    Image(systemName: snap.icon).symbolRenderingMode(.multicolor).font(.system(size: 17))
                }
                Text(tempStr).font(.system(size: 36, weight: .light).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Text(snap.condition).font(.system(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.tail).minimumScaleFactor(0.8)
                Text("H:\(snap.isLoaded ? weather.formattedTemp(snap.high) : "--") L:\(snap.isLoaded ? weather.formattedTemp(snap.low) : "--")")
                    .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(12)
            .onTapGesture { weather.refresh(force: true) }

        case .size2x1:
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(snap.city, systemImage: "location.fill").font(.system(size: 11.5, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    Text(tempStr).font(.system(size: 40, weight: .light).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
                    Text(snap.condition).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 5) {
                    Image(systemName: snap.icon).symbolRenderingMode(.multicolor).font(.system(size: 34))
                    Text("H:\(snap.isLoaded ? weather.formattedTemp(snap.high) : "--") L:\(snap.isLoaded ? weather.formattedTemp(snap.low) : "--")")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
                    Text("Hum \(snap.humidity)% • UV \(Int(snap.uvIndex.rounded()))")
                        .font(.system(size: 10)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(16)
            .onTapGesture { weather.refresh(force: true) }

        case .size3x1:
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(snap.city, systemImage: "location.fill").font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(tempStr).font(.system(size: 46, weight: .light).monospacedDigit())
                    Text(snap.condition).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                .frame(width: 148, alignment: .leading)
                Divider().opacity(0.2)
                HStack(spacing: 8) {
                    ForEach(snap.days.prefix(4)) { day in
                        dayColumn(day, compact: true)
                    }
                }
            }
            .padding(18)
            .onTapGesture { weather.refresh(force: true) }

        case .size2x2:
            VStack(alignment: .leading, spacing: 12) {
                weatherHero(tempSize: 52, iconSize: 42)
                weatherStatsPills
                Divider().opacity(0.16)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    ForEach(snap.days.prefix(4)) { day in dayColumn(day, compact: false) }
                }
            }
            .padding(20)
            .onTapGesture { weather.refresh(force: true) }

        case .size3x2:
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    weatherHero(tempSize: 58, iconSize: 46)
                    Spacer(minLength: 0)
                    weatherStatsPills
                }
                .frame(width: 225)
                Divider().opacity(0.16)
                VStack(alignment: .leading, spacing: 8) {
                    Text("4-DAY FORECAST").font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                    ForEach(snap.days.prefix(4)) { day in
                        HStack {
                            Text(day.dayName).font(.system(size: 13, weight: .semibold)).frame(width: 42, alignment: .leading)
                            Image(systemName: day.icon).symbolRenderingMode(.multicolor).font(.system(size: 18)).frame(width: 26)
                            Text(day.condition).font(.system(size: 11.5)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                            Spacer()
                            Text("\(weather.formattedTemp(day.low)) / \(weather.formattedTemp(day.high))")
                                .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .padding(22)
            .onTapGesture { weather.refresh(force: true) }

        case .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 16) {
                weatherHero(tempSize: size == .size4x3 ? 72 : 62, iconSize: 56)
                weatherStatsPills
                Divider().opacity(0.16)
                Text("HOURLY OUTLOOK").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                HStack(spacing: 10) {
                    ForEach(snap.hourly.prefix(4)) { hr in
                        VStack(spacing: 6) {
                            Text(hr.timeLabel).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                            Image(systemName: hr.icon).symbolRenderingMode(.multicolor).font(.system(size: 22))
                            Text(weather.formattedTemp(hr.temperature)).font(.system(size: 14, weight: .bold).monospacedDigit())
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                    }
                }
                Text("4-DAY FORECAST").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                HStack(spacing: 10) {
                    ForEach(snap.days.prefix(4)) { day in dayColumn(day, compact: false) }
                }
            }
            .padding(24)
            .onTapGesture { weather.refresh(force: true) }
        }
    }

    private func weatherHero(tempSize: CGFloat, iconSize: CGFloat) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Label(snap.city, systemImage: "location.fill").font(.system(size: 13.5, weight: .semibold))
                Text(tempStr).font(.system(size: tempSize, weight: .light).monospacedDigit())
                Text(snap.condition).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Image(systemName: snap.icon).symbolRenderingMode(.multicolor).font(.system(size: iconSize))
                Text("H:\(snap.isLoaded ? weather.formattedTemp(snap.high) : "--") L:\(snap.isLoaded ? weather.formattedTemp(snap.low) : "--")")
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                Text("Feels \(snap.isLoaded ? weather.formattedTemp(snap.feelsLike) : "--")")
                    .font(.system(size: 11.5)).foregroundStyle(theme.adaptiveSecondaryColor)
            }
        }
    }

    private var weatherStatsPills: some View {
        HStack(spacing: 8) {
            statPill(icon: "humidity.fill", color: .cyan, text: "\(snap.humidity)%")
            statPill(icon: "wind", color: .blue, text: snap.isLoaded ? weather.formattedWind(snap.windSpeed) : "--")
            statPill(icon: "sun.max.fill", color: .yellow, text: "UV \(Int(snap.uvIndex.rounded()))")
        }
    }

    private func statPill(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(color)
            Text(text).font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 11).fill(theme.adaptiveForegroundColor.opacity(0.08)))
    }

    private func dayColumn(_ day: DailyForecast, compact: Bool) -> some View {
        VStack(spacing: compact ? 4 : 6) {
            Text(day.dayName).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
            Image(systemName: day.icon).symbolRenderingMode(.multicolor).font(.system(size: compact ? 16 : 20))
            Text(weather.formattedTemp(day.high)).font(.system(size: 12.5, weight: .bold).monospacedDigit())
            if !compact {
                Text(weather.formattedTemp(day.low)).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, compact ? 8 : 10)
        .background(RoundedRectangle(cornerRadius: 13).fill(theme.adaptiveForegroundColor.opacity(0.08)))
    }
}

// MARK: - 3. Hourly Weather & UV/Wind (7 Bespoke Sizes)

private struct StockHourlyWeatherView: View {
    let size: WidgetSize
    @ObservedObject var weather: WeatherService
    @ObservedObject private var theme = GlassThemeStore.shared
    private var snap: WeatherSnapshot { weather.snapshot }

    var body: some View {
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "sun.max.fill").foregroundStyle(.yellow)
                    Text("UV INDEX").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Text("\(Int(snap.uvIndex.rounded()))").font(.system(size: 44, weight: .bold).monospacedDigit())
                Spacer(minLength: 0)
                Label(snap.isLoaded ? weather.formattedWind(snap.windSpeed) : "--", systemImage: "wind")
                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
            }
            .padding(14)

        case .size2x1, .size3x1:
            VStack(spacing: 10) {
                HStack {
                    Image(systemName: snap.icon).symbolRenderingMode(.multicolor).font(.system(size: 18))
                    Text("\(snap.city)  \(snap.isLoaded ? weather.formattedTemp(snap.temperature) : "--°")")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Text("UV \(Int(snap.uvIndex.rounded())) • \(snap.isLoaded ? weather.formattedWind(snap.windSpeed) : "--")")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                HStack(spacing: 8) {
                    ForEach(snap.hourly.prefix(4)) { hr in
                        VStack(spacing: 4) {
                            Text(hr.timeLabel).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                            Image(systemName: hr.icon).symbolRenderingMode(.multicolor).font(.system(size: 18))
                            Text(weather.formattedTemp(hr.temperature)).font(.system(size: 13, weight: .bold).monospacedDigit())
                            if size == .size3x1 {
                                Text("UV \(Int(hr.uvIndex.rounded()))").font(.system(size: 9.5)).foregroundStyle(.yellow)
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                    }
                }
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HOURLY & UV/WIND").font(.system(size: 11, weight: .bold)).foregroundStyle(.orange)
                        Text("\(snap.city) • \(snap.isLoaded ? weather.formattedTemp(snap.temperature) : "--°")")
                            .font(.system(size: size == .size4x3 ? 28 : 20, weight: .bold))
                    }
                    Spacer()
                    Image(systemName: snap.icon).symbolRenderingMode(.multicolor).font(.system(size: 36))
                }
                HStack(spacing: 10) {
                    metricBox(title: "UV INDEX", value: "\(Int(snap.uvIndex.rounded()))", icon: "sun.max.fill", color: .yellow)
                    metricBox(title: "WIND", value: snap.isLoaded ? weather.formattedWind(snap.windSpeed) : "--", icon: "wind", color: .cyan)
                    metricBox(title: "HUMIDITY", value: "\(snap.humidity)%", icon: "humidity.fill", color: .blue)
                }
                if !snap.hourly.isEmpty {
                    StockSparklineView(
                        values: snap.hourly.map(\.temperature),
                        color: .orange,
                        style: "area",
                        unit: "°",
                        showMinMax: true
                    )
                    .frame(height: size == .size2x2 ? 64 : 100)
                }
                HStack(spacing: 8) {
                    ForEach(snap.hourly.prefix(4)) { hr in
                        VStack(spacing: 5) {
                            Text(hr.timeLabel).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                            Image(systemName: hr.icon).symbolRenderingMode(.multicolor).font(.system(size: 20))
                            Text(weather.formattedTemp(hr.temperature)).font(.system(size: 13.5, weight: .bold).monospacedDigit())
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                    }
                }
            }
            .padding(20)
        }
    }

    private func metricBox(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10)).foregroundStyle(color)
                Text(title).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
            }
            Text(value).font(.system(size: 16, weight: .bold).monospacedDigit()).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.adaptiveForegroundColor.opacity(0.08)))
    }
}

// MARK: - 4. Analog + Digital Hybrid Clock (7 Bespoke Sizes)

private struct StockAnalogDigitalClockView: View {
    let size: WidgetSize
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { ctx in
            clockContent(now: ctx.date)
        }
    }

    @ViewBuilder
    private func clockContent(now: Date) -> some View {
        switch size {
        case .size1x1:
            StockAnalogDialView(date: now, diameter: 128, accent: Color(red: 0.49, green: 0.83, blue: 0.99))
        case .size2x1:
            HStack(spacing: 18) {
                StockAnalogDialView(date: now, diameter: 116, accent: .cyan)
                VStack(alignment: .leading, spacing: 3) {
                    Text(now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: 40, weight: .bold).monospacedDigit())
                    Text(now, format: .dateTime.weekday(.wide))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(now, format: .dateTime.month(.abbreviated).day().second())
                        .font(.system(size: 11.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
        case .size3x1:
            HStack(spacing: 22) {
                StockAnalogDialView(date: now, diameter: 122, accent: .cyan)
                VStack(alignment: .leading, spacing: 4) {
                    Text(now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
                        .font(.system(size: 46, weight: .bold).monospacedDigit())
                    Text(now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer()
            }
            .padding(20)
        case .size2x2:
            VStack(spacing: 14) {
                StockAnalogDialView(date: now, diameter: 180, accent: .cyan)
                VStack(spacing: 2) {
                    Text(now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
                        .font(.system(size: 28, weight: .bold).monospacedDigit())
                    Text(now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
            }
            .padding(20)
        case .size3x2, .size3x3, .size4x3:
            let dial: CGFloat = size == .size3x2 ? 220 : (size == .size3x3 ? 250 : 300)
            HStack(spacing: 28) {
                StockAnalogDialView(date: now, diameter: dial, accent: .cyan)
                VStack(alignment: .leading, spacing: 8) {
                    Text(now, format: .dateTime.weekday(.wide))
                        .textCase(.uppercase)
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(.cyan)
                    Text(now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: size == .size4x3 ? 72 : 54, weight: .bold).monospacedDigit())
                    Text(now, format: .dateTime.second(.twoDigits))
                        .font(.system(size: 20, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                    Text(now, format: .dateTime.month(.wide).day().year())
                        .font(.system(size: 16, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer(minLength: 0)
            }
            .padding(28)
        }
    }
}

// MARK: - 5. Minimal Flip/Digital Desk Clock (7 Bespoke Sizes)

private struct StockMinimalDeskClockView: View {
    let size: WidgetSize
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { ctx in
            deskClockContent(now: ctx.date)
        }
    }

    @ViewBuilder
    private func deskClockContent(now: Date) -> some View {
        let cal = Calendar.current
        let hh = String(format: "%02d", cal.component(.hour, from: now))
        let mm = String(format: "%02d", cal.component(.minute, from: now))
        let ss = String(format: "%02d", cal.component(.second, from: now))

        switch size {
        case .size1x1:
            VStack(spacing: 4) {
                Text(hh).font(.system(size: 38, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
                Text(mm).font(.system(size: 38, weight: .light).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).minimumScaleFactor(0.75)
                Text(now, format: .dateTime.weekday(.abbreviated).day()).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.cyan).lineLimit(1)
            }
            .padding(12)
        case .size2x1, .size3x1:
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    flipTile(hh, font: size == .size3x1 ? 66 : 52)
                    Text(":").font(.system(size: 36, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                    flipTile(mm, font: size == .size3x1 ? 66 : 52)
                    if size == .size3x1 {
                        Text(":").font(.system(size: 36, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                        flipTile(ss, font: 66, accent: .cyan)
                    } else {
                        VStack(spacing: 2) {
                            Text("SEC").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                            Text(ss).font(.system(size: 22, weight: .bold).monospacedDigit()).foregroundStyle(.cyan)
                        }
                        .frame(width: 52).frame(maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                    }
                }
                HStack {
                    Text(now, format: .dateTime.weekday(.wide).month(.wide).day()).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                    Spacer()
                    Text(now, format: .dateTime.hour().minute()).font(.system(size: 11.5, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
            }
            .padding(16)
        case .size2x2, .size3x2, .size3x3, .size4x3:
            let fSize: CGFloat = size == .size2x2 ? 78 : (size == .size4x3 ? 136 : 108)
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    flipTile(hh, font: fSize)
                    flipTile(mm, font: fSize)
                    if size == .size3x2 || size == .size4x3 {
                        flipTile(ss, font: fSize * 0.72, accent: .cyan)
                    }
                }
                HStack {
                    Text(now, format: .dateTime.weekday(.wide).month(.wide).day().year())
                        .font(.system(size: size == .size4x3 ? 18 : 14, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                    Spacer()
                    Text("SEC \(ss)").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(.cyan)
                }
            }
            .padding(22)
        }
    }

    private func flipTile(_ text: String, font: CGFloat, accent: Color? = nil) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.adaptiveForegroundColor.opacity(0.11))
            Text(text)
                .font(.system(size: font, weight: .bold).monospacedDigit())
                .foregroundStyle(accent ?? theme.adaptiveForegroundColor)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Rectangle().fill(Color.black.opacity(0.18)).frame(height: 1.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 6. World Clock (3–6 Cities, 7 Bespoke Sizes)

private struct StockWorldClockView: View {
    let size: WidgetSize
    @ObservedObject private var theme = GlassThemeStore.shared

    private let cities: [(name: String, tz: String, color: Color)] = [
        ("New York", "America/New_York", .yellow),
        ("London", "Europe/London", .cyan),
        ("Tokyo", "Asia/Tokyo", .pink),
        ("Sydney", "Australia/Sydney", .mint),
        ("San Francisco", "America/Los_Angeles", .orange),
        ("Paris", "Europe/Paris", .purple)
    ]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15.0)) { ctx in
            worldClockContent(now: ctx.date)
        }
    }

    @ViewBuilder
    private func worldClockContent(now: Date) -> some View {
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 8) {
                Text("WORLD").font(.system(size: 10, weight: .bold)).foregroundStyle(.indigo)
                ForEach(cities.prefix(3), id: \.name) { c in
                    HStack {
                        Text(c.name.prefix(3).uppercased()).font(.system(size: 11, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                        Spacer()
                        Text(timeStr(c.tz, now)).font(.system(size: 15, weight: .bold).monospacedDigit())
                    }
                }
            }
            .padding(14)
        case .size2x1, .size3x1:
            let count = size == .size3x1 ? 4 : 3
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("WORLD CLOCK", systemImage: "globe").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.indigo)
                    Spacer()
                    Text("Local \(timeStr(TimeZone.current.identifier, now))").font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                HStack(spacing: 8) {
                    ForEach(cities.prefix(count), id: \.name) { c in
                        VStack(spacing: 5) {
                            Image(systemName: isDay(c.tz, now) ? "sun.max.fill" : "moon.stars.fill").foregroundStyle(c.color)
                            Text(timeStr(c.tz, now)).font(.system(size: 20, weight: .bold).monospacedDigit())
                            Text(c.name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(8)
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.adaptiveForegroundColor.opacity(0.09)))
                    }
                }
            }
            .padding(16)
        case .size2x2, .size3x2, .size3x3, .size4x3:
            let count = (size == .size2x2) ? 4 : 6
            let cols = (size == .size4x3 || size == .size3x2) ? 3 : 2
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("WORLD CLOCK", systemImage: "globe.americas.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.indigo)
                    Spacer()
                    Text(now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()).font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: cols), spacing: 10) {
                    ForEach(cities.prefix(count), id: \.name) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(c.name).font(.system(size: 12.5, weight: .bold)).lineLimit(1)
                                Spacer()
                                Image(systemName: isDay(c.tz, now) ? "sun.max.fill" : "moon.stars.fill").foregroundStyle(c.color)
                            }
                            Text(timeStr(c.tz, now)).font(.system(size: size == .size4x3 ? 30 : 24, weight: .bold).monospacedDigit())
                            Text(tzOffset(c.tz, now)).font(.system(size: 10.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.adaptiveForegroundColor.opacity(0.08)))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
        }
    }

    private func timeStr(_ tz: String, _ date: Date) -> String {
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: tz); f.dateFormat = "HH:mm"; return f.string(from: date)
    }
    private func isDay(_ tz: String, _ date: Date) -> Bool {
        var cal = Calendar.current; cal.timeZone = TimeZone(identifier: tz) ?? .current
        let h = cal.component(.hour, from: date); return h >= 6 && h < 19
    }
    private func tzOffset(_ tz: String, _ date: Date) -> String {
        let sec = (TimeZone(identifier: tz)?.secondsFromGMT(for: date) ?? 0) - TimeZone.current.secondsFromGMT(for: date)
        let hrs = sec / 3600
        return hrs == 0 ? "Same time" : String(format: "%+dh", hrs)
    }
}

// MARK: - 7. Daylight Sun Arc Progress (7 Bespoke Sizes)

private struct StockSunArcProgressView: View {
    let size: WidgetSize
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30.0)) { ctx in
            sunArcContent(now: ctx.date)
        }
    }

    @ViewBuilder
    private func sunArcContent(now: Date) -> some View {
        let frac = WidgetTokenContext.dayFraction(now)
        let pct = Int((frac * 100).rounded())
        let rem = WidgetTokenContext.dayRemainingText(now)

        switch size {
        case .size1x1:
            VStack(spacing: 8) {
                StockSunArcView(fraction: frac).frame(height: 58)
                Text("\(pct)%").font(.system(size: 30, weight: .bold).monospacedDigit())
                Text(rem).font(.system(size: 10, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
            }
            .padding(14)
        case .size2x1, .size3x1:
            VStack(alignment: .leading, spacing: 8) {
                StockSunArcView(fraction: frac).frame(height: 76)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(pct) %").font(.system(size: 32, weight: .bold).monospacedDigit())
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(rem).font(.system(size: 12.5, weight: .semibold))
                        Text(now, format: .dateTime.weekday(.wide).month(.abbreviated).day()).font(.system(size: 10.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                    }
                }
            }
            .padding(18)
        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("DAYLIGHT PROGRESS", systemImage: "sun.max.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.yellow)
                    Spacer()
                    Text(now, format: .dateTime.hour().minute()).font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                StockSunArcView(fraction: frac).frame(maxHeight: .infinity)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(pct)%").font(.system(size: size == .size4x3 ? 56 : 42, weight: .bold).monospacedDigit())
                    Text("of day complete").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
                    Spacer()
                    Text(rem).font(.system(size: 14, weight: .semibold).monospacedDigit())
                }
                ProgressView(value: frac).tint(.yellow)
            }
            .padding(22)
        }
    }
}

// MARK: - 8. Live Photo Frame (7 Bespoke Sizes)

private struct StockPhotoFrameView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let _ = systemData.photoCycleSeed
        let path = systemData.randomPhotoPath()
        ZStack(alignment: .bottomLeading) {
            if let path, let img = NSImage(contentsOfFile: path) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            } else {
                LinearGradient(colors: [Color(red: 0.16, green: 0.24, blue: 0.42), Color(red: 0.28, green: 0.16, blue: 0.36)], startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: size == .size1x1 ? 24 : 34))
                    Text("No photos in source")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Button("Choose Folder…") {
                        systemData.choosePhotoSourceWithPanel()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.20)))
                    .help("Pick a photo folder or image via Finder")
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if path != nil {
                HStack(spacing: 6) {
                    Image(systemName: "photo.fill").font(.system(size: 10)).foregroundStyle(.white)
                    if size != .size1x1 {
                        Text("Tap for next")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.45)))
                .padding(10)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if path != nil {
                systemData.cycleNextPhoto()
            } else {
                systemData.choosePhotoSourceWithPanel()
            }
        }
        .help("Tap to cycle to the next photo (or pick a folder in Settings/Inspector)")
    }
}

// MARK: - 9. GPU & CPU Live Telemetry Graphs (7 Bespoke Sizes)

private struct StockGPUCPUGraphsView: View {
    let size: WidgetSize
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let gpuPct = Int((metrics.gpuUsage * 100).rounded())
        let cpuPct = Int((metrics.cpuUsage * 100).rounded())

        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("GPU").font(.system(size: 11, weight: .bold)).foregroundStyle(.green)
                    Spacer()
                    Text("\(gpuPct)%").font(.system(size: 15, weight: .bold).monospacedDigit())
                }
                StockSparklineView(values: metrics.gpuHistory, color: .green, unit: "%", fixedMin: 0, fixedMax: 100, showMinMax: false)
                    .frame(height: 36)
                HStack {
                    Text("CPU").font(.system(size: 11, weight: .bold)).foregroundStyle(.blue)
                    Spacer()
                    Text("\(cpuPct)%").font(.system(size: 15, weight: .bold).monospacedDigit())
                }
                StockSparklineView(values: metrics.cpuHistory, color: .blue, unit: "%", fixedMin: 0, fixedMax: 100, showMinMax: false)
                    .frame(height: 36)
            }
            .padding(14)

        case .size2x1, .size3x1:
            HStack(spacing: 14) {
                graphCard(title: "GPU • \(metrics.gpuName)", value: "\(gpuPct)%", series: metrics.gpuHistory, color: .green)
                graphCard(title: "CPU Load", value: "\(cpuPct)%", series: metrics.cpuHistory, color: .blue)
                if size == .size3x1 {
                    graphCard(title: "RAM", value: "\(Int((metrics.ramUsage * 100).rounded()))%", series: metrics.ramHistory, color: .purple)
                }
            }
            .padding(14)

        case .size2x2:
            VStack(alignment: .leading, spacing: 10) {
                graphSection(icon: "gpu", title: metrics.gpuName, value: "GPU \(gpuPct)%", series: metrics.gpuHistory, color: .green, height: 92)
                Divider().opacity(0.14)
                graphSection(icon: "cpu", title: "CPU Load", value: "\(cpuPct)%", series: metrics.cpuHistory, color: .blue, height: 92)
                HStack {
                    Text(String(format: "RAM %.1f / %.0f GB", metrics.ramUsedGB, metrics.ramTotalGB)).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                    Spacer()
                    Text("Up \(metrics.uptimeShortText)").font(.system(size: 11)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
            }
            .padding(18)

        case .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("\(metrics.gpuName) Telemetry", systemImage: "chart.xyaxis.line").font(.system(size: 14, weight: .bold))
                    Spacer()
                    Text("Thermal: \(metrics.cpuTemperatureText) • Up \(metrics.uptimeShortText)")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                HStack(spacing: 16) {
                    graphSection(icon: "gpu", title: "GPU Utilization", value: "\(gpuPct)%", series: metrics.gpuHistory, color: .green, height: size == .size3x2 ? 110 : 165)
                    graphSection(icon: "cpu", title: "CPU Utilization", value: "\(cpuPct)%", series: metrics.cpuHistory, color: .blue, height: size == .size3x2 ? 110 : 165)
                }
                if size == .size3x3 || size == .size4x3 {
                    Divider().opacity(0.14)
                    graphSection(icon: "memorychip", title: String(format: "Memory Pressure (%.1f / %.0f GB)", metrics.ramUsedGB, metrics.ramTotalGB), value: "\(Int((metrics.ramUsage * 100).rounded()))%", series: metrics.ramHistory, color: .purple, height: 140)
                }
            }
            .padding(22)
        }
    }

    private func graphCard(title: String, value: String, series: [Double], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 11, weight: .bold)).lineLimit(1)
                Spacer()
                Text(value).font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(color)
            }
            StockSparklineView(values: series, color: color, unit: "%", fixedMin: 0, fixedMax: 100, showMinMax: true)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(theme.adaptiveForegroundColor.opacity(0.07)))
    }

    private func graphSection(icon: String, title: String, value: String, series: [Double], color: Color, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon).foregroundStyle(color)
                Text(title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                Spacer()
                Text(value).font(.system(size: 14, weight: .bold).monospacedDigit()).foregroundStyle(color)
            }
            StockSparklineView(values: series, color: color, unit: "%", fixedMin: 0, fixedMax: 100, showMinMax: true)
                .frame(height: height)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 10. Battery Charging & Power Wattage Monitor (7 Bespoke Sizes)

private struct StockBatteryPowerView: View {
    let size: WidgetSize
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject private var theme = GlassThemeStore.shared

    private var pct: Int { Int((metrics.batteryLevel * 100).rounded()) }
    private var ringColor: Color {
        if metrics.batteryIsCharging { return .green }
        if pct <= 20 { return .red }
        if pct <= 40 { return .orange }
        return .green
    }

    var body: some View {
        switch size {
        case .size1x1:
            VStack(spacing: 6) {
                StockRingView(progress: metrics.batteryLevel, color: ringColor, diameter: 96, lineWidth: 9, centerLabel: "\(pct)%", subLabel: metrics.batteryWattage)
                Text(metrics.batteryState).font(.system(size: 11.5, weight: .bold)).lineLimit(1)
            }
            .padding(14)

        case .size2x1:
            HStack(spacing: 14) {
                StockRingView(progress: metrics.batteryLevel, color: ringColor, diameter: 94, lineWidth: 9, centerLabel: "\(pct)%")
                VStack(alignment: .leading, spacing: 4) {
                    Label(metrics.batteryState, systemImage: metrics.batteryIcon).font(.system(size: 13.5, weight: .bold)).foregroundStyle(ringColor).lineLimit(1).truncationMode(.tail)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(metrics.batteryWattage).font(.system(size: 20, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 4)
                        Text(metrics.batteryTimeRemaining).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Divider().opacity(0.14)
                    HStack(spacing: 6) {
                        Text("Health \(metrics.batteryHealth)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Text("\(metrics.batteryCycles) cycles").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
            }
            .padding(16)

        case .size3x1:
            HStack(spacing: 18) {
                StockRingView(progress: metrics.batteryLevel, color: ringColor, diameter: 110, lineWidth: 10, centerLabel: "\(pct)%")
                VStack(alignment: .leading, spacing: 6) {
                    Label(metrics.batteryState, systemImage: metrics.batteryIcon).font(.system(size: 16, weight: .bold)).foregroundStyle(ringColor)
                    Text(metrics.batteryWattage).font(.system(size: 28, weight: .bold).monospacedDigit())
                    Text("ETA: \(metrics.batteryTimeRemaining) • Health \(metrics.batteryHealth) • \(metrics.batteryCycles) cycles")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Spacer()
                StockSparklineView(values: metrics.batteryHistory, color: ringColor, unit: "%", fixedMin: 0, fixedMax: 100, showMinMax: false)
                    .frame(width: 110, height: 80)
            }
            .padding(18)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 18) {
                    StockRingView(progress: metrics.batteryLevel, color: ringColor, diameter: size == .size2x2 ? 110 : 140, lineWidth: 11, centerLabel: "\(pct)%", subLabel: metrics.batteryState)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("POWER FLOW").font(.system(size: 10.5, weight: .bold)).foregroundStyle(ringColor)
                        Text(metrics.batteryWattage).font(.system(size: size == .size4x3 ? 42 : 30, weight: .bold).monospacedDigit())
                        Text("Time: \(metrics.batteryTimeRemaining)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                        Text("Health \(metrics.batteryHealth) • \(metrics.batteryCycles) cycles")
                            .font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor)
                    }
                    Spacer(minLength: 0)
                }
                Divider().opacity(0.14)
                Text("CHARGE HISTORY").font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                StockSparklineView(values: metrics.batteryHistory, color: ringColor, unit: "%", fixedMin: 0, fixedMax: 100, showMinMax: true)
                    .frame(maxHeight: .infinity)
            }
            .padding(22)
        }
    }
}

// MARK: - 11. System Vitals Rings (7 Bespoke Sizes)

private struct StockSystemVitalsView: View {
    let size: WidgetSize
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let cpu = Int((metrics.cpuUsage * 100).rounded())
        let gpu = Int((metrics.gpuUsage * 100).rounded())
        let ram = Int((metrics.ramUsage * 100).rounded())
        let bat = Int((metrics.batteryLevel * 100).rounded())

        switch size {
        case .size1x1:
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                StockRingView(progress: metrics.cpuUsage, color: .blue, diameter: 58, lineWidth: 6, centerLabel: "\(cpu)%", subLabel: "CPU")
                StockRingView(progress: metrics.gpuUsage, color: .green, diameter: 58, lineWidth: 6, centerLabel: "\(gpu)%", subLabel: "GPU")
                StockRingView(progress: metrics.ramUsage, color: .purple, diameter: 58, lineWidth: 6, centerLabel: "\(ram)%", subLabel: "RAM")
                StockRingView(progress: metrics.batteryLevel, color: .mint, diameter: 58, lineWidth: 6, centerLabel: "\(bat)%", subLabel: "BAT")
            }
            .padding(14)

        case .size2x1, .size3x1:
            let d: CGFloat = size == .size3x1 ? 92 : 66
            HStack(spacing: size == .size3x1 ? 22 : 12) {
                ringTile("CPU", metrics.cpuUsage, "\(cpu)%", .blue, d)
                ringTile("GPU", metrics.gpuUsage, "\(gpu)%", .green, d)
                ringTile("RAM", metrics.ramUsage, "\(ram)%", .purple, d)
                ringTile("BAT", metrics.batteryLevel, "\(bat)%", .mint, d)
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            let d: CGFloat = size == .size2x2 ? 96 : (size == .size4x3 ? 132 : 114)
            VStack(spacing: 14) {
                HStack {
                    Label("System Vitals", systemImage: "cpu").font(.system(size: 14, weight: .bold))
                    Spacer()
                    Text("Up \(metrics.uptimeShortText) • \(metrics.cpuTemperatureText)").font(.system(size: 11.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Divider().opacity(0.14)
                let cols = (size == .size3x2 || size == .size4x3) ? 4 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 16) {
                    ringTile("CPU Load", metrics.cpuUsage, "\(cpu)%", .blue, d)
                    ringTile("GPU • \(metrics.gpuName)", metrics.gpuUsage, "\(gpu)%", .green, d)
                    ringTile(String(format: "RAM %.1fGB", metrics.ramUsedGB), metrics.ramUsage, "\(ram)%", .purple, d)
                    ringTile(metrics.batteryState, metrics.batteryLevel, "\(bat)%", .mint, d)
                }
                if size == .size3x3 || size == .size4x3 {
                    Divider().opacity(0.14)
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("SSD Free").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                            Text(String(format: "%.0f GB / %.0f GB", metrics.diskFreeGB, metrics.diskTotalGB)).font(.system(size: 14, weight: .bold).monospacedDigit())
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("Network").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                            Text("↓ \(metrics.formattedNetworkDown)  ↑ \(metrics.formattedNetworkUp)").font(.system(size: 14, weight: .bold).monospacedDigit())
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func ringTile(_ label: String, _ progress: Double, _ value: String, _ color: Color, _ diameter: CGFloat) -> some View {
        VStack(spacing: 6) {
            StockRingView(progress: progress, color: color, diameter: diameter, lineWidth: max(6, diameter * 0.095), centerLabel: value)
            Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
        }
    }
}

// MARK: - 12. Live Network Speed & Disk Storage (7 Bespoke Sizes)

private struct StockNetworkDiskView: View {
    let size: WidgetSize
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 8) {
                Label(metrics.formattedNetworkDown, systemImage: "arrow.down.circle.fill").font(.system(size: 13.5, weight: .bold).monospacedDigit()).foregroundStyle(.cyan)
                Label(metrics.formattedNetworkUp, systemImage: "arrow.up.circle.fill").font(.system(size: 13.5, weight: .bold).monospacedDigit()).foregroundStyle(.purple)
                Spacer(minLength: 0)
                Text(String(format: "SSD %.0f GB free", metrics.diskFreeGB)).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                ProgressView(value: metrics.diskUsedFraction).tint(.cyan)
            }
            .padding(14)

        case .size2x1, .size3x1:
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    Label(metrics.formattedNetworkDown, systemImage: "arrow.down.circle.fill").font(.system(size: 13.5, weight: .bold).monospacedDigit()).foregroundStyle(.cyan)
                    Label(metrics.formattedNetworkUp, systemImage: "arrow.up.circle.fill").font(.system(size: 13.5, weight: .bold).monospacedDigit()).foregroundStyle(.purple)
                    Spacer()
                    Text(String(format: "%.0f GB free", metrics.diskFreeGB)).font(.system(size: 12, weight: .bold).monospacedDigit())
                }
                StockSparklineView(values: metrics.netDownHistory, color: .cyan, style: "bar", unit: "K", showMinMax: true).frame(height: 58)
                ProgressView(value: metrics.diskUsedFraction).tint(.cyan)
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Network & Storage", systemImage: "network").font(.system(size: 14, weight: .bold))
                    Spacer()
                    Text("IP \(metrics.localIPAddress)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Download", systemImage: "arrow.down.circle.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.cyan)
                        Text(metrics.formattedNetworkDown).font(.system(size: 20, weight: .bold).monospacedDigit())
                        StockSparklineView(values: metrics.netDownHistory, color: .cyan, style: "area", unit: "K", showMinMax: true).frame(height: size == .size2x2 ? 68 : 110)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Upload", systemImage: "arrow.up.circle.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.purple)
                        Text(metrics.formattedNetworkUp).font(.system(size: 20, weight: .bold).monospacedDigit())
                        StockSparklineView(values: metrics.netUpHistory, color: .purple, style: "area", unit: "K", showMinMax: true).frame(height: size == .size2x2 ? 68 : 110)
                    }
                }
                Divider().opacity(0.14)
                HStack {
                    Label("Macintosh HD", systemImage: "internaldrive.fill").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.0f GB free of %.0f GB", metrics.diskFreeGB, metrics.diskTotalGB))
                        .font(.system(size: 12.5, weight: .bold).monospacedDigit()).foregroundStyle(.cyan)
                }
                ProgressView(value: metrics.diskUsedFraction).tint(.cyan)
            }
            .padding(20)
        }
    }
}

// MARK: - 13. Wi-Fi & Bluetooth Quick Toggles (7 Bespoke Sizes)

private struct StockWiFiBluetoothView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        switch size {
        case .size1x1:
            VStack(spacing: 10) {
                togglePill(icon: systemData.wifiEnabled ? "wifi" : "wifi.slash", title: "Wi-Fi", sub: systemData.wifiEnabled ? "On" : "Off", active: systemData.wifiEnabled, color: .blue) { systemData.toggleWiFi() }
                togglePill(icon: systemData.bluetoothEnabled ? "dot.radiowaves.left.and.right" : "bolt.slash.fill", title: "Bluetooth", sub: systemData.bluetoothEnabled ? "On" : "Off", active: systemData.bluetoothEnabled, color: .indigo) { systemData.toggleBluetooth() }
            }
            .padding(12)

        case .size2x1, .size3x1:
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    togglePill(icon: systemData.wifiEnabled ? "wifi" : "wifi.slash", title: "Wi-Fi", sub: systemData.wifiEnabled ? systemData.wifiDisplayName : "Off", active: systemData.wifiEnabled, color: .blue) { systemData.toggleWiFi() }
                    togglePill(icon: systemData.bluetoothEnabled ? "dot.radiowaves.left.and.right" : "bolt.slash.fill", title: "Bluetooth", sub: systemData.bluetoothEnabled ? "\(systemData.connectedBluetoothDevices.count) linked" : "Off", active: systemData.bluetoothEnabled, color: .indigo) { systemData.toggleBluetooth() }
                    if size == .size3x1 {
                        togglePill(icon: metrics.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", title: "Audio", sub: metrics.isMuted ? "Muted" : metrics.formattedVolume, active: !metrics.isMuted, color: .pink) { metrics.toggleSystemMute() }
                    }
                }
                HStack {
                    Label("Battery \(Int((metrics.batteryLevel * 100).rounded()))% (\(metrics.batteryState))", systemImage: metrics.batteryIcon).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                    Spacer()
                    Text("IP \(metrics.localIPAddress)").font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
                }
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 14) {
                Text("CONTROL CENTER").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    togglePill(icon: systemData.wifiEnabled ? "wifi" : "wifi.slash", title: "Wi-Fi", sub: systemData.wifiEnabled ? systemData.wifiDisplayName : "Off", active: systemData.wifiEnabled, color: .blue) { systemData.toggleWiFi() }
                    togglePill(icon: systemData.bluetoothEnabled ? "dot.radiowaves.left.and.right" : "bolt.slash.fill", title: "Bluetooth", sub: systemData.bluetoothEnabled ? "\(systemData.connectedBluetoothDevices.count) devices" : "Off", active: systemData.bluetoothEnabled, color: .indigo) { systemData.toggleBluetooth() }
                    togglePill(icon: metrics.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", title: "Sound", sub: metrics.isMuted ? "Muted" : metrics.formattedVolume, active: !metrics.isMuted, color: .pink) { metrics.toggleSystemMute() }
                    togglePill(icon: metrics.batteryIcon, title: "Power", sub: "\(Int((metrics.batteryLevel * 100).rounded()))% • \(metrics.batteryWattage)", active: metrics.batteryIsCharging, color: .green) { metrics.refreshBatteryImmediately() }
                }
                Spacer(minLength: 0)
                HStack {
                    Text("Signal: \(systemData.wifiRSSI != 0 ? "\(systemData.wifiRSSI) dBm" : "—")")
                    Spacer()
                    Text("Local IP: \(metrics.localIPAddress)")
                }
                .font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
            }
            .padding(20)
        }
    }

    private func togglePill(icon: String, title: String, sub: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(active ? color : theme.adaptiveSecondaryColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                    Text(sub).font(.system(size: 10.5)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(active ? color.opacity(0.24) : theme.adaptiveForegroundColor.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Toggle \(title)")
    }
}

// MARK: - 14. Frequent Apps Launcher Dock (7 Bespoke Sizes)

private struct StockFrequentAppsView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let cols: Int = {
            switch size {
            case .size1x1: return 2
            case .size2x1: return 4
            case .size3x1: return 6
            case .size2x2: return 3
            case .size3x2, .size3x3, .size4x3: return 3
            }
        }()
        let maxCount: Int = (size == .size1x1 || size == .size2x1) ? 4 : 6
        let iconDim: CGFloat = (size == .size1x1) ? 40 : (size == .size4x3 ? 64 : 46)

        VStack(alignment: .leading, spacing: 10) {
            if size != .size1x1 {
                Label("FREQUENT APPS", systemImage: "square.grid.3x2.fill")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.cyan)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 12) {
                ForEach(systemData.frequentApps.prefix(maxCount)) { app in
                    Button {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleId) {
                            NSWorkspace.shared.openApplication(at: url, configuration: .init())
                        }
                    } label: {
                        VStack(spacing: 4) {
                            if let img = app.icon {
                                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: iconDim, height: iconDim)
                            } else {
                                Image(systemName: "app.fill").font(.system(size: iconDim * 0.7))
                            }
                            if size != .size1x1 {
                                Text(app.name).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Launch \(app.name)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(size == .size1x1 ? 14 : 18)
    }
}

// MARK: - 15. Screen Time & App Usage Tracker (NEW — 7 Bespoke Sizes)

private struct StockScreenTimeView: View {
    let size: WidgetSize
    @ObservedObject var systemData: SystemDataService
    @ObservedObject private var theme = GlassThemeStore.shared

    private var totalFormatted: String { formatDuration(systemData.totalScreenTimeSeconds) }

    var body: some View {
        switch size {
        case .size1x1:
            VStack(alignment: .leading, spacing: 6) {
                Label("SCREEN TIME", systemImage: "hourglass").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.purple)
                Text(totalFormatted).font(.system(size: 28, weight: .bold).monospacedDigit()).minimumScaleFactor(0.7).lineLimit(1)
                Spacer(minLength: 0)
                if let top = systemData.appUsageToday.first {
                    Text("Top: \(top.name)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                } else {
                    Text("Tracking active apps…").font(.system(size: 10.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
            }
            .padding(14)

        case .size2x1, .size3x1:
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("SCREEN TIME", systemImage: "hourglass").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.purple)
                    Text(totalFormatted).font(.system(size: 32, weight: .bold).monospacedDigit())
                    Text("Today's Active Focus").font(.system(size: 11)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                .frame(width: 134, alignment: .leading)
                Divider().opacity(0.16)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(systemData.appUsageToday.prefix(3)) { entry in
                        usageRow(entry, compact: true)
                    }
                    if systemData.appUsageToday.isEmpty {
                        Text("Switch apps to record usage").font(.system(size: 11.5)).foregroundStyle(theme.adaptiveSecondaryColor)
                    }
                }
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            let limit = (size == .size2x2) ? 4 : 6
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("SCREEN TIME TODAY", systemImage: "hourglass.bottomhalf.filled").font(.system(size: 11, weight: .bold)).foregroundStyle(.purple)
                        Text(totalFormatted).font(.system(size: size == .size4x3 ? 40 : 30, weight: .bold).monospacedDigit())
                    }
                    Spacer()
                    Text("\(systemData.appUsageToday.count) apps").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.adaptiveSecondaryColor)
                }
                Divider().opacity(0.14)
                VStack(spacing: 10) {
                    ForEach(systemData.appUsageToday.prefix(limit)) { entry in
                        usageRow(entry, compact: false)
                    }
                    if systemData.appUsageToday.isEmpty {
                        Text("Tracking active frontmost apps automatically…").font(.system(size: 12)).foregroundStyle(theme.adaptiveSecondaryColor)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
        }
    }

    private func usageRow(_ entry: AppUsageEntry, compact: Bool) -> some View {
        let frac = Double(entry.seconds) / Double(max(1, systemData.totalScreenTimeSeconds))
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let icon = entry.icon {
                    Image(nsImage: icon).resizable().frame(width: compact ? 14 : 18, height: compact ? 14 : 18)
                }
                Text(entry.name).font(.system(size: compact ? 11.5 : 13, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(formatDuration(entry.seconds)).font(.system(size: compact ? 11 : 12, weight: .bold).monospacedDigit()).foregroundStyle(theme.adaptiveSecondaryColor)
            }
            ProgressView(value: min(1, max(0.03, frac))).tint(.purple)
        }
    }

    private func formatDuration(_ secs: Int) -> String {
        let h = secs / 3600
        let m = (secs % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m" }
        return "\(secs)s"
    }
}

// MARK: - 16. Live Audio Output & Volume / Mic Mixer (NEW — 7 Bespoke Sizes)

private struct StockAudioMixerView: View {
    let size: WidgetSize
    @ObservedObject var metrics: SystemMetricsService
    @ObservedObject private var theme = GlassThemeStore.shared

    var body: some View {
        let volPct = Int((metrics.volumeLevel * 100).rounded())
        let volBinding = Binding<Double>(
            get: { metrics.volumeLevel },
            set: { metrics.setSystemVolume($0) }
        )

        switch size {
        case .size1x1:
            VStack(spacing: 8) {
                Button { metrics.toggleSystemMute() } label: {
                    Image(systemName: metrics.isMuted ? "speaker.slash.fill" : "speaker.wave.3.fill")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(metrics.isMuted ? .red : .pink)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(theme.adaptiveForegroundColor.opacity(0.10)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(metrics.isMuted ? "Unmute system audio" : "Mute system audio")
                Text(metrics.isMuted ? "Muted" : "\(volPct)%").font(.system(size: 18, weight: .bold).monospacedDigit())
                Text(metrics.audioOutputDeviceName).font(.system(size: 10)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
            }
            .padding(14)

        case .size2x1, .size3x1:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(metrics.audioOutputDeviceName, systemImage: "hifispeaker.fill").font(.system(size: 13, weight: .bold)).lineLimit(1)
                    Spacer()
                    Text(metrics.isMuted ? "MUTED" : "\(volPct)%").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(.pink)
                }
                HStack(spacing: 10) {
                    Button { metrics.toggleSystemMute() } label: {
                        Image(systemName: metrics.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 34, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(theme.adaptiveForegroundColor.opacity(0.10)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Toggle Mute")
                    Slider(value: volBinding, in: 0...1).tint(.pink)
                }
                HStack {
                    Label("Mic: \(metrics.audioInputDeviceName)", systemImage: "mic.fill").font(.system(size: 11)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                    Spacer()
                    HStack(spacing: 6) {
                        volStepBtn("-10%", -0.10)
                        volStepBtn("+10%", 0.10)
                    }
                }
            }
            .padding(16)

        case .size2x2, .size3x2, .size3x3, .size4x3:
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("AUDIO MIXER", systemImage: "slider.vertical.3").font(.system(size: 12, weight: .bold)).foregroundStyle(.pink)
                    Spacer()
                    Button { metrics.toggleSystemMute() } label: {
                        Label(metrics.isMuted ? "Unmute" : "Mute", systemImage: metrics.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(metrics.isMuted ? Color.red.opacity(0.32) : theme.adaptiveForegroundColor.opacity(0.12)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Mute or unmute system output")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("OUTPUT DEVICE").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.adaptiveSecondaryColor)
                    HStack {
                        Text(metrics.audioOutputDeviceName).font(.system(size: 16, weight: .bold)).lineLimit(1)
                        Spacer()
                        Text("\(volPct)%").font(.system(size: 22, weight: .bold).monospacedDigit()).foregroundStyle(.pink)
                    }
                    Slider(value: volBinding, in: 0...1).tint(.pink)
                }
                HStack(spacing: 8) {
                    ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { level in
                        Button("\(Int(level * 100))%") { metrics.setSystemVolume(level) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(theme.adaptiveForegroundColor.opacity(0.10)))
                            .contentShape(Rectangle())
                            .help("Set volume to \(Int(level * 100))%")
                    }
                }
                Divider().opacity(0.14)
                HStack {
                    Label("Input Mic: \(metrics.audioInputDeviceName)", systemImage: "mic.fill")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.adaptiveSecondaryColor).lineLimit(1)
                    Spacer()
                }
                Spacer(minLength: 0)
            }
            .padding(20)
        }
    }

    private func volStepBtn(_ label: String, _ delta: Double) -> some View {
        Button(label) { metrics.setSystemVolume(metrics.volumeLevel + delta) }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(theme.adaptiveForegroundColor.opacity(0.12)))
            .contentShape(Rectangle())
            .help("Adjust volume by \(label)")
    }
}
