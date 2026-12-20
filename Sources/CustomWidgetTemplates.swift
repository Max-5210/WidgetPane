import Foundation

enum WidgetGalleryCategory: String, CaseIterable, Identifiable {
    case all = "All Widgets"
    case music = "Music & Lyrics"
    case weather = "Weather & Clocks"
    case system = "System & Controls"
    case productivity = "Productivity & AI"

    var id: String { rawValue }
}

enum CustomWidgetTemplates {
    struct Template: Identifiable {
        let id: String
        let name: String
        let subtitle: String
        let icon: String
        let accentHex: String
        let category: WidgetGalleryCategory
        let json: String

        func decodedDefinition() -> CustomWidgetDefinition? {
            guard let data = json.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(CustomWidgetDefinition.self, from: data)
        }
    }

    static let builtInIDs: Set<String> = Set(all.map(\.id))

    static let all: [Template] = [
        // Music & Lyrics (2)
        customMusicLyrics,
        miniNowPlayingPill,

        // Weather & Clocks (6)
        liveWeather,
        hourlyWeatherUVWind,
        analogDigitalClock,
        minimalDeskClock,
        worldClock3Cities,
        dayProgressSunArc,

        // System & Controls (6)
        gpuCpuTelemetryGraphs,
        batteryPowerMonitor,
        systemVitals,
        networkDiskMonitor,
        wifiBluetoothToggles,
        frequentAppsDock,

        // Productivity, Media, News & AI (8)
        upNextCalendar,
        interactiveTodoList,
        pomodoroFocusTimer,
        desktopCalculator,
        photoFrame,
        newsHeadlinesFeed,
        quickNoteScratchpad,
        askAIMiniCard
    ]

    // 1. Live Music & Kinetic Lyrics (2x2)
    static let customMusicLyrics = Template(
        id: "custom-music-lyrics",
        name: "Live Music & Kinetic Lyrics",
        subtitle: "Synced AI lyrics, live FFT equalizer & interactive scrubber",
        icon: "music.note.list",
        accentHex: "#FF375F",
        category: .music,
        json: """
        {
          "id": "custom-music-lyrics",
          "name": "Live Music & Kinetic Lyrics",
          "category": "Music & Lyrics",
          "size": { "width": 336, "height": 336 },
          "updateInterval": -1,
          "glass": { "tint": "#140D1B", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "spacing": 10,
            "padding": 16,
            "children": [
              {
                "type": "hstack",
                "spacing": 10,
                "children": [
                  { "type": "image", "source": "{{music.artwork}}", "size": 46, "cornerRadius": 12 },
                  {
                    "type": "vstack", "alignment": "leading", "spacing": 2, "maxWidth": "infinity",
                    "children": [
                      { "type": "text", "value": "{{music.title}}", "size": 15, "weight": "bold", "marquee": true },
                      { "type": "text", "value": "{{music.artist}}", "size": 12.5, "weight": "semibold", "opacity": 0.68, "marquee": true }
                    ]
                  },
                  { "type": "visualizer", "width": 26, "height": 18 },
                  { "type": "icon", "name": "backward.fill", "size": 12, "opacity": 0.80, "onTap": "media.prev", "padding": 4 },
                  { "type": "icon", "name": "{{music.playIcon}}", "size": 14, "onTap": "media.toggle", "padding": 8, "background": "#FFFFFF", "backgroundOpacity": 0.16, "cornerRadius": 15 },
                  { "type": "icon", "name": "forward.fill", "size": 12, "opacity": 0.80, "onTap": "media.next", "padding": 4 }
                ]
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "lyrics",
                "fontSize": 18.5,
                "boldness": "semibold",
                "lineSpacing": 11,
                "tapToSeek": true,
                "maxHeight": "infinity"
              },
              {
                "type": "scrubber",
                "color": "#FFFFFF",
                "height": 4.5,
                "showTimes": true
              }
            ]
          }
        }
        """
    )

    // 2. Mini Now Playing Pill (2x1)
    static let miniNowPlayingPill = Template(
        id: "mini-now-playing-pill",
        name: "Mini Now Playing Pill",
        subtitle: "Compact artwork, live marquee, equalizer & playback controls",
        icon: "play.circle.fill",
        accentHex: "#FB7185",
        category: .music,
        json: """
        {
          "id": "mini-now-playing-pill",
          "name": "Mini Now Playing Pill",
          "category": "Music & Lyrics",
          "size": { "width": 336, "height": 160 },
          "updateInterval": -1,
          "glass": { "tint": "#180E1E", "opacity": 0.42, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "spacing": 12,
            "padding": 16,
            "children": [
              {
                "type": "hstack",
                "spacing": 12,
                "children": [
                  { "type": "image", "source": "{{music.artwork}}", "size": 64, "cornerRadius": 14 },
                  {
                    "type": "vstack", "alignment": "leading", "spacing": 3, "maxWidth": "infinity",
                    "children": [
                      { "type": "text", "value": "{{music.title}}", "size": 16, "weight": "bold", "marquee": true },
                      { "type": "text", "value": "{{music.artist}}", "size": 13, "weight": "medium", "opacity": 0.70, "marquee": true },
                      {
                        "type": "hstack", "spacing": 8,
                        "children": [
                          { "type": "visualizer", "width": 26, "height": 14 },
                          { "type": "spacer" },
                          { "type": "icon", "name": "backward.fill", "size": 13, "opacity": 0.85, "onTap": "media.prev", "padding": 5 },
                          { "type": "icon", "name": "{{music.playIcon}}", "size": 14, "onTap": "media.toggle", "padding": 8, "background": "#FFFFFF", "backgroundOpacity": 0.16, "cornerRadius": 14 },
                          { "type": "icon", "name": "forward.fill", "size": 13, "opacity": 0.85, "onTap": "media.next", "padding": 5 }
                        ]
                      }
                    ]
                  }
                ]
              },
              { "type": "spacer" },
              { "type": "scrubber", "color": "#FFFFFF", "height": 4.5, "showTimes": true }
            ]
          }
        }
        """
    )

