import SwiftUI
import AppKit

// MARK: - PreferenceKey for Reporting Playback Button Frames

private struct ControlButtonFramesKey: PreferenceKey {
    static let defaultValue: [ControlButtonFrame] = []
    static func reduce(value: inout [ControlButtonFrame], nextValue: () -> [ControlButtonFrame]) {
        value.append(contentsOf: nextValue())
    }
}

private struct LyricLineFramesKey: PreferenceKey {
    static let defaultValue: [LyricLineFrame] = []
    static func reduce(value: inout [LyricLineFrame], nextValue: () -> [LyricLineFrame]) {
        value.append(contentsOf: nextValue())
    }
}

private struct ProgressBarFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

private struct ReportControlFrame: ViewModifier {
    let action: MediaControlAction

    func body(content: Content) -> some View {
        content.background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: ControlButtonFramesKey.self,
                    value: [ControlButtonFrame(
                        id: action.rawValue,
                        rect: geo.frame(in: .named("WidgetPaneWindowSpace"))
                    )]
                )
            }
        )
    }
}

// MARK: - Main Widget View

struct MusicLyricsWidgetView: View {
    @ObservedObject var mediaService: MediaControlService
    @ObservedObject var settings: SettingsStore
    /// Non-observed references so 60fps audio spectrum updates and hover/scrub interactions
    /// NEVER trigger full-widget or lyrics ScrollView re-evaluations.
    let audioAnalyzer: AudioAnalyzerService
    let interactionState: ControlInteractionState
    @ObservedObject private var glassTheme = GlassThemeStore.shared

    let onAction: (MediaControlAction) -> Void
    let onSeek: (TimeInterval) -> Void
    let onSeekLyric: (TimeInterval, Int) -> Void
    let onResetPosition: () -> Void
    let onButtonFramesChanged: ([ControlButtonFrame]) -> Void
    let onLyricFramesChanged: ([LyricLineFrame]) -> Void
    let onProgressFrameChanged: (CGRect) -> Void

    private var size: WidgetSize { settings.musicWidgetSize }
    private var cardSize: CGSize { size.cardSize }
    private var cornerRadius: CGFloat {
        size == .small ? max(18, min(36, CGFloat(glassTheme.cornerRadius))) : CGFloat(glassTheme.cornerRadius)
    }
    private var isPlaying: Bool { mediaService.effectiveIsPlaying && !mediaService.track.isEmpty }

    private var syncMenuTitle: String {
        if abs(mediaService.manualSyncOffset) >= 0.05 {
            return String(format: "Lyric Sync (%+.1fs)", mediaService.manualSyncOffset)
        }
        return "Lyric Sync"
    }