    // 3. Live Local Weather & 4-Day Forecast (2x2)
    static let liveWeather = Template(
        id: "live-weather",
        name: "Live Weather & 4-Day Forecast",
        subtitle: "Open-Meteo + CoreLocation temp, hi/lo & 4-day outlook",
        icon: "cloud.sun.fill",
        accentHex: "#38BDF8",
        category: .weather,
        json: """
        {
          "id": "live-weather",
          "name": "Live Weather & 4-Day Forecast",
          "category": "Weather & Clocks",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 60.0,
          "glass": { "tint": "#0C182C", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "alignment": "leading",
            "spacing": 14,
            "padding": 20,
            "children": [
              {
                "type": "hstack",
                "alignment": "top",
                "children": [
                  {
                    "type": "vstack",
                    "alignment": "leading",
                    "spacing": 4,
                    "children": [
                      {
                        "type": "hstack",
                        "spacing": 5,
                        "children": [
                          { "type": "icon", "name": "location.fill", "size": 11, "color": "#38BDF8" },
                          { "type": "text", "value": "{{weather.city}}", "size": 14, "weight": "semibold", "opacity": 0.92 }
                        ]
                      },
                      { "type": "text", "value": "{{weather.temp}}", "size": 56, "weight": "light", "monospaced": true },
                      { "type": "text", "value": "{{weather.condition}}", "size": 14.5, "weight": "semibold", "opacity": 0.84 }
                    ]
                  },
                  { "type": "spacer" },
                  {
                    "type": "vstack",
                    "alignment": "trailing",
                    "spacing": 8,
                    "children": [
                      { "type": "icon", "name": "{{weather.icon}}", "size": 44, "color": "#FCD34D", "onTap": "weather.refresh" },
                      { "type": "text", "value": "H:{{weather.high}}  L:{{weather.low}}", "size": 12.5, "weight": "semibold", "opacity": 0.78, "monospaced": true },
                      { "type": "text", "value": "Feels {{weather.feelsLike}}", "size": 11.5, "weight": "medium", "opacity": 0.65 }
                    ]
                  }
                ]
              },
              {
                "type": "hstack", "spacing": 8,
                "children": [
                  {
                    "type": "hstack", "spacing": 5, "padding": { "horizontal": 10, "vertical": 6 }, "background": "#FFFFFF", "backgroundOpacity": 0.10, "cornerRadius": 12, "maxWidth": "infinity",
                    "children": [
                      { "type": "icon", "name": "humidity.fill", "size": 12, "color": "#38BDF8" },
                      { "type": "text", "value": "{{weather.humidity}}", "size": 11.5, "weight": "semibold", "monospaced": true }
                    ]
                  },
                  {
                    "type": "hstack", "spacing": 5, "padding": { "horizontal": 10, "vertical": 6 }, "background": "#FFFFFF", "backgroundOpacity": 0.10, "cornerRadius": 12, "maxWidth": "infinity",
                    "children": [
                      { "type": "icon", "name": "wind", "size": 12, "color": "#93C5FD" },
                      { "type": "text", "value": "{{weather.wind}}", "size": 11.5, "weight": "semibold", "monospaced": true }
                    ]
                  },
                  {
                    "type": "hstack", "spacing": 5, "padding": { "horizontal": 10, "vertical": 6 }, "background": "#FFFFFF", "backgroundOpacity": 0.10, "cornerRadius": 12, "maxWidth": "infinity",
                    "children": [
                      { "type": "icon", "name": "sun.max.fill", "size": 12, "color": "#FBBF24" },
                      { "type": "text", "value": "UV {{weather.uv}}", "size": 11.5, "weight": "semibold", "monospaced": true }
                    ]
                  }
                ]
              },
              { "type": "divider", "opacity": 0.16 },
              { "type": "spacer" },
              {
                "type": "hstack",
                "spacing": 8,
                "children": [
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 14,
                    "children": [
                      { "type": "text", "value": "{{weather.day1.name}}", "size": 11.5, "weight": "semibold", "opacity": 0.72 },
                      { "type": "icon", "name": "{{weather.day1.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.day1.high}}", "size": 12.5, "weight": "bold", "monospaced": true },
                      { "type": "text", "value": "{{weather.day1.low}}", "size": 10.5, "opacity": 0.58, "monospaced": true }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 14,
                    "children": [
                      { "type": "text", "value": "{{weather.day2.name}}", "size": 11.5, "weight": "semibold", "opacity": 0.72 },
                      { "type": "icon", "name": "{{weather.day2.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.day2.high}}", "size": 12.5, "weight": "bold", "monospaced": true },
                      { "type": "text", "value": "{{weather.day2.low}}", "size": 10.5, "opacity": 0.58, "monospaced": true }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 14,
                    "children": [
                      { "type": "text", "value": "{{weather.day3.name}}", "size": 11.5, "weight": "semibold", "opacity": 0.72 },
                      { "type": "icon", "name": "{{weather.day3.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.day3.high}}", "size": 12.5, "weight": "bold", "monospaced": true },
                      { "type": "text", "value": "{{weather.day3.low}}", "size": 10.5, "opacity": 0.58, "monospaced": true }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 14,
                    "children": [
                      { "type": "text", "value": "{{weather.day4.name}}", "size": 11.5, "weight": "semibold", "opacity": 0.72 },
                      { "type": "icon", "name": "{{weather.day4.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.day4.high}}", "size": 12.5, "weight": "bold", "monospaced": true },
                      { "type": "text", "value": "{{weather.day4.low}}", "size": 10.5, "opacity": 0.58, "monospaced": true }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """
    )

    // 4. Hourly Weather & UV/Wind Card (2x1)
    static let hourlyWeatherUVWind = Template(
        id: "hourly-weather-uv-wind",
        name: "Hourly Weather & UV/Wind",
        subtitle: "Next 4 hours forecast with UV index, wind & humidity",
        icon: "sun.haze.fill",
        accentHex: "#F59E0B",
        category: .weather,
        json: """
        {
          "id": "hourly-weather-uv-wind",
          "name": "Hourly Weather & UV/Wind",
          "category": "Weather & Clocks",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 60.0,
          "glass": { "tint": "#0C182C", "opacity": 0.42, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "spacing": 10,
            "padding": 16,
            "onTap": "weather.refresh",
            "children": [
              {
                "type": "hstack", "spacing": 8,
                "children": [
                  { "type": "icon", "name": "{{weather.icon}}", "size": 20, "color": "#FCD34D" },
                  { "type": "text", "value": "{{weather.city}}  {{weather.temp}}", "size": 14.5, "weight": "bold", "monospaced": true, "lineLimit": 1 },
                  { "type": "spacer" },
                  { "type": "text", "value": "UV {{weather.uv}} • {{weather.wind}}", "size": 11, "weight": "semibold", "opacity": 0.74, "monospaced": true, "lineLimit": 1 }
                ]
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "hstack", "spacing": 8, "maxHeight": "infinity",
                "children": [
                  {
                    "type": "vstack", "spacing": 5, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12,
                    "children": [
                      { "type": "text", "value": "{{weather.hour1.time}}", "size": 10.5, "weight": "semibold", "opacity": 0.68 },
                      { "type": "icon", "name": "{{weather.hour1.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.hour1.temp}}", "size": 13, "weight": "bold", "monospaced": true }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 5, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12,
                    "children": [
                      { "type": "text", "value": "{{weather.hour2.time}}", "size": 10.5, "weight": "semibold", "opacity": 0.68 },
                      { "type": "icon", "name": "{{weather.hour2.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.hour2.temp}}", "size": 13, "weight": "bold", "monospaced": true }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 5, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12,
                    "children": [
                      { "type": "text", "value": "{{weather.hour3.time}}", "size": 10.5, "weight": "semibold", "opacity": 0.68 },
                      { "type": "icon", "name": "{{weather.hour3.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.hour3.temp}}", "size": 13, "weight": "bold", "monospaced": true }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 5, "maxWidth": "infinity", "padding": { "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12,
                    "children": [
                      { "type": "text", "value": "{{weather.hour4.time}}", "size": 10.5, "weight": "semibold", "opacity": 0.68 },
                      { "type": "icon", "name": "{{weather.hour4.icon}}", "size": 18, "color": "#FDE68A" },
                      { "type": "text", "value": "{{weather.hour4.temp}}", "size": 13, "weight": "bold", "monospaced": true }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """
    )

    // 5. Analog + Digital Hybrid Clock (2x1)
    static let analogDigitalClock = Template(
        id: "analog-digital-clock",
        name: "Analog + Digital Hybrid Clock",
        subtitle: "Liquid Glass sweeping analog dial with digital time & date",
        icon: "clock.fill",
        accentHex: "#8B9CFF",
        category: .weather,
        json: """
        {
          "id": "analog-digital-clock",
          "name": "Analog + Digital Hybrid Clock",
          "category": "Weather & Clocks",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 1.0,
          "glass": { "tint": "#0C0F1E", "opacity": 0.40, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "hstack", "spacing": 18, "padding": 18,
            "children": [
              { "type": "analogclock", "size": 116, "color": "#7DD3FC" },
              {
                "type": "vstack", "alignment": "leading", "spacing": 4, "maxWidth": "infinity",
                "children": [
                  { "type": "spacer" },
                  { "type": "text", "value": "{{time.hh_mm}}", "size": 40, "weight": "bold", "monospaced": true, "lineLimit": 1 },
                  { "type": "text", "value": "{{date.weekday}}", "size": 13.5, "weight": "semibold", "opacity": 0.84, "lineLimit": 1 },
                  { "type": "text", "value": "{{date.short}} • :{{time.ss}}", "size": 11.5, "weight": "medium", "opacity": 0.60, "monospaced": true },
                  { "type": "spacer" }
                ]
              }
            ]
          }
        }
        """
    )

    // 6. Minimal Flip/Digital Desk Clock (2x1)
    static let minimalDeskClock = Template(
        id: "minimal-desk-clock",
        name: "Minimal Flip Desk Clock",
        subtitle: "Split-tile retro digital desk clock with live seconds",
        icon: "deskclock.fill",
        accentHex: "#E2E8F0",
        category: .weather,
        json: """
        {
          "id": "minimal-desk-clock",
          "name": "Minimal Flip Desk Clock",
          "category": "Weather & Clocks",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 1.0,
          "glass": { "tint": "#0B0C10", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack", "spacing": 10, "padding": 16,
            "children": [
              {
                "type": "hstack", "spacing": 8, "maxHeight": "infinity",
                "children": [
                  {
                    "type": "zstack", "maxWidth": "infinity", "maxHeight": "infinity", "background": "#FFFFFF", "backgroundOpacity": 0.11, "cornerRadius": 16,
                    "children": [
                      { "type": "text", "value": "{{time.hh}}", "size": 52, "weight": "bold", "monospaced": true }
                    ]
                  },
                  { "type": "text", "value": ":", "size": 36, "weight": "bold", "opacity": 0.55 },
                  {
                    "type": "zstack", "maxWidth": "infinity", "maxHeight": "infinity", "background": "#FFFFFF", "backgroundOpacity": 0.11, "cornerRadius": 16,
                    "children": [
                      { "type": "text", "value": "{{time.mm}}", "size": 52, "weight": "bold", "monospaced": true }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 4, "width": 54, "maxHeight": "infinity", "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 14,
                    "children": [
                      { "type": "text", "value": "SEC", "size": 9, "weight": "bold", "opacity": 0.55 },
                      { "type": "text", "value": "{{time.ss}}", "size": 22, "weight": "bold", "monospaced": true, "color": "#38BDF8" }
                    ]
                  }
                ]
              },
              {
                "type": "hstack",
                "children": [
                  { "type": "text", "value": "{{date.weekday}}, {{date.month}} {{date.day}}", "size": 11.5, "weight": "semibold", "opacity": 0.72 },
                  { "type": "spacer" },
                  { "type": "text", "value": "{{time.hh_mm_a}}", "size": 11.5, "weight": "semibold", "opacity": 0.56, "monospaced": true }
                ]
              }
            ]
          }
        }
        """
    )

    // 7. World Clock (3 Cities) (2x1)
    static let worldClock3Cities = Template(
        id: "world-clock-3-cities",
        name: "World Clock (3 Cities)",
        subtitle: "Live New York, London & Tokyo time zones with day/night",
        icon: "globe.americas.fill",
        accentHex: "#6366F1",
        category: .weather,
        json: """
        {
          "id": "world-clock-3-cities",
          "name": "World Clock (3 Cities)",
          "category": "Weather & Clocks",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 15.0,
          "glass": { "tint": "#0C1020", "opacity": 0.42, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack", "alignment": "leading", "spacing": 10, "padding": 16,
            "children": [
              {
                "type": "hstack", "spacing": 6,
                "children": [
                  { "type": "icon", "name": "globe", "size": 12, "color": "#818CF8" },
                  { "type": "text", "value": "WORLD CLOCK", "size": 10.5, "weight": "bold", "opacity": 0.72 },
                  { "type": "spacer" },
                  { "type": "text", "value": "Local {{time.hh_mm}}", "size": 11, "weight": "semibold", "opacity": 0.62, "monospaced": true }
                ]
              },
              {
                "type": "hstack", "spacing": 8, "maxHeight": "infinity",
                "children": [
                  {
                    "type": "vstack", "spacing": 5, "maxWidth": "infinity", "maxHeight": "infinity", "padding": 10, "background": "#FFFFFF", "backgroundOpacity": 0.09, "cornerRadius": 14,
                    "children": [
                      { "type": "icon", "name": "{{worldclock.nyc.icon}}", "size": 15, "color": "#FCD34D" },
                      { "type": "text", "value": "{{worldclock.nyc}}", "size": 21, "weight": "bold", "monospaced": true, "lineLimit": 1 },
                      { "type": "text", "value": "New York", "size": 10.5, "weight": "semibold", "opacity": 0.72, "lineLimit": 1 }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 5, "maxWidth": "infinity", "maxHeight": "infinity", "padding": 10, "background": "#FFFFFF", "backgroundOpacity": 0.09, "cornerRadius": 14,
                    "children": [
                      { "type": "icon", "name": "{{worldclock.london.icon}}", "size": 15, "color": "#93C5FD" },
                      { "type": "text", "value": "{{worldclock.london}}", "size": 21, "weight": "bold", "monospaced": true, "lineLimit": 1 },
                      { "type": "text", "value": "London", "size": 10.5, "weight": "semibold", "opacity": 0.72, "lineLimit": 1 }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 5, "maxWidth": "infinity", "maxHeight": "infinity", "padding": 10, "background": "#FFFFFF", "backgroundOpacity": 0.09, "cornerRadius": 14,
                    "children": [
                      { "type": "icon", "name": "{{worldclock.tokyo.icon}}", "size": 15, "color": "#F472B6" },
                      { "type": "text", "value": "{{worldclock.tokyo}}", "size": 21, "weight": "bold", "monospaced": true, "lineLimit": 1 },
                      { "type": "text", "value": "Tokyo", "size": 10.5, "weight": "semibold", "opacity": 0.72, "lineLimit": 1 }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """
    )

    // 8. Daylight Sun Arc Progress (2x1)
    static let dayProgressSunArc = Template(
        id: "day-progress-sun-arc",
        name: "Daylight Sun Arc Progress",
        subtitle: "Solar arc across the day with completion % & time left",
        icon: "sun.max.fill",
        accentHex: "#FBBF24",
        category: .weather,
        json: """
        {
          "id": "day-progress-sun-arc",
          "name": "Daylight Sun Arc Progress",
          "category": "Weather & Clocks",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 30.0,
          "glass": { "tint": "#0C0F1E", "opacity": 0.40, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack", "alignment": "leading", "spacing": 8, "padding": 18,
            "children": [
              { "type": "sunarc", "height": 74 },
              { "type": "spacer" },
              {
                "type": "hstack", "alignment": "bottom",
                "children": [
                  { "type": "text", "value": "{{day.percent}}", "size": 32, "weight": "bold", "monospaced": true },
                  { "type": "spacer" },
                  {
                    "type": "vstack", "alignment": "trailing", "spacing": 2,
                    "children": [
                      { "type": "text", "value": "{{day.remaining}}", "size": 12.5, "weight": "semibold", "opacity": 0.80, "monospaced": true },
                      { "type": "text", "value": "{{date.weekday}} • {{date.short}}", "size": 10.5, "opacity": 0.56 }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """
    )

    // 9. GPU & CPU Live Telemetry Graphs (2x2)
    static let gpuCpuTelemetryGraphs = Template(
        id: "gpu-cpu-telemetry-graphs",
        name: "GPU & CPU Telemetry Graphs",
        subtitle: "Real-time IOAccelerator GPU & CPU rolling area/line graphs",
        icon: "chart.xyaxis.line",
        accentHex: "#34D399",
        category: .system,
        json: """
        {
          "id": "gpu-cpu-telemetry-graphs",
          "name": "GPU & CPU Telemetry Graphs",
          "category": "System & Controls",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 2.0,
          "glass": { "tint": "#090D16", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "alignment": "leading",
            "spacing": 12,
            "padding": 18,
            "children": [
              {
                "type": "hstack", "spacing": 6,
                "children": [
                  { "type": "icon", "name": "gpu", "size": 14, "color": "#34D399" },
                  { "type": "text", "value": "{{system.gpu.name}}", "size": 13, "weight": "bold", "lineLimit": 1 },
                  { "type": "spacer" },
                  { "type": "text", "value": "GPU {{system.gpu}}", "size": 13.5, "weight": "bold", "color": "#34D399", "monospaced": true }
                ]
              },
              {
                "type": "graph",
                "value": "{{system.gpu}}",
                "style": "area",
                "color": "#34D399",
                "unit": "%",
                "minValue": 0,
                "maxValue": 100,
                "showMinMax": true,
                "height": 96
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "hstack", "spacing": 6,
                "children": [
                  { "type": "icon", "name": "cpu", "size": 14, "color": "#60A5FA" },
                  { "type": "text", "value": "CPU Load", "size": 13, "weight": "bold" },
                  { "type": "spacer" },
                  { "type": "text", "value": "{{system.cpu}}", "size": 13.5, "weight": "bold", "color": "#60A5FA", "monospaced": true }
                ]
              },
              {
                "type": "graph",
                "value": "{{system.cpu}}",
                "style": "area",
                "color": "#60A5FA",
                "unit": "%",
                "minValue": 0,
                "maxValue": 100,
                "showMinMax": true,
                "height": 96
              },
              {
                "type": "hstack",
                "children": [
                  { "type": "text", "value": "RAM {{system.ram.usedGB}} / {{system.ram.totalGB}}", "size": 11, "weight": "semibold", "opacity": 0.68, "monospaced": true },
                  { "type": "spacer" },
                  { "type": "text", "value": "Up {{system.uptime}}", "size": 11, "weight": "medium", "opacity": 0.56, "monospaced": true }
                ]
              }
            ]
          }
        }
        """
    )