    var body: some View {
        ZStack {
            glassCardBackground
                .frame(width: cardSize.width, height: cardSize.height)

            cardContent
                .frame(width: cardSize.width, height: cardSize.height, alignment: .center)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .foregroundStyle(glassTheme.adaptiveForegroundColor)
        .tint(glassTheme.adaptiveForegroundColor)
        .environment(\.glassAdaptiveForeground, glassTheme.adaptiveForegroundColor)
        .environment(\.glassAdaptiveSecondary, glassTheme.adaptiveSecondaryColor)
        .padding(WidgetSize.windowShadowInset)
        .frame(width: size.windowSize.width, height: size.windowSize.height)
        .coordinateSpace(name: "WidgetPaneWindowSpace")
        .onPreferenceChange(ControlButtonFramesKey.self) { frames in
            onButtonFramesChanged(frames)
        }
        .onPreferenceChange(ProgressBarFrameKey.self) { rect in
            onProgressFrameChanged(rect)
        }
        .contextMenu {
            widgetContextMenu
        }
        .focusEffectDisabled(true)
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: settings.musicWidgetSize)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: glassTheme.cornerRadius)
    }

    // MARK: - Universal Liquid Glass Surface (Clear / Tinted / Dark)

    @ViewBuilder
    private var glassCardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        UniversalGlassSurface(shape: shape).environment(\.colorScheme, glassTheme.preferredColorScheme)
    }

    // MARK: - Dedicated 7-Size Hand-Crafted Layouts

    @ViewBuilder
    private var cardContent: some View {
        switch size {
        case .size1x1:
            square1x1Layout
        case .size2x1:
            smallPillLayout
        case .size3x1:
            panoramic3x1Layout
        case .size2x2:
            mediumLayout
        case .size3x2:
            largeLayout
        case .size3x3:
            extraLargeLayout
        case .size4x3:
            panoramic4x3Layout
        }
    }

    // 1x1 (160x160 Compact Album Tile)
    private var square1x1Layout: some View {
        VStack(spacing: 8) {
            ArtworkView(
                artwork: mediaService.artworkImage,
                appIcon: mediaService.sourceAppIcon,
                size: 64,
                cornerRadius: 14,
                showAppBadge: false
            )
            Text(mediaService.track.isEmpty ? "Not Playing" : mediaService.track.title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(GlassThemeStore.shared.primaryTextColor)
                .lineLimit(1)
            HStack(spacing: 8) {
                transportButton(action: .previousTrack, systemName: "backward.fill", iconSize: 10.5, diameter: 26, prominent: false)
                transportButton(action: .togglePlayPause, systemName: isPlaying ? "pause.fill" : "play.fill", iconSize: 13, diameter: 32, prominent: true)
                transportButton(action: .nextTrack, systemName: "forward.fill", iconSize: 10.5, diameter: 26, prominent: false)
            }
        }
        .padding(12)
    }

    // 3x1 (512x160 Wide Media + Active Lyric Bar)
    private var panoramic3x1Layout: some View {
        VStack(spacing: 8) {
            compactHeader(
                artworkSize: 54,
                titleSize: 16,
                artistSize: 13,
                showBadge: true,
                visualizerHeight: 18
            )
            .padding(.horizontal, 18)
            .padding(.top, 14)

            if !mediaService.track.isEmpty {
                PlaybackProgressBar(
                    mediaService: mediaService,
                    duration: mediaService.track.duration,
                    isPlaying: isPlaying,
                    seekRevision: mediaService.seekRevision,
                    compact: true,
                    interactionState: interactionState,
                    onSeek: onSeek
                )
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
        }
    }

    // 4x3 (688x512 Command-Center Stage Lyrics)
    private var panoramic4x3Layout: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                ArtworkView(
                    artwork: mediaService.artworkImage,
                    appIcon: mediaService.sourceAppIcon,
                    size: 72,
                    cornerRadius: 16,
                    showAppBadge: true
                )

                VStack(alignment: .leading, spacing: 3) {
                    if mediaService.track.isEmpty {
                        Text("Not Playing")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.92))
                            .lineLimit(1)
                        Text("Waiting for media")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.55))
                            .lineLimit(1)
                    } else {
                        MarqueeText(
                            text: mediaService.track.title,
                            font: .system(size: 22, weight: .bold),
                            color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.98),
                            height: 28
                        )
                        MarqueeText(
                            text: mediaService.track.artist.isEmpty ? "Unknown Artist" : mediaService.track.artist,
                            font: .system(size: 15.5, weight: .medium),
                            color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.76),
                            height: 21
                        )
                        if !mediaService.track.album.isEmpty {
                            Text(mediaService.track.album)
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.50))
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if settings.showVisualizer && !mediaService.track.isEmpty {
                    MusicVisualizerView(
                        audioAnalyzer: audioAnalyzer,
                        isPlaying: isPlaying,
                        barCount: 8,
                        barWidth: 3.2,
                        barSpacing: 2.6,
                        maxHeight: 24,
                        glowIntensity: 0.30
                    )
                    .frame(width: 48, height: 26)
                }

                HStack(spacing: 4) {
                    transportButton(action: .previousTrack, systemName: "backward.fill", iconSize: 15, diameter: 34, prominent: false)
                    transportButton(action: .togglePlayPause, systemName: isPlaying ? "pause.fill" : "play.fill", iconSize: 17, diameter: 42, prominent: true)
                    transportButton(action: .nextTrack, systemName: "forward.fill", iconSize: 15, diameter: 34, prominent: false)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 12)

            PlaybackProgressBar(
                mediaService: mediaService,
                duration: mediaService.track.duration,
                isPlaying: isPlaying,
                seekRevision: mediaService.seekRevision,
                compact: false,
                interactionState: interactionState,
                onSeek: onSeek
            )
            .padding(.horizontal, 24)
            .padding(.bottom, 10)

            subtleDivider

            lyricsBody(fontSize: 28, lineSpacing: 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 28)
                .padding(.vertical, 8)
        }
    }

    // Small (Compact Pill)
    private var smallPillLayout: some View {
        HStack(spacing: 12) {
            ArtworkView(
                artwork: mediaService.artworkImage,
                appIcon: mediaService.sourceAppIcon,
                size: 46,
                cornerRadius: 13,
                showAppBadge: false
            )
            .id(mediaService.track.songKey)
            .transition(.opacity.combined(with: .scale(scale: 0.94)))

            VStack(alignment: .leading, spacing: 2) {
                if mediaService.track.isEmpty {
                    Text("Not Playing")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.90))
                    Text("Waiting for media")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.50))
                } else {
                    MarqueeText(
                        text: mediaService.track.title,
                        font: .system(size: 14.5, weight: .semibold),
                        color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.98),
                        height: 20
                    )
                    MarqueeText(
                        text: mediaService.track.artist.isEmpty ? "Unknown Artist" : mediaService.track.artist,
                        font: .system(size: 12, weight: .medium),
                        color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.66),
                        height: 17
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(mediaService.track.songKey)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .move(edge: .bottom)),
                removal: .opacity.combined(with: .move(edge: .top))
            ))
            .animation(.spring(response: 0.36, dampingFraction: 0.84), value: mediaService.track.songKey)

            if settings.showVisualizer && !mediaService.track.isEmpty {
                MusicVisualizerView(
                    audioAnalyzer: audioAnalyzer,
                    isPlaying: isPlaying,
                    barCount: 5,
                    barWidth: 2.7,
                    barSpacing: 2.2,
                    maxHeight: 16,
                    glowIntensity: 0.28
                )
                .frame(width: 26, height: 18)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }

            transportButton(
                action: .togglePlayPause,
                systemName: isPlaying ? "pause.fill" : "play.fill",
                iconSize: 15,
                diameter: 36,
                prominent: true
            )
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: settings.showVisualizer)
    }

    // Medium (Header with Apple Music Equalizer + Smooth-Scrolling Lyrics + Inline Progress Scrubber)
    private var mediumLayout: some View {
        VStack(spacing: 0) {
            compactHeader(
                artworkSize: 42,
                titleSize: 15,
                artistSize: 12.5,
                showBadge: true,
                visualizerHeight: 16
            )
            .padding(.horizontal, 16)
            .padding(.top, 13)
            .padding(.bottom, 9)

            subtleDivider

            lyricsBody(fontSize: 19, lineSpacing: 13)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 18)
                .padding(.vertical, 4)

            if !mediaService.track.isEmpty {
                PlaybackProgressBar(
                    mediaService: mediaService,
                    duration: mediaService.track.duration,
                    isPlaying: isPlaying,
                    seekRevision: mediaService.seekRevision,
                    compact: true,
                    interactionState: interactionState,
                    onSeek: onSeek
                )
                .padding(.horizontal, 18)
                .padding(.top, 2)
                .padding(.bottom, 11)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: settings.showVisualizer)
    }

    // Large (Header with Apple Music Equalizer + Centered Lyrics + Inline Progress Scrubber)
    private var largeLayout: some View {
        VStack(spacing: 0) {
            compactHeader(
                artworkSize: 48,
                titleSize: 16,
                artistSize: 13,
                showBadge: true,
                visualizerHeight: 17
            )
            .padding(.horizontal, 18)
            .padding(.top, 15)
            .padding(.bottom, 11)

            subtleDivider

            lyricsBody(fontSize: 22, lineSpacing: 15)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 5)

            if !mediaService.track.isEmpty {
                PlaybackProgressBar(
                    mediaService: mediaService,
                    duration: mediaService.track.duration,
                    isPlaying: isPlaying,
                    seekRevision: mediaService.seekRevision,
                    compact: true,
                    interactionState: interactionState,
                    onSeek: onSeek
                )
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 13)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: settings.showVisualizer)
    }

    // Extra Large (Artwork + Apple Music Equalizer + Controls Header + Progress Bar + Big Lyrics)
    private var extraLargeLayout: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ArtworkView(
                    artwork: mediaService.artworkImage,
                    appIcon: mediaService.sourceAppIcon,
                    size: 60,
                    cornerRadius: 14,
                    showAppBadge: true
                )

                VStack(alignment: .leading, spacing: 3) {
                    if mediaService.track.isEmpty {
                        Text("Not Playing")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.92))
                            .lineLimit(1)
                        Text("Waiting for media")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.55))
                            .lineLimit(1)
                    } else {
                        MarqueeText(
                            text: mediaService.track.title,
                            font: .system(size: 18, weight: .bold),
                            color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.98),
                            height: 23
                        )
                        MarqueeText(
                            text: mediaService.track.artist.isEmpty ? "Unknown Artist" : mediaService.track.artist,
                            font: .system(size: 13.5, weight: .medium),
                            color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.76),
                            height: 18
                        )
                        if !mediaService.track.album.isEmpty {
                            Text(mediaService.track.album)
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.46))
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(mediaService.track.songKey)
                .transition(.opacity)
                .animation(.spring(response: 0.36, dampingFraction: 0.84), value: mediaService.track.songKey)

                if settings.showVisualizer && !mediaService.track.isEmpty {
                    MusicVisualizerView(
                        audioAnalyzer: audioAnalyzer,
                        isPlaying: isPlaying,
                        barCount: 5,
                        barWidth: 2.8,
                        barSpacing: 2.3,
                        maxHeight: 18,
                        glowIntensity: 0.30
                    )
                    .frame(width: 28, height: 20)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }

                HStack(spacing: 2) {
                    transportButton(
                        action: .previousTrack,
                        systemName: "backward.fill",
                        iconSize: 13,
                        diameter: 30,
                        prominent: false
                    )
                    transportButton(
                        action: .togglePlayPause,
                        systemName: isPlaying ? "pause.fill" : "play.fill",
                        iconSize: 15,
                        diameter: 36,
                        prominent: true
                    )
                    transportButton(
                        action: .nextTrack,
                        systemName: "forward.fill",
                        iconSize: 13,
                        diameter: 30,
                        prominent: false
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            PlaybackProgressBar(
                mediaService: mediaService,
                duration: mediaService.track.duration,
                isPlaying: isPlaying,
                seekRevision: mediaService.seekRevision,
                compact: false,
                interactionState: interactionState,
                onSeek: onSeek
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            subtleDivider

            lyricsBody(fontSize: 24, lineSpacing: 17)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 22)
                .padding(.vertical, 6)
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: settings.showVisualizer)
    }

    // MARK: - Shared Header & Controls

    private func compactHeader(
        artworkSize: CGFloat,
        titleSize: CGFloat,
        artistSize: CGFloat,
        showBadge: Bool,
        visualizerHeight: CGFloat
    ) -> some View {
        HStack(spacing: 10) {
            ArtworkView(
                artwork: mediaService.artworkImage,
                appIcon: mediaService.sourceAppIcon,
                size: artworkSize,
                cornerRadius: 12,
                showAppBadge: showBadge
            )

            VStack(alignment: .leading, spacing: 2) {
                if mediaService.track.isEmpty {
                    Text("Not Playing")
                        .font(.system(size: titleSize, weight: .semibold))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.90))
                        .lineLimit(1)
                    Text("Waiting for media")
                        .font(.system(size: artistSize, weight: .medium))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.50))
                        .lineLimit(1)
                } else {
                    MarqueeText(
                        text: mediaService.track.title,
                        font: .system(size: titleSize, weight: .semibold),
                        color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.98),
                        height: titleSize + 5
                    )
                    MarqueeText(
                        text: mediaService.track.artist.isEmpty ? "Unknown Artist" : mediaService.track.artist,
                        font: .system(size: artistSize, weight: .medium),
                        color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.66),
                        height: artistSize + 5
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(mediaService.track.songKey)
            .transition(.opacity)
            .animation(.spring(response: 0.36, dampingFraction: 0.84), value: mediaService.track.songKey)

            if settings.showVisualizer && !mediaService.track.isEmpty {
                MusicVisualizerView(
                    audioAnalyzer: audioAnalyzer,
                    isPlaying: isPlaying,
                    barCount: 5,
                    barWidth: 2.7,
                    barSpacing: 2.2,
                    maxHeight: visualizerHeight,
                    glowIntensity: 0.28
                )
                .frame(width: 26, height: visualizerHeight + 2)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }

            HStack(spacing: 2) {
                transportButton(
                    action: .previousTrack,
                    systemName: "backward.fill",
                    iconSize: 12,
                    diameter: 28,
                    prominent: false
                )
                transportButton(
                    action: .togglePlayPause,
                    systemName: isPlaying ? "pause.fill" : "play.fill",
                    iconSize: 13.5,
                    diameter: 34,
                    prominent: true
                )
                transportButton(
                    action: .nextTrack,
                    systemName: "forward.fill",
                    iconSize: 12,
                    diameter: 28,
                    prominent: false
                )
            }
        }
    }

    private func transportButton(
        action: MediaControlAction,
        systemName: String,
        iconSize: CGFloat,
        diameter: CGFloat,
        prominent: Bool
    ) -> some View {
        TransportControlButton(
            action: action,
            systemName: systemName,
            iconSize: iconSize,
            diameter: diameter,
            prominent: prominent,
            interactionState: interactionState,
            onAction: onAction
        )
    }

    private var subtleDivider: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.02),
                        GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.12),
                        GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.02)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 0.75)
            .padding(.horizontal, 16)
    }

    // MARK: - Lyrics States

    @ViewBuilder
    private func lyricsBody(fontSize: CGFloat, lineSpacing: CGFloat) -> some View {
        if !mediaService.isMediaControlAvailable {
            statusPlaceholder(
                icon: "exclamationmark.triangle",
                title: "Media control unavailable",
                subtitle: "Install media-control via Homebrew"
            )
        } else if mediaService.track.isEmpty {
            statusPlaceholder(
                icon: "sparkles",
                title: "Ready for Music",
                subtitle: "Play something to see live lyrics"
            )
        } else {
            switch mediaService.lyricsState {
            case .idle:
                statusPlaceholder(
                    icon: "music.note",
                    title: "Listening…",
                    subtitle: ""
                )
            case .loading:
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)
                    Text("Loading lyrics…")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.42))
                }
            case .instrumental:
                statusPlaceholder(
                    icon: "waveform",
                    title: "Instrumental",
                    subtitle: ""
                )
            case .notFound:
                statusPlaceholder(
                    icon: "music.quarternote.3",
                    title: "No lyrics available",
                    subtitle: ""
                )
            case .plain(let lines):
                PlainLyricsView(lines: lines, baseFontSize: max(15, fontSize - 5))
            case .synced(let lines):
                ScrollingSyncedLyricsView(
                    songKey: mediaService.track.songKey,
                    lines: lines,
                    activeIndex: mediaService.activeLyricIndex,
                    baseFontSize: fontSize,
                    lineSpacing: lineSpacing,
                    interactionState: interactionState,
                    onSeekLyric: onSeekLyric,
                    onLyricFramesChanged: onLyricFramesChanged
                )
            }
        }
    }

    private func statusPlaceholder(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.42))
            Text(title)
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.68))
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.40))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 14)
    }

    // MARK: - Context Menu

    @ViewBuilder
    private var widgetContextMenu: some View {
        Menu("Widget Size") {
            ForEach(WidgetSize.allCases) { preset in
                Button {
                    settings.musicWidgetSize = preset
                } label: {
                    if settings.musicWidgetSize == preset {
                        Label(preset.menuLabel, systemImage: "checkmark")
                    } else {
                        Text(preset.menuLabel)
                    }
                }
            }
        }

        Divider()

        Button {
            settings.showVisualizer.toggle()
        } label: {
            if settings.showVisualizer {
                Label("Show Music Visualizer", systemImage: "checkmark")
            } else {
                Text("Show Music Visualizer")
            }
        }

        Menu("Visualizer Sensitivity") {
            ForEach(VisualizerSensitivity.allCases) { level in
                Button {
                    settings.visualizerSensitivity = level
                } label: {
                    if settings.visualizerSensitivity == level {
                        Label(level.menuLabel, systemImage: "checkmark")
                    } else {
                        Text(level.menuLabel)
                    }
                }
            }
        }

        Menu("Number of Bars") {
            ForEach(VisualizerBarCount.allCases) { preset in
                Button {
                    settings.visualizerBarCount = preset
                } label: {
                    if settings.visualizerBarCount == preset {
                        Label(preset.menuLabel, systemImage: "checkmark")
                    } else {
                        Text(preset.menuLabel)
                    }
                }
            }
        }

        Divider()

        Button {
            settings.smartLyricsFinderEnabled.toggle()
        } label: {
            if settings.smartLyricsFinderEnabled {
                Label("Smart AI Lyrics Finder", systemImage: "checkmark")
            } else {
                Text("Smart AI Lyrics Finder")
            }
        }

        Menu(syncMenuTitle) {
            Button("-0.5s (Earlier)") {
                mediaService.nudgeSync(by: -0.5)
            }
            Button(abs(mediaService.manualSyncOffset) >= 0.05
                ? String(format: "Reset Sync (%+.1fs)", mediaService.manualSyncOffset)
                : "Reset Sync") {
                mediaService.resetSyncOffset()
            }
            Button("+0.5s (Later)") {
                mediaService.nudgeSync(by: 0.5)
            }
        }

        Divider()

        Button(settings.isPositionLocked ? "Unlock Desktop Position" : "Lock Desktop Position") {
            settings.isPositionLocked.toggle()
        }

        Button("Reset Position") {
            onResetPosition()
        }

        Divider()

        Button("Hide Music Lyrics Widget") {
            settings.isMusicWidgetVisible = false
        }
    }
}

// MARK: - Isolated Transport Button (Hover/Press Never Re-renders Lyrics)

private struct TransportControlButton: View {
    let action: MediaControlAction
    let systemName: String
    let iconSize: CGFloat
    let diameter: CGFloat
    let prominent: Bool
    @ObservedObject var interactionState: ControlInteractionState
    let onAction: (MediaControlAction) -> Void

    var body: some View {
        let isHovered = interactionState.hoveredAction == action
        let isPressed = interactionState.pressedAction == action

        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(prominent ? 0.98 : (isHovered ? 0.98 : 0.82)))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: diameter, height: diameter)
            .background(
                Circle()
                    .fill(GlassThemeStore.shared.adaptiveForegroundColor.opacity(
                        isPressed ? 0.24 : (isHovered ? (prominent ? 0.22 : 0.14) : (prominent ? 0.14 : 0.0))
                    ))
                    .overlay(
                        Circle()
                            .strokeBorder(
                                GlassThemeStore.shared.adaptiveForegroundColor.opacity(prominent ? (isHovered ? 0.32 : 0.20) : (isHovered ? 0.18 : 0.0)),
                                lineWidth: 0.75
                            )
                    )
            )
            .scaleEffect(isPressed ? 0.88 : (isHovered ? 1.07 : 1.0))
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isPressed)
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .contentShape(Circle())
            .onTapGesture {
                onAction(action)
            }
            .modifier(ReportControlFrame(action: action))
    }
}