    // 10. Battery Charging & Power Wattage Monitor (2x1)
    static let batteryPowerMonitor = Template(
        id: "battery-power-monitor",
        name: "Battery & Power Wattage",
        subtitle: "Charging state, live wattage, health %, cycle count & ETA",
        icon: "bolt.batteryblock.fill",
        accentHex: "#4ADE80",
        category: .system,
        json: """
        {
          "id": "battery-power-monitor",
          "name": "Battery & Power Wattage",
          "category": "System & Controls",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 2.0,
          "glass": { "tint": "#09120D", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "hstack", "spacing": 16, "padding": 18,
            "children": [
              {
                "type": "ring",
                "value": "{{system.battery}}",
                "label": "{{system.battery}}",
                "color": "#4ADE80",
                "size": 102,
                "lineWidth": 10
              },
              {
                "type": "vstack", "alignment": "leading", "spacing": 6, "maxWidth": "infinity",
                "children": [
                  {
                    "type": "hstack", "spacing": 6,
                    "children": [
                      { "type": "icon", "name": "{{system.battery.icon}}", "size": 14, "color": "#4ADE80" },
                      { "type": "text", "value": "{{system.battery.state}}", "size": 15, "weight": "bold", "lineLimit": 1 }
                    ]
                  },
                  {
                    "type": "hstack", "spacing": 8,
                    "children": [
                      { "type": "text", "value": "{{system.battery.wattage}}", "size": 22, "weight": "bold", "color": "#4ADE80", "monospaced": true },
                      { "type": "spacer" },
                      { "type": "text", "value": "{{system.battery.timeRemaining}}", "size": 12, "weight": "semibold", "opacity": 0.78, "monospaced": true }
                    ]
                  },
                  { "type": "divider", "opacity": 0.14 },
                  {
                    "type": "hstack",
                    "children": [
                      { "type": "text", "value": "Health {{system.battery.health}}", "size": 11.5, "weight": "semibold", "opacity": 0.76, "monospaced": true },
                      { "type": "spacer" },
                      { "type": "text", "value": "{{system.battery.cycles}} cycles", "size": 11.5, "weight": "semibold", "opacity": 0.66, "monospaced": true }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """
    )

    // 11. System Vitals Rings (CPU / RAM / GPU / Battery) (2x2)
    static let systemVitals = Template(
        id: "system-vitals-rings",
        name: "System Vitals Rings",
        subtitle: "Live CPU, RAM, GPU & Battery Liquid Glass activity rings",
        icon: "cpu",
        accentHex: "#60A5FA",
        category: .system,
        json: """
        {
          "id": "system-vitals-rings",
          "name": "System Vitals Rings",
          "category": "System & Controls",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 2.0,
          "glass": { "tint": "#090B12", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "spacing": 14,
            "padding": 20,
            "children": [
              {
                "type": "hstack",
                "children": [
                  { "type": "icon", "name": "cpu", "size": 14, "color": "#60A5FA" },
                  { "type": "text", "value": "System Vitals", "size": 14, "weight": "bold" },
                  { "type": "spacer" },
                  { "type": "text", "value": "Up {{system.uptime}}", "size": 11, "weight": "semibold", "opacity": 0.60, "monospaced": true }
                ]
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "hstack", "spacing": 20, "maxHeight": "infinity",
                "children": [
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity",
                    "children": [
                      { "type": "ring", "value": "{{system.cpu}}", "label": "{{system.cpu}}", "color": "#60A5FA", "size": 86, "lineWidth": 8 },
                      { "type": "text", "value": "CPU", "size": 12, "weight": "semibold", "opacity": 0.78 }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity",
                    "children": [
                      { "type": "ring", "value": "{{system.gpu}}", "label": "{{system.gpu}}", "color": "#34D399", "size": 86, "lineWidth": 8 },
                      { "type": "text", "value": "GPU", "size": 12, "weight": "semibold", "opacity": 0.78 }
                    ]
                  }
                ]
              },
              {
                "type": "hstack", "spacing": 20, "maxHeight": "infinity",
                "children": [
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity",
                    "children": [
                      { "type": "ring", "value": "{{system.ram}}", "label": "{{system.ram}}", "color": "#C084FC", "size": 86, "lineWidth": 8 },
                      { "type": "text", "value": "RAM {{system.ram.usedGB}}", "size": 11, "weight": "semibold", "opacity": 0.75, "lineLimit": 1 }
                    ]
                  },
                  {
                    "type": "vstack", "spacing": 6, "maxWidth": "infinity",
                    "children": [
                      { "type": "ring", "value": "{{system.battery}}", "label": "{{system.battery}}", "color": "#4ADE80", "size": 86, "lineWidth": 8 },
                      { "type": "text", "value": "{{system.battery.state}}", "size": 11, "weight": "semibold", "opacity": 0.75, "lineLimit": 1 }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """
    )

    // 12. Live Network Speed & Disk Storage (2x1)
    static let networkDiskMonitor = Template(
        id: "network-disk-monitor",
        name: "Network Speed & Disk Storage",
        subtitle: "Live download/upload throughput graph & SSD capacity bar",
        icon: "network",
        accentHex: "#38BDF8",
        category: .system,
        json: """
        {
          "id": "network-disk-monitor",
          "name": "Network Speed & Disk Storage",
          "category": "System & Controls",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 2.0,
          "glass": { "tint": "#09101A", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack", "alignment": "leading", "spacing": 8, "padding": 16,
            "children": [
              {
                "type": "hstack", "spacing": 10,
                "children": [
                  { "type": "icon", "name": "arrow.down.circle.fill", "size": 13, "color": "#38BDF8" },
                  { "type": "text", "value": "{{system.network.down}}", "size": 13, "weight": "bold", "monospaced": true },
                  { "type": "icon", "name": "arrow.up.circle.fill", "size": 13, "color": "#C084FC" },
                  { "type": "text", "value": "{{system.network.up}}", "size": 13, "weight": "bold", "monospaced": true },
                  { "type": "spacer" }
                ]
              },
              {
                "type": "graph",
                "value": "{{system.network.down}}",
                "style": "bar",
                "color": "#38BDF8",
                "unit": "K",
                "showMinMax": true,
                "height": 54
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "vstack", "spacing": 4,
                "children": [
                  {
                    "type": "hstack",
                    "children": [
                      { "type": "icon", "name": "internaldrive.fill", "size": 11, "opacity": 0.76 },
                      { "type": "text", "value": "Macintosh HD", "size": 11, "weight": "semibold", "opacity": 0.80 },
                      { "type": "spacer" },
                      { "type": "text", "value": "{{system.disk.freeGB}} free", "size": 11, "weight": "bold", "color": "#38BDF8", "monospaced": true }
                    ]
                  },
                  { "type": "bar", "value": "{{system.disk.used}}", "color": "#38BDF8", "height": 6 }
                ]
              }
            ]
          }
        }
        """
    )