// MARK: - Smooth Scrolling Synced Lyrics (Line-by-Line + Tap-to-Seek, Locked 60fps)

private final class ViewportMetricsModel: ObservableObject {
    var rect: CGRect = .zero
}

/// Tiny leaf highlight so hovering/pressing a lyric line never invalidates the lyrics ScrollView.
private struct LyricRowHoverHighlight: View {
    let lineID: Int
    @ObservedObject var interactionState: ControlInteractionState

    var body: some View {
        let isHovered = interactionState.hoveredLyricID == lineID
        let isPressed = interactionState.pressedLyricID == lineID

        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(GlassThemeStore.shared.adaptiveForegroundColor.opacity(isPressed ? 0.14 : (isHovered ? 0.08 : 0.0)))
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .animation(.spring(response: 0.18, dampingFraction: 0.8), value: isPressed)
    }
}

private struct ScrollingSyncedLyricsView: View {
    let songKey: String
    let lines: [LyricLine]
    let activeIndex: Int?
    let baseFontSize: CGFloat
    let lineSpacing: CGFloat
    let interactionState: ControlInteractionState
    let onSeekLyric: (TimeInterval, Int) -> Void
    let onLyricFramesChanged: ([LyricLineFrame]) -> Void

    @StateObject private var viewport = ViewportMetricsModel()

    private static let appleSpring = Animation.spring(response: 0.35, dampingFraction: 0.86)
    private static let warmGlowColor = Color(red: 1.0, green: 0.96, blue: 0.88)

    var body: some View {
        GeometryReader { geo in
            let verticalPad = max(28, geo.size.height * 0.42)
            let localViewport = geo.frame(in: .named("WidgetPaneWindowSpace"))

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        if lines.count <= 220 {
                            VStack(spacing: lineSpacing) {
                                lyricRows
                            }
                        } else {
                            LazyVStack(spacing: lineSpacing) {
                                lyricRows
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, verticalPad)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.14),
                            .init(color: .black, location: 0.86),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .onPreferenceChange(LyricLineFramesKey.self) { rawFrames in
                    let activeViewport = viewport.rect == .zero ? localViewport : viewport.rect
                    guard activeViewport.width > 1, activeViewport.height > 1 else {
                        onLyricFramesChanged([])
                        return
                    }
                    let clipped: [LyricLineFrame] = rawFrames.compactMap { item in
                        let hit = item.rect.intersection(activeViewport)
                        guard !hit.isNull && hit.width > 4 && hit.height > 4 else { return nil }
                        return LyricLineFrame(id: item.id, time: item.time, rect: hit)
                    }
                    onLyricFramesChanged(clipped)
                }
                .onAppear {
                    viewport.rect = localViewport
                    let target = activeIndex ?? 0
                    if lines.indices.contains(target) {
                        proxy.scrollTo(lines[target].id, anchor: .center)
                    }
                }
                .onChange(of: localViewport) { _, newViewport in
                    viewport.rect = newViewport
                }
                .onDisappear {
                    onLyricFramesChanged([])
                }
                .onChange(of: activeIndex) { _, newIdx in
                    guard let newIdx, lines.indices.contains(newIdx) else { return }
                    let activeLineID = lines[newIdx].id
                    withAnimation(Self.appleSpring) {
                        proxy.scrollTo(activeLineID, anchor: .center)
                    }
                }
                .onChange(of: songKey) { _, _ in
                    if let first = lines.first {
                        proxy.scrollTo(first.id, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var lyricRows: some View {
        let primaryColor = GlassThemeStore.shared.primaryTextColor
        ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
            let isActive = activeIndex == idx
            let distance = activeIndex.map { abs(idx - $0) } ?? idx

            // Consistent font size & weight prevents glyph reflow/height jumps when activeIndex changes;
            // visual prominence is driven purely by GPU-composited scaleEffect, opacity, and shadow.
            Text(line.text)
                .font(.system(size: baseFontSize, weight: .bold))
                .foregroundStyle(primaryColor)
                .multilineTextAlignment(.center)
                .lineSpacing(max(2.5, baseFontSize * 0.12))
                .shadow(
                    color: isActive ? Self.warmGlowColor.opacity(0.28) : .clear,
                    radius: isActive ? 7 : 0,
                    x: 0,
                    y: 0
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(LyricRowHoverHighlight(lineID: line.id, interactionState: interactionState))
                .scaleEffect(rowScale(isActive: isActive, distance: distance))
                .opacity(lineOpacity(for: idx, isActive: isActive, distance: distance))
                .animation(Self.appleSpring, value: activeIndex)
                .contentShape(Rectangle())
                .onTapGesture {
                    onSeekLyric(line.time, line.id)
                }
                .background(
                    GeometryReader { lineGeo in
                        let frame = lineGeo.frame(in: .named("WidgetPaneWindowSpace"))
                        Color.clear.preference(
                            key: LyricLineFramesKey.self,
                            value: [LyricLineFrame(id: line.id, time: line.time, rect: frame)]
                        )
                    }
                )
                .id(line.id)
        }
    }

    private func rowScale(isActive: Bool, distance: Int) -> CGFloat {
        if isActive { return 1.03 }
        switch distance {
        case 1: return 0.86
        case 2: return 0.82
        default: return 0.80
        }
    }

    private func lineOpacity(for index: Int, isActive: Bool, distance: Int) -> Double {
        if isActive { return 1.0 }
        if activeIndex == nil {
            return index == 0 ? 0.82 : 0.44
        }
        switch distance {
        case 1: return 0.50
        case 2: return 0.36
        default: return 0.25
        }
    }
}

/// Active line rendered with native SwiftUI `Text` concatenation so subtle vocal emphasis
/// (1.06x–1.08x font size, `.heavy` weight) flows naturally with zero word overlap or collision.
struct ActiveLyricLineView: View {
    let text: String
    let baseFontSize: CGFloat

    private static let warmGlowColor = Color(red: 1.0, green: 0.96, blue: 0.88)

    var body: some View {
        Self.buildAttributedText(text: text, baseFontSize: baseFontSize)
            .multilineTextAlignment(.center)
            .lineSpacing(max(3, baseFontSize * 0.14))
            .shadow(color: Self.warmGlowColor.opacity(0.30), radius: 8, x: 0, y: 0)
            .shadow(color: .black.opacity(0.28), radius: 4, x: 0, y: 1)
    }

    private static func buildAttributedText(text: String, baseFontSize: CGFloat) -> Text {
        let parts = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty else {
            return Text(text)
                .font(.system(size: baseFontSize, weight: .bold))
                .foregroundColor(GlassThemeStore.shared.primaryTextColor)
        }

        var insideParens = false
        var combined = Text("")

        for (index, word) in parts.enumerated() {
            let startsParen = word.hasPrefix("(") || word.hasPrefix("[")
            let endsParen = word.hasSuffix(")") || word.hasSuffix("]")
            if startsParen { insideParens = true }
            let isAdLib = insideParens || startsParen || endsParen
            if endsParen { insideParens = false }

            let score = emphasisScore(for: word, isAdLib: isAdLib)

            let segment: Text
            if isAdLib {
                segment = Text(word)
                    .font(.system(size: baseFontSize * 0.88, weight: .semibold).italic())
                    .foregroundColor(GlassThemeStore.shared.primaryTextColor.opacity(0.76))
            } else if score >= 0.78 {
                segment = Text(word)
                    .font(.system(size: baseFontSize * 1.08, weight: .heavy))
                    .foregroundColor(GlassThemeStore.shared.primaryTextColor)
            } else if score >= 0.45 {
                segment = Text(word)
                    .font(.system(size: baseFontSize * 1.06, weight: .heavy))
                    .foregroundColor(GlassThemeStore.shared.primaryTextColor)
            } else {
                segment = Text(word)
                    .font(.system(size: baseFontSize, weight: .bold))
                    .foregroundColor(GlassThemeStore.shared.primaryTextColor.opacity(0.96))
            }

            if index == 0 {
                combined = segment
            } else {
                combined = combined + Text(" ").font(.system(size: baseFontSize, weight: .bold)) + segment
            }
        }

        return combined
    }

    private static func emphasisScore(for word: String, isAdLib: Bool) -> Double {
        guard !isAdLib else { return 0 }
        let letters = word.filter { $0.isLetter }
        let vowelCount = countVowels(letters)
        let isAllCaps = letters.count >= 2 && letters == letters.uppercased()
        let hasBang = word.contains("!")
        let hasQuestion = word.contains("?")
        let hasElongated = hasElongatedVowels(letters) || word.contains("-")
        let hasTrailingApostrophe = word.hasSuffix("'") || word.hasSuffix("’") || word.contains("in'") || word.contains("in’")

        var score: Double = 0.0
        if isAllCaps { score += 0.68 }
        if hasBang { score += 0.56 }
        if hasQuestion { score += 0.32 }
        if hasElongated { score += 0.52 }
        if hasTrailingApostrophe { score += 0.36 }
        if letters.count >= 6 { score += 0.30 }
        if letters.count >= 8 { score += 0.22 }
        if vowelCount >= 3 && letters.count >= 6 { score += 0.16 }
        return score
    }

    private static func countVowels(_ word: String) -> Int {
        let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y", "A", "E", "I", "O", "U", "Y"]
        return word.reduce(0) { $0 + (vowels.contains($1) ? 1 : 0) }
    }

    private static func hasElongatedVowels(_ word: String) -> Bool {
        let chars = Array(word.lowercased())
        let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        guard chars.count >= 3 else { return false }
        for i in 0..<(chars.count - 2) {
            if vowels.contains(chars[i]) && chars[i] == chars[i + 1] && chars[i + 1] == chars[i + 2] {
                return true
            }
        }
        return false
    }
}

// MARK: - Plain Unsynced Lyrics Fallback

private struct PlainLyricsView: View {
    let lines: [String]
    let baseFontSize: CGFloat

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 11) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: baseFontSize, weight: .semibold))
                        .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.84))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 16)
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.14),
                    .init(color: .black, location: 0.86),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