    // 13. Wi-Fi & Bluetooth Quick Toggles (2x1)
    static let wifiBluetoothToggles = Template(
        id: "wifi-bluetooth-controls",
        name: "Wi-Fi & Bluetooth Toggles",
        subtitle: "One-click connectivity controls, SSID & live battery",
        icon: "wifi",
        accentHex: "#0A84FF",
        category: .system,
        json: """
        {
          "id": "wifi-bluetooth-controls",
          "name": "Wi-Fi & Bluetooth Toggles",
          "category": "System & Controls",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 2.0,
          "glass": { "tint": "#0C0F18", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "alignment": "leading",
            "spacing": 12,
            "padding": 16,
            "children": [
              {
                "type": "hstack",
                "spacing": 10,
                "maxHeight": "infinity",
                "children": [
                  {
                    "type": "hstack",
                    "spacing": 10,
                    "padding": 12,
                    "maxWidth": "infinity",
                    "maxHeight": "infinity",
                    "background": "{{system.wifiColor}}",
                    "backgroundOpacity": 0.28,
                    "cornerRadius": 18,
                    "onTap": "wifi.toggle",
                    "children": [
                      { "type": "icon", "name": "{{system.wifiIcon}}", "size": 20, "color": "{{system.wifiColor}}" },
                      {
                        "type": "vstack", "alignment": "leading", "spacing": 2,
                        "children": [
                          { "type": "text", "value": "Wi-Fi", "size": 13.5, "weight": "bold" },
                          { "type": "text", "value": "{{system.wifiSSID}}", "size": 11, "opacity": 0.78, "lineLimit": 1 }
                        ]
                      }
                    ]
                  },
                  {
                    "type": "hstack",
                    "spacing": 10,
                    "padding": 12,
                    "maxWidth": "infinity",
                    "maxHeight": "infinity",
                    "background": "{{system.bluetoothColor}}",
                    "backgroundOpacity": 0.28,
                    "cornerRadius": 18,
                    "onTap": "bluetooth.toggle",
                    "children": [
                      { "type": "icon", "name": "{{system.bluetoothIcon}}", "size": 20, "color": "{{system.bluetoothColor}}" },
                      {
                        "type": "vstack", "alignment": "leading", "spacing": 2,
                        "children": [
                          { "type": "text", "value": "Bluetooth", "size": 13.5, "weight": "bold" },
                          { "type": "text", "value": "{{system.bluetooth}}", "size": 11, "opacity": 0.78 }
                        ]
                      }
                    ]
                  }
                ]
              },
              {
                "type": "hstack",
                "spacing": 6,
                "padding": { "horizontal": 4 },
                "children": [
                  { "type": "icon", "name": "{{system.battery.icon}}", "size": 13, "color": "#4ADE80" },
                  { "type": "text", "value": "Battery {{system.battery}} ({{system.battery.state}})", "size": 11.5, "weight": "semibold", "opacity": 0.78, "lineLimit": 1 },
                  { "type": "spacer" },
                  { "type": "text", "value": "CPU {{system.cpu}}", "size": 11.5, "weight": "semibold", "opacity": 0.62, "monospaced": true }
                ]
              }
            ]
          }
        }
        """
    )

    // 14. Up Next Calendar Events (2x1)
    static let upNextCalendar = Template(
        id: "up-next-calendar",
        name: "Up Next Calendar Events",
        subtitle: "Live EventKit upcoming schedule & crisp date badge",
        icon: "calendar",
        accentHex: "#FF453A",
        category: .productivity,
        json: """
        {
          "id": "up-next-calendar",
          "name": "Up Next Calendar Events",
          "category": "Productivity & AI",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 30.0,
          "glass": { "tint": "#140D12", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "hstack",
            "spacing": 16,
            "padding": 18,
            "onTap": "app:com.apple.iCal",
            "children": [
              {
                "type": "vstack",
                "spacing": 3,
                "width": 84,
                "height": 106,
                "background": "#FFFFFF",
                "backgroundOpacity": 0.12,
                "cornerRadius": 18,
                "children": [
                  { "type": "text", "value": "{{date.weekday}}", "size": 10.5, "weight": "bold", "color": "#FF453A", "lineLimit": 1 },
                  { "type": "text", "value": "{{date.day}}", "size": 38, "weight": "bold", "monospaced": true },
                  { "type": "text", "value": "{{date.month}}", "size": 10.5, "weight": "semibold", "opacity": 0.70, "lineLimit": 1 }
                ]
              },
              {
                "type": "vstack",
                "alignment": "leading",
                "spacing": 6,
                "maxWidth": "infinity",
                "children": [
                  { "type": "text", "value": "UP NEXT", "size": 10.5, "weight": "bold", "color": "#FF453A" },
                  { "type": "text", "value": "{{calendar.next.title}}", "size": 16.5, "weight": "bold", "lineLimit": 2 },
                  { "type": "text", "value": "{{calendar.next.time}}", "size": 13, "weight": "semibold", "opacity": 0.74 },
                  { "type": "text", "value": "{{calendar.next.location}}", "size": 11, "opacity": 0.56, "lineLimit": 1 }
                ]
              }
            ]
          }
        }
        """
    )

    // 15. Interactive To-Do Checklist (2x2)
    static let interactiveTodoList = Template(
        id: "interactive-todo-list",
        name: "Interactive To-Do Checklist",
        subtitle: "Clickable checklist with live persistent state",
        icon: "checklist",
        accentHex: "#30D158",
        category: .productivity,
        json: """
        {
          "id": "interactive-todo-list",
          "name": "Interactive To-Do Checklist",
          "category": "Productivity & AI",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 2.0,
          "glass": { "tint": "#0D1214", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "initialState": { "t1": "0", "t2": "1", "t3": "0", "t4": "0", "t5": "0" },
          "root": {
            "type": "vstack",
            "alignment": "leading",
            "spacing": 12,
            "padding": 20,
            "children": [
              {
                "type": "hstack",
                "children": [
                  { "type": "icon", "name": "checklist", "size": 15, "color": "#30D158" },
                  { "type": "text", "value": "Today's Checklist", "size": 15.5, "weight": "bold" },
                  { "type": "spacer" },
                  { "type": "text", "value": "{{date.short}}", "size": 12, "weight": "semibold", "opacity": 0.62 }
                ]
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "hstack", "spacing": 10, "padding": { "horizontal": 10, "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "maxWidth": "infinity", "onTap": "state.toggle:t1",
                "children": [
                  { "type": "icon", "name": "{{state.t1?checkmark.circle.fill:circle}}", "size": 18, "color": "{{state.t1?#30D158:#FFFFFF}}" },
                  { "type": "text", "value": "Arrange desktop widgets on grid", "size": 13.5, "weight": "medium", "opacity": 0.94, "lineLimit": 1 },
                  { "type": "spacer" }
                ]
              },
              {
                "type": "hstack", "spacing": 10, "padding": { "horizontal": 10, "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "maxWidth": "infinity", "onTap": "state.toggle:t2",
                "children": [
                  { "type": "icon", "name": "{{state.t2?checkmark.circle.fill:circle}}", "size": 18, "color": "{{state.t2?#30D158:#FFFFFF}}" },
                  { "type": "text", "value": "Enable System Audio visualizer", "size": 13.5, "weight": "medium", "opacity": 0.94, "lineLimit": 1 },
                  { "type": "spacer" }
                ]
              },
              {
                "type": "hstack", "spacing": 10, "padding": { "horizontal": 10, "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "maxWidth": "infinity", "onTap": "state.toggle:t3",
                "children": [
                  { "type": "icon", "name": "{{state.t3?checkmark.circle.fill:circle}}", "size": 18, "color": "{{state.t3?#30D158:#FFFFFF}}" },
                  { "type": "text", "value": "Build a shell-powered JSON widget", "size": 13.5, "weight": "medium", "opacity": 0.94, "lineLimit": 1 },
                  { "type": "spacer" }
                ]
              },
              {
                "type": "hstack", "spacing": 10, "padding": { "horizontal": 10, "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "maxWidth": "infinity", "onTap": "state.toggle:t4",
                "children": [
                  { "type": "icon", "name": "{{state.t4?checkmark.circle.fill:circle}}", "size": 18, "color": "{{state.t4?#30D158:#FFFFFF}}" },
                  { "type": "text", "value": "Complete 2 Pomodoro sprints", "size": 13.5, "weight": "medium", "opacity": 0.94, "lineLimit": 1 },
                  { "type": "spacer" }
                ]
              },
              {
                "type": "hstack", "spacing": 10, "padding": { "horizontal": 10, "vertical": 8 }, "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "maxWidth": "infinity", "onTap": "state.toggle:t5",
                "children": [
                  { "type": "icon", "name": "{{state.t5?checkmark.circle.fill:circle}}", "size": 18, "color": "{{state.t5?#30D158:#FFFFFF}}" },
                  { "type": "text", "value": "Evening walk & favorite playlist", "size": 13.5, "weight": "medium", "opacity": 0.94, "lineLimit": 1 },
                  { "type": "spacer" }
                ]
              }
            ]
          }
        }
        """
    )