// MARK: - Authentic Apple Music-Style Symmetric Pulsing Visualizer

struct MusicVisualizerView: View {
    var audioAnalyzer: AudioAnalyzerService? = nil
    var spectrum: [Float] = []
    let isPlaying: Bool
    var barCount: Int = 5
    var barWidth: CGFloat = 2.7
    var barSpacing: CGFloat = 2.2
    var maxHeight: CGFloat = 16
    var glowIntensity: Double = 0.28
    var tintColor: Color = GlassThemeStore.shared.adaptiveForegroundColor

    private var safeCount: Int {
        max(4, min(6, barCount))
    }

    /// Computes symmetric bar levels centered around the middle bar(s),
    /// driven by real audio energy bands so the glyph pulses organically in place.
    private func symmetricHeights(from currentSpectrum: [Float], time: TimeInterval) -> [CGFloat] {
        let count = safeCount
        let restingHeight = max(2.4, barWidth)
        guard isPlaying else {
            return Array(repeating: restingHeight, count: count)
        }

        // Extract calm, blended audio energy bands (no left-to-right sweep)
        let n = currentSpectrum.count
        let overall: Float
        let low: Float
        let mid: Float
        let high: Float

        if n >= 4 {
            let lowSlice = currentSpectrum[0..<(n / 3)]
            let midSlice = currentSpectrum[(n / 3)..<(2 * n / 3)]
            let highSlice = currentSpectrum[(2 * n / 3)..<n]
            low = lowSlice.reduce(0, +) / Float(max(1, lowSlice.count))
            mid = midSlice.reduce(0, +) / Float(max(1, midSlice.count))
            high = highSlice.reduce(0, +) / Float(max(1, highSlice.count))
            overall = low * 0.45 + mid * 0.35 + high * 0.20
        } else if n > 0 {
            let avg = currentSpectrum.reduce(0, +) / Float(n)
            overall = avg; low = avg; mid = avg; high = avg
        } else {
            overall = 0.35; low = 0.35; mid = 0.35; high = 0.35
        }

        let centerIndex = Double(count - 1) / 2.0
        let available = max(1, maxHeight - restingHeight)

        return (0..<count).map { idx in
            let distNorm = abs(Double(idx) - centerIndex) / max(0.5, centerIndex)
            // Classic Apple Music dome: center tallest, outer bars gently lower
            let domeWeight = 1.0 - distNorm * 0.44

            // Blend bands symmetrically by distance from center (bass in center, mids/highs outward)
            let bandEnergy = Double(low) * (1.0 - distNorm * 0.55)
                + Double(mid) * 0.42
                + Double(high) * (distNorm * 0.45)
                + Double(overall) * 0.25

            // Subtle organic micro-breathing so bars feel alive even on sustained notes
            let harmonic = 0.5 + 0.5 * sin(time * (4.6 + Double(idx % 2) * 1.1) + Double(idx) * 1.35)
            let energy = min(1.0, max(0.10, bandEnergy * 0.88 + harmonic * 0.14))
            let damped = pow(energy, 0.92) * domeWeight
            return restingHeight + available * CGFloat(min(1.0, max(0.08, damped)))
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { context in
            let liveSpectrum = audioAnalyzer?.spectrum ?? spectrum
            let heights = symmetricHeights(from: liveSpectrum, time: context.date.timeIntervalSinceReferenceDate)

            HStack(alignment: .center, spacing: barSpacing) {
                ForEach(0..<safeCount, id: \.self) { idx in
                    let h = heights[idx]
                    let norm = max(0, min(1, Double((h - barWidth) / max(1, maxHeight - barWidth))))

                    Capsule(style: .continuous)
                        .fill(tintColor.opacity(isPlaying ? (0.72 + norm * 0.28) : 0.42))
                        .frame(width: barWidth, height: h)
                        .shadow(
                            color: tintColor.opacity(isPlaying ? glowIntensity * norm : 0.0),
                            radius: 2.2,
                            x: 0,
                            y: 0
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .drawingGroup()
            .animation(.spring(response: 0.22, dampingFraction: 0.80), value: isPlaying)
        }
    }
}

// MARK: - Artwork / App Icon View

private struct ArtworkView: View {
    let artwork: NSImage?
    let appIcon: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    let showAppBadge: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack(alignment: .bottomTrailing) {
            Group {
                if let artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else if let appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(size * 0.08)
                        .background(GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.08))
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [
                                GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.20),
                                GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(0.78))
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.18), lineWidth: 0.7)
            )
            .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 3)