    // 16. Pomodoro Focus Timer (2x2)
    static let pomodoroFocusTimer = Template(
        id: "pomodoro-focus-timer",
        name: "Pomodoro Focus Timer",
        subtitle: "25m Focus / 5m Break countdown ring with audio chime",
        icon: "timer",
        accentHex: "#F43F5E",
        category: .productivity,
        json: """
        {
          "id": "pomodoro-focus-timer",
          "name": "Pomodoro Focus Timer",
          "category": "Productivity & AI",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 1.0,
          "glass": { "tint": "#180C12", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack", "spacing": 14, "padding": 20,
            "children": [
              {
                "type": "hstack",
                "children": [
                  { "type": "icon", "name": "timer", "size": 14, "color": "#FB7185" },
                  { "type": "text", "value": "{{pomodoro.label}}", "size": 12, "weight": "bold", "color": "#FB7185" },
                  { "type": "spacer" },
                  { "type": "text", "value": "Done: {{pomodoro.sessions}}", "size": 11.5, "weight": "semibold", "opacity": 0.68, "monospaced": true }
                ]
              },
              { "type": "spacer" },
              {
                "type": "ring",
                "value": "{{pomodoro.progress}}",
                "label": "{{pomodoro.time}}",
                "color": "#FB7185",
                "size": 166,
                "lineWidth": 12,
                "onTap": "pomodoro.toggle"
              },
              { "type": "spacer" },
              {
                "type": "hstack", "spacing": 10,
                "children": [
                  {
                    "type": "button", "symbol": "arrow.counterclockwise", "label": "Reset", "size": 12.5, "weight": "semibold",
                    "maxWidth": "infinity", "height": 38, "background": "#FFFFFF", "backgroundOpacity": 0.12, "cornerRadius": 14,
                    "onTap": "pomodoro.reset"
                  },
                  {
                    "type": "button", "symbol": "{{pomodoro.icon}}", "label": "Start / Pause", "size": 12.5, "weight": "bold", "color": "#FFFFFF",
                    "maxWidth": "infinity", "height": 38, "background": "#F43F5E", "backgroundOpacity": 0.85, "cornerRadius": 14,
                    "onTap": "pomodoro.toggle"
                  },
                  {
                    "type": "button", "symbol": "cup.and.saucer.fill", "label": "Mode", "size": 12.5, "weight": "semibold",
                    "width": 74, "height": 38, "background": "#FFFFFF", "backgroundOpacity": 0.12, "cornerRadius": 14,
                    "onTap": "pomodoro.mode"
                  }
                ]
              }
            ]
          }
        }
        """
    )

    // 17. Desktop Calculator (2x2)
    static let desktopCalculator = Template(
        id: "desktop-calculator",
        name: "Desktop Calculator",
        subtitle: "Interactive keypad with live recursive expression math",
        icon: "plus.forwardslash.minus",
        accentHex: "#FF9F0A",
        category: .productivity,
        json: """
        {
          "id": "desktop-calculator",
          "name": "Desktop Calculator",
          "category": "Productivity & AI",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 1.0,
          "glass": { "tint": "#0D0E14", "opacity": 0.48, "cornerRadius": 26, "interactive": true },
          "initialState": { "expr": "0" },
          "root": {
            "type": "vstack",
            "spacing": 8,
            "padding": 16,
            "children": [
              {
                "type": "hstack",
                "padding": { "horizontal": 14, "vertical": 10 },
                "background": "#000000",
                "backgroundOpacity": 0.25,
                "cornerRadius": 14,
                "children": [
                  { "type": "spacer" },
                  { "type": "text", "value": "{{state.expr|0}}", "size": 30, "weight": "semibold", "monospaced": true, "lineLimit": 1 }
                ]
              },
              {
                "type": "hstack", "spacing": 8,
                "children": [
                  { "type": "button", "label": "C", "size": 15, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#6B7280", "backgroundOpacity": 0.42, "cornerRadius": 12, "onTap": "state.set:expr=0" },
                  { "type": "button", "label": "⌫", "size": 15, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#6B7280", "backgroundOpacity": 0.42, "cornerRadius": 12, "onTap": "state.backspace:expr" },
                  { "type": "button", "label": "%", "size": 15, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#6B7280", "backgroundOpacity": 0.42, "cornerRadius": 12, "onTap": "state.append:expr=%" },
                  { "type": "button", "label": "÷", "size": 18, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#FF9F0A", "backgroundOpacity": 0.88, "cornerRadius": 12, "onTap": "state.append:expr=/" }
                ]
              },
              {
                "type": "hstack", "spacing": 8,
                "children": [
                  { "type": "button", "label": "7", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=7" },
                  { "type": "button", "label": "8", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=8" },
                  { "type": "button", "label": "9", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=9" },
                  { "type": "button", "label": "×", "size": 18, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#FF9F0A", "backgroundOpacity": 0.88, "cornerRadius": 12, "onTap": "state.append:expr=*" }
                ]
              },
              {
                "type": "hstack", "spacing": 8,
                "children": [
                  { "type": "button", "label": "4", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=4" },
                  { "type": "button", "label": "5", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=5" },
                  { "type": "button", "label": "6", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=6" },
                  { "type": "button", "label": "−", "size": 18, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#FF9F0A", "backgroundOpacity": 0.88, "cornerRadius": 12, "onTap": "state.append:expr=-" }
                ]
              },
              {
                "type": "hstack", "spacing": 8,
                "children": [
                  { "type": "button", "label": "1", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=1" },
                  { "type": "button", "label": "2", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=2" },
                  { "type": "button", "label": "3", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=3" },
                  { "type": "button", "label": "+", "size": 18, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#FF9F0A", "backgroundOpacity": 0.88, "cornerRadius": 12, "onTap": "state.append:expr=+" }
                ]
              },
              {
                "type": "hstack", "spacing": 8,
                "children": [
                  { "type": "button", "label": "0", "size": 16, "weight": "semibold", "maxWidth": "infinity", "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=0" },
                  { "type": "button", "label": ".", "size": 16, "weight": "bold", "width": 70, "height": 42, "background": "#FFFFFF", "backgroundOpacity": 0.14, "cornerRadius": 12, "onTap": "state.append:expr=." },
                  { "type": "button", "label": "=", "size": 19, "weight": "bold", "maxWidth": "infinity", "height": 42, "background": "#0A84FF", "backgroundOpacity": 0.90, "cornerRadius": 12, "onTap": "state.eval:expr" }
                ]
              }
            ]
          }
        }
        """
    )

    // 18. Frequent Apps Launcher Dock (2x1)
    static let frequentAppsDock = Template(
        id: "frequent-apps-dock",
        name: "Frequent Apps Launcher Dock",
        subtitle: "6 most-used & running macOS apps — 1-click launch",
        icon: "square.grid.3x2.fill",
        accentHex: "#64D2FF",
        category: .system,
        json: """
        {
          "id": "frequent-apps-dock",
          "name": "Frequent Apps Launcher Dock",
          "category": "System & Controls",
          "size": { "width": 336, "height": 160 },
          "updateInterval": 4.0,
          "glass": { "tint": "#0D1018", "opacity": 0.42, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack",
            "alignment": "leading",
            "spacing": 10,
            "padding": 16,
            "children": [
              {
                "type": "hstack", "spacing": 6,
                "children": [
                  { "type": "icon", "name": "app.dashed", "size": 12, "color": "#64D2FF" },
                  { "type": "text", "value": "FREQUENT APPS", "size": 10.5, "weight": "bold", "opacity": 0.76 },
                  { "type": "spacer" }
                ]
              },
              {
                "type": "hstack", "spacing": 8, "maxHeight": "infinity",
                "children": [
                  { "type": "vstack", "spacing": 4, "maxWidth": "infinity", "onTap": "app:{{apps.frequent.1.bundleId}}", "children": [
                    { "type": "image", "source": "{{apps.frequent.1.icon}}", "size": 40, "cornerRadius": 10 },
                    { "type": "text", "value": "{{apps.frequent.1.name}}", "size": 9.5, "weight": "medium", "opacity": 0.82, "lineLimit": 1 }
                  ]},
                  { "type": "vstack", "spacing": 4, "maxWidth": "infinity", "onTap": "app:{{apps.frequent.2.bundleId}}", "children": [
                    { "type": "image", "source": "{{apps.frequent.2.icon}}", "size": 40, "cornerRadius": 10 },
                    { "type": "text", "value": "{{apps.frequent.2.name}}", "size": 9.5, "weight": "medium", "opacity": 0.82, "lineLimit": 1 }
                  ]},
                  { "type": "vstack", "spacing": 4, "maxWidth": "infinity", "onTap": "app:{{apps.frequent.3.bundleId}}", "children": [
                    { "type": "image", "source": "{{apps.frequent.3.icon}}", "size": 40, "cornerRadius": 10 },
                    { "type": "text", "value": "{{apps.frequent.3.name}}", "size": 9.5, "weight": "medium", "opacity": 0.82, "lineLimit": 1 }
                  ]},
                  { "type": "vstack", "spacing": 4, "maxWidth": "infinity", "onTap": "app:{{apps.frequent.4.bundleId}}", "children": [
                    { "type": "image", "source": "{{apps.frequent.4.icon}}", "size": 40, "cornerRadius": 10 },
                    { "type": "text", "value": "{{apps.frequent.4.name}}", "size": 9.5, "weight": "medium", "opacity": 0.82, "lineLimit": 1 }
                  ]},
                  { "type": "vstack", "spacing": 4, "maxWidth": "infinity", "onTap": "app:{{apps.frequent.5.bundleId}}", "children": [
                    { "type": "image", "source": "{{apps.frequent.5.icon}}", "size": 40, "cornerRadius": 10 },
                    { "type": "text", "value": "{{apps.frequent.5.name}}", "size": 9.5, "weight": "medium", "opacity": 0.82, "lineLimit": 1 }
                  ]},
                  { "type": "vstack", "spacing": 4, "maxWidth": "infinity", "onTap": "app:{{apps.frequent.6.bundleId}}", "children": [
                    { "type": "image", "source": "{{apps.frequent.6.icon}}", "size": 40, "cornerRadius": 10 },
                    { "type": "text", "value": "{{apps.frequent.6.name}}", "size": 9.5, "weight": "medium", "opacity": 0.82, "lineLimit": 1 }
                  ]}
                ]
              }
            ]
          }
        }
        """
    )

    // 19. Live Photo Frame (Local Folder / URL) (2x2)
    static let photoFrame = Template(
        id: "photo-frame",
        name: "Live Photo Frame",
        subtitle: "Cycles ~/Pictures or live https:// URL — tap to cycle",
        icon: "photo.on.rectangle.angled",
        accentHex: "#F472B6",
        category: .weather,
        json: """
        {
          "id": "photo-frame",
          "name": "Live Photo Frame",
          "category": "Weather & Clocks",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 30.0,
          "glass": { "tint": "#0D0D14", "opacity": 0.30, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "zstack",
            "alignment": "bottomLeading",
            "onTap": "photos.next",
            "children": [
              { "type": "image", "source": "{{photos.random:~/Pictures}}", "contentMode": "fill", "cornerRadius": 26, "maxWidth": "infinity", "maxHeight": "infinity" },
              {
                "type": "hstack",
                "spacing": 6,
                "padding": { "horizontal": 12, "vertical": 7 },
                "background": "#000000",
                "backgroundOpacity": 0.45,
                "cornerRadius": 14,
                "children": [
                  { "type": "icon", "name": "photo.fill", "size": 11, "color": "#FFFFFF" },
                  { "type": "text", "value": "Tap for next photo • {{date.short}}", "size": 11, "weight": "semibold", "color": "#FFFFFF" }
                ]
              }
            ]
          }
        }
        """
    )

    // 20. Tech & World News Headlines Feed (live RSS parser) (2x2)
    static let newsHeadlinesFeed = Template(
        id: "news-headlines-feed",
        name: "Tech & World News Feed",
        subtitle: "Live RSS parser (HN, BBC World, Ars) — click to read",
        icon: "newspaper.fill",
        accentHex: "#F97316",
        category: .productivity,
        json: """
        {
          "id": "news-headlines-feed",
          "name": "Tech & World News Feed",
          "category": "Productivity & AI",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 60.0,
          "glass": { "tint": "#120F0C", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "root": {
            "type": "vstack", "alignment": "leading", "spacing": 10, "padding": 18,
            "children": [
              {
                "type": "hstack", "spacing": 6,
                "children": [
                  { "type": "icon", "name": "newspaper.fill", "size": 14, "color": "#FB923C" },
                  { "type": "text", "value": "TOP HEADLINES", "size": 11.5, "weight": "bold", "color": "#FB923C" },
                  { "type": "spacer" },
                  { "type": "icon", "name": "arrow.clockwise", "size": 12, "opacity": 0.72, "padding": 5, "background": "#FFFFFF", "backgroundOpacity": 0.10, "cornerRadius": 8, "onTap": "news.refresh" }
                ]
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "vstack", "alignment": "leading", "spacing": 2, "padding": 8, "maxWidth": "infinity", "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "onTap": "url:{{news.1.url}}",
                "children": [
                  { "type": "text", "value": "{{news.1.source}}", "size": 9.5, "weight": "bold", "color": "#FB923C" },
                  { "type": "text", "value": "{{news.1.title}}", "size": 12, "weight": "semibold", "lineLimit": 2 }
                ]
              },
              {
                "type": "vstack", "alignment": "leading", "spacing": 2, "padding": 8, "maxWidth": "infinity", "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "onTap": "url:{{news.2.url}}",
                "children": [
                  { "type": "text", "value": "{{news.2.source}}", "size": 9.5, "weight": "bold", "color": "#38BDF8" },
                  { "type": "text", "value": "{{news.2.title}}", "size": 12, "weight": "semibold", "lineLimit": 2 }
                ]
              },
              {
                "type": "vstack", "alignment": "leading", "spacing": 2, "padding": 8, "maxWidth": "infinity", "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "onTap": "url:{{news.3.url}}",
                "children": [
                  { "type": "text", "value": "{{news.3.source}}", "size": 9.5, "weight": "bold", "color": "#34D399" },
                  { "type": "text", "value": "{{news.3.title}}", "size": 12, "weight": "semibold", "lineLimit": 2 }
                ]
              },
              {
                "type": "vstack", "alignment": "leading", "spacing": 2, "padding": 8, "maxWidth": "infinity", "background": "#FFFFFF", "backgroundOpacity": 0.08, "cornerRadius": 12, "onTap": "url:{{news.4.url}}",
                "children": [
                  { "type": "text", "value": "{{news.4.source}}", "size": 9.5, "weight": "bold", "color": "#C084FC" },
                  { "type": "text", "value": "{{news.4.title}}", "size": 12, "weight": "semibold", "lineLimit": 2 }
                ]
              }
            ]
          }
        }
        """
    )

    // 21. Quick Note / Scratchpad (2x2)
    static let quickNoteScratchpad = Template(
        id: "quick-note-scratchpad",
        name: "Quick Note & Scratchpad",
        subtitle: "Persistent desktop notepad with 1-click copy & clear",
        icon: "note.text",
        accentHex: "#FACC15",
        category: .productivity,
        json: """
        {
          "id": "quick-note-scratchpad",
          "name": "Quick Note & Scratchpad",
          "category": "Productivity & AI",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 5.0,
          "glass": { "tint": "#181509", "opacity": 0.44, "cornerRadius": 26, "interactive": true },
          "initialState": {
            "note": "Quick ideas, links, or reminders...\\nType directly on your desktop!"
          },
          "root": {
            "type": "vstack", "alignment": "leading", "spacing": 10, "padding": 18,
            "children": [
              {
                "type": "hstack", "spacing": 6,
                "children": [
                  { "type": "icon", "name": "note.text", "size": 14, "color": "#FACC15" },
                  { "type": "text", "value": "Scratchpad", "size": 14.5, "weight": "bold" },
                  { "type": "spacer" },
                  { "type": "button", "symbol": "doc.on.doc", "label": "Copy", "size": 10.5, "weight": "semibold", "padding": { "horizontal": 8, "vertical": 5 }, "background": "#FFFFFF", "backgroundOpacity": 0.12, "cornerRadius": 9, "onTap": "clipboard.copy:{{state.note}}" },
                  { "type": "button", "symbol": "trash", "label": "Clear", "size": 10.5, "weight": "semibold", "padding": { "horizontal": 8, "vertical": 5 }, "background": "#FFFFFF", "backgroundOpacity": 0.12, "cornerRadius": 9, "onTap": "state.clear:note" }
                ]
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "input",
                "stateKey": "note",
                "placeholder": "Write a quick note…",
                "size": 13.5,
                "multiline": true,
                "maxWidth": "infinity",
                "maxHeight": "infinity"
              }
            ]
          }
        }
        """
    )