            if showAppBadge, artwork != nil, let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: max(14, size * 0.30), height: max(14, size * 0.30))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(Color.black.opacity(0.55))
                            .padding(-1.5)
                    )
                    .offset(x: 3, y: 3)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Playback Progress Scrubber (Isolated 60fps TimelineView, Zero Parent Invalidation)

private struct PlaybackProgressBar: View {
    let mediaService: MediaControlService
    let duration: TimeInterval
    let isPlaying: Bool
    let seekRevision: UInt64
    let compact: Bool
    @ObservedObject var interactionState: ControlInteractionState
    let onSeek: (TimeInterval) -> Void

    private var isDragging: Bool {
        interactionState.progressDragFraction != nil
    }

    private var isHovering: Bool {
        interactionState.isHoveringProgress
    }

    private func resolvedElapsed(at date: Date) -> TimeInterval {
        if let drag = interactionState.progressDragFraction, duration > 0 {
            return min(max(drag, 0), 1) * duration
        }
        return mediaService.liveInterpolatedElapsed(at: date)
    }

    private func resolvedProgress(elapsed: TimeInterval) -> Double {
        if let drag = interactionState.progressDragFraction {
            return min(max(drag, 0), 1)
        }
        guard duration > 0 else { return 0 }
        return min(max(elapsed / duration, 0), 1)
    }