    // 22. Ask AI Mini-Assistant (2x2)
    static let askAIMiniCard = Template(
        id: "ask-ai-mini",
        name: "Ask AI Mini-Assistant",
        subtitle: "OpenAI API or on-device Apple Intelligence right on desktop",
        icon: "sparkles",
        accentHex: "#BF5AF2",
        category: .productivity,
        json: """
        {
          "id": "ask-ai-mini",
          "name": "Ask AI Mini-Assistant",
          "category": "Productivity & AI",
          "size": { "width": 336, "height": 336 },
          "updateInterval": 1.0,
          "glass": { "tint": "#140D20", "opacity": 0.46, "cornerRadius": 26, "interactive": true },
          "initialState": {
            "prompt": "",
            "reply": "Type a question below to ask AI directly from your desktop."
          },
          "root": {
            "type": "vstack",
            "alignment": "leading",
            "spacing": 10,
            "padding": 18,
            "children": [
              {
                "type": "hstack", "spacing": 6,
                "children": [
                  { "type": "icon", "name": "sparkles", "size": 14, "color": "#D8B4FE" },
                  { "type": "text", "value": "Ask AI", "size": 15, "weight": "bold" },
                  { "type": "spacer" },
                  { "type": "button", "label": "Quote", "size": 10.5, "weight": "semibold", "padding": { "horizontal": 9, "vertical": 5 }, "background": "#FFFFFF", "backgroundOpacity": 0.12, "cornerRadius": 10, "onTap": "ai.prompt:reply:Give me an inspiring 1-sentence quote." }
                ]
              },
              { "type": "divider", "opacity": 0.14 },
              {
                "type": "text",
                "value": "{{state.reply}}",
                "size": 13.5,
                "weight": "medium",
                "opacity": 0.90,
                "lineLimit": 8,
                "maxHeight": "infinity"
              },
              {
                "type": "hstack",
                "spacing": 8,
                "padding": { "horizontal": 12, "vertical": 9 },
                "background": "#FFFFFF",
                "backgroundOpacity": 0.12,
                "cornerRadius": 16,
                "children": [
                  {
                    "type": "input",
                    "stateKey": "prompt",
                    "placeholder": "Ask anything…",
                    "size": 13,
                    "maxWidth": "infinity",
                    "onSubmit": "ai.prompt:reply:{{state.prompt}}"
                  },
                  {
                    "type": "icon",
                    "name": "arrow.up.circle.fill",
                    "size": 22,
                    "color": "#C084FC",
                    "onTap": "ai.prompt:reply:{{state.prompt}}"
                  }
                ]
              }
            ]
          }
        }
        """
    )

    static let schemaDocsMarkdown = """
    Top-Level Keys:
    • id (string, required), name (string, required), category (optional)
    • size: { "width": 336, "height": 160 } — Custom JSON widgets strictly render at the exact width & height defined here
    • autoSize (optional bool): dynamically size height to fit content (feeds, notes, charts)
    • updateInterval: -1 (60fps live) or seconds (> 0)
    • glass: { tint, opacity, cornerRadius, interactive }
    • initialState: { "key": "default" }
    • root: WidgetNode tree

    Node Types:
    • Layout: vstack, hstack, zstack, spacer, divider
    • Content: text, icon (SF Symbol / app icon), image (artwork, local path, live https:// URL), bar, ring, analogclock, sunarc
    • Graph: graph
        - style: "line" | "area" | "bar"
        - value: live token (e.g. "{{system.gpu}}", "{{shell:...}}") OR static data: [10, 25, 40]
        - color, unit (e.g. "%", "$", "ms"), unitPosition: "prefix" | "suffix" (currency $, €, £, ¥ auto-defaults to "prefix" -> "$47,100")
        - minValue, maxValue, showMinMax (bool)
    • Music: lyrics (synced .lrc, tapToSeek, fontSize, boldness), visualizer, scrubber
    • Interactive: button, input (textfield bound to stateKey; multiline: true for notes)

    Unprivileged Shell Token — {{shell:<command>}}:
    • Executes via /bin/zsh -c under the current unprivileged user (PATH includes /opt/homebrew/bin, /usr/local/bin, /usr/bin, /bin)
    • Supports pipes (|), single/double quotes, nested braces { ... } (e.g. awk '{printf "$%.2f", $1}'), and curl -s network requests
    • Cached automatically by updateInterval (minimum 1s TTL) with a strict 2.0-second timeout per execution
    • On timeout or non-zero exit, displays a compact warning badge (⚠ Timeout / ⚠ Shell error) on the widget face and surfaces exact stderr in the Studio Preview Inspector — raw {{shell:...}} tokens never leak

    Dynamic System & Live Tokens:
    • Battery & Power (instant IOPowerSources event-driven):
        {{system.battery}}, {{system.battery.isCharging}}, {{system.battery.state}}, {{system.battery.timeRemaining}}, {{system.battery.wattage}}, {{system.battery.health}}, {{system.battery.cycles}}, {{system.battery.icon}}
    • Hardware, Audio, Display & Environment:
        {{system.cpu}}, {{system.cpu.temp}}, {{system.gpu}}, {{system.gpu.name}}, {{system.ram}}, {{system.ram.usedGB}}, {{system.ram.totalGB}}, {{system.disk.freeGB}}, {{system.disk.totalGB}}, {{system.disk.used}}, {{system.network.up}}, {{system.network.down}}, {{system.uptime}}, {{system.uptime.short}}, {{system.brightness}}, {{system.volume}}, {{system.isMuted}}, {{system.darkMode}}, {{system.clipboard.preview}}
    • Wi-Fi & Bluetooth:
        {{system.wifi}}, {{system.wifi.ssid}}, {{system.wifi.ip}}, {{system.wifi.rssi}}, {{system.wifiIcon}}, {{system.wifiColor}}, {{system.bluetooth}}, {{system.bluetooth.connectedCount}}, {{system.bluetooth.device1}}, {{system.bluetoothIcon}}, {{system.bluetoothColor}}
    • Time & World Clocks:
        {{time.hh_mm}}, {{time.hh_mm_a}}, {{time.hh}}, {{time.mm}}, {{time.ss}}, {{date.weekday}}, {{date.short}}, {{date.day}}, {{date.month}}, {{day.percent}}, {{day.remaining}}, {{worldclock.nyc/london/tokyo/sydney/sf}}
    • Music: {{music.title}}, {{music.artist}}, {{music.album}}, {{music.lyric}}, {{music.nextLyric}}, {{music.elapsed}}, {{music.duration}}, {{music.progress}}, {{music.artwork}}, {{music.isPlaying}}, {{music.playIcon}}
    • Weather: {{weather.temp}}, {{weather.feelsLike}}, {{weather.condition}}, {{weather.icon}}, {{weather.high}}, {{weather.low}}, {{weather.humidity}}, {{weather.wind}}, {{weather.uv}}, {{weather.city}}, {{weather.day1..4.*}}, {{weather.hour1..4.*}}
    • News (Live RSS) & Pomodoro: {{news.1..6.title/source/url}}, {{pomodoro.time/progress/label/icon/sessions}}
    • Apps, Calendar, Photos & State: {{apps.frequent.1..6.name/icon/bundleId}}, {{calendar.next.title/time/location}}, {{photos.random:~/Pictures}}, {{state.key}}, {{state.key|fallback}}, {{state.key?trueVal:falseVal}}

    onTap Actions (chain multiple with ";"):
    • media.toggle, media.next, media.prev
    • wifi.toggle, bluetooth.toggle, weather.refresh, photos.next, news.refresh
    • pomodoro.toggle, pomodoro.reset, pomodoro.mode
    • url:https://..., app:com.apple.Safari, shortcut:Name, shell:<command>, clipboard.copy:<text>
    • state.set:k=v, state.toggle:k, state.append:k=ch, state.backspace:k, state.clear:k, state.eval:k
    • ai.prompt:replyKey:Your prompt here
    """

    static func aiPrompt(forUserIdea idea: String = "") -> String {
        let requestLine = idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Create a creative, visually balanced WidgetPane v2 desktop widget."
            : "Create a WidgetPane v2 desktop widget for: \(idea.trimmingCharacters(in: .whitespacesAndNewlines))"
        return """
        \(requestLine)
        Output ONLY valid JSON (no markdown fences, no commentary).

        \(schemaDocsMarkdown)
        """
    }
}