    private var scrubberTrack: some View {
        let trackHeight: CGFloat = (isDragging || isHovering) ? 5.5 : 4.0

        return GeometryReader { geo in
            let width = max(1, geo.size.width)

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying && !isDragging)) { context in
                let elapsed = resolvedElapsed(at: context.date)
                let progress = resolvedProgress(elapsed: elapsed)
                let fillWidth = max(trackHeight, width * progress)

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(GlassThemeStore.shared.adaptiveForegroundColor.opacity(isHovering || isDragging ? 0.24 : 0.16))
                        .frame(height: trackHeight)

                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.86),
                                    GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.98)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillWidth, height: trackHeight)

                    if isHovering || isDragging {
                        Circle()
                            .fill(GlassThemeStore.shared.adaptiveForegroundColor)
                            .frame(width: 10, height: 10)
                            .shadow(color: GlassThemeStore.shared.adaptiveForegroundColor.opacity(0.45), radius: 3, x: 0, y: 0)
                            .offset(x: min(max(0, width * progress - 5), max(0, width - 10)))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .drawingGroup()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0 else { return }
                        interactionState.progressDragFraction = min(max(value.location.x / width, 0), 1)
                    }
                    .onEnded { value in
                        guard duration > 0 else { return }
                        let fraction = min(max(value.location.x / width, 0), 1)
                        interactionState.progressDragFraction = nil
                        onSeek(fraction * duration)
                    }
            )
            .animation(.spring(response: 0.20, dampingFraction: 0.78), value: isHovering)
            .animation(.easeOut(duration: 0.12), value: isDragging)
        }
        .frame(height: 16)
        .background(
            GeometryReader { trackGeo in
                Color.clear.preference(
                    key: ProgressBarFrameKey.self,
                    value: trackGeo.frame(in: .named("WidgetPaneWindowSpace"))
                )
            }
        )
    }

    private var elapsedTimeLabel: some View {
        TimelineView(.periodic(from: .now, by: (isPlaying || isDragging) ? 0.25 : 3600.0)) { context in
            Text(Self.formatTime(resolvedElapsed(at: context.date)))
        }
    }

    var body: some View {
        let _ = seekRevision

        if compact {
            HStack(spacing: 9) {
                elapsedTimeLabel
                    .frame(minWidth: 31, alignment: .trailing)

                scrubberTrack

                Text(duration > 0 ? Self.formatTime(duration) : "--:--")
                    .frame(minWidth: 31, alignment: .leading)
            }
            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(isHovering || isDragging ? 0.80 : 0.56))
        } else {
            VStack(spacing: 4) {
                scrubberTrack

                HStack {
                    elapsedTimeLabel
                    Spacer()
                    Text(duration > 0 ? Self.formatTime(duration) : "--:--")
                }
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(GlassThemeStore.shared.primaryTextColor.opacity(isHovering || isDragging ? 0.80 : 0.58))
            }
        }
    }

    private static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Seamless Dual-Copy Continuous Marquee Text

private final class MarqueeMetricsModel: ObservableObject {
    @Published var textWidth: CGFloat = 0
    @Published var startDate: Date = Date()
    @Published var lastText: String = ""

    func update(text: String, width: CGFloat) {
        let textChanged = (text != lastText)
        if textChanged {
            lastText = text
            startDate = Date()
        }
        if abs(textWidth - width) > 0.5 {
            textWidth = width
            if !textChanged {
                startDate = Date()
            }
        }
    }
}

struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color
    var height: CGFloat = 20

    @StateObject private var metrics = MarqueeMetricsModel()

    private let spacerWidth: CGFloat = 44
    private let scrollSpeed: Double = 32.0
    private let initialPause: Double = 1.4

    var body: some View {
        GeometryReader { geo in
            let containerWidth = geo.size.width
            let needsScroll = metrics.textWidth > containerWidth + 2 && containerWidth > 0
            let period = max(1, metrics.textWidth + spacerWidth)

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !needsScroll)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(metrics.startDate) - initialPause)
                let scrollOffset = needsScroll
                    ? -CGFloat((elapsed * scrollSpeed).truncatingRemainder(dividingBy: Double(period)))
                    : 0

                HStack(spacing: spacerWidth) {
                    Text(text)
                        .font(font)
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .background(
                            GeometryReader { textGeo in
                                Color.clear
                                    .onAppear {
                                        metrics.update(text: text, width: textGeo.size.width)
                                    }
                                    .onChange(of: text) { _, newText in
                                        metrics.update(text: newText, width: textGeo.size.width)
                                    }
                                    .onChange(of: textGeo.size.width) { _, newW in
                                        metrics.update(text: text, width: newW)
                                    }
                            }
                        )

                    if needsScroll {
                        Text(text)
                            .font(font)
                            .foregroundStyle(color)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .offset(x: scrollOffset)
                .frame(width: containerWidth, alignment: .leading)
                .drawingGroup()
            }
            .clipped()
            .mask(
                LinearGradient(
                    stops: needsScroll
                        ? [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.90),
                            .init(color: .clear, location: 1.0)
                        ]
                        : [.init(color: .black, location: 0.0), .init(color: .black, location: 1.0)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        .frame(height: height)
    }
}
