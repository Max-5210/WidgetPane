import Foundation
import CoreLocation
import Combine

struct DailyForecast: Identifiable, Equatable, Sendable {
    let id: Int
    let dayName: String
    let icon: String
    let condition: String
    let high: Double
    let low: Double
}

struct HourlyForecast: Identifiable, Equatable, Sendable {
    let id: Int
    let timeLabel: String
    let icon: String
    let temperature: Double
    let uvIndex: Double
}

struct WeatherSnapshot: Equatable, Sendable {
    var temperature: Double = 0
    var feelsLike: Double = 0
    var condition: String = "Loading…"
    var icon: String = "cloud.sun.fill"
    var high: Double = 0
    var low: Double = 0
    var humidity: Int = 0
    var windSpeed: Double = 0
    var uvIndex: Double = 0
    var city: String = "—"
    var days: [DailyForecast] = []
    var hourly: [HourlyForecast] = []
    var lastUpdated: Date?
    var isLoaded: Bool = false
}

@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var snapshot = WeatherSnapshot()
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastError: String?

    private let settings: SettingsStore
    private let locationManager = CLLocationManager()
    private var refreshTimer: Timer?
    private var lastCoordinate: CLLocationCoordinate2D?
    private var lastGeocodedCity: String = ""
    private var fetchTask: Task<Void, Never>?
    private let session: URLSession

    init(settings: SettingsStore) {
        self.settings = settings
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: config)
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        refresh(force: true)
        guard refreshTimer == nil else { return }
        let t = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh(force: false)
            }
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        fetchTask?.cancel()
        fetchTask = nil
    }

    func requestLocationPermission() {
        locationManager.requestWhenInUseAuthorization()
        let st = locationManager.authorizationStatus
        if st == .authorizedAlways || st == .authorized {
            locationManager.requestLocation()
        }
    }

    func refresh(force: Bool = true) {
        let auth = locationManager.authorizationStatus
        if (auth == .authorizedAlways || auth == .authorized) && (force || lastCoordinate == nil) {
            locationManager.requestLocation()
        }

        if let coord = lastCoordinate, auth == .authorizedAlways || auth == .authorized {
            fetchForecast(lat: coord.latitude, lon: coord.longitude, fallbackCity: snapshot.city == "—" ? settings.weatherManualCity : snapshot.city)
        } else {
            let city = settings.weatherManualCity.trimmingCharacters(in: .whitespacesAndNewlines)
            fetchByCityName(city.isEmpty ? "Sydney" : city)
        }
    }

    func formattedTemp(_ celsius: Double) -> String {
        if settings.weatherUseCelsius {
            return "\(Int(celsius.rounded()))°"
        } else {
            let f = celsius * 9.0 / 5.0 + 32.0
            return "\(Int(f.rounded()))°"
        }
    }

    func formattedWind(_ kmh: Double) -> String {
        if settings.weatherUseCelsius {
            return "\(Int(kmh.rounded())) km/h"
        } else {
            return "\(Int((kmh * 0.621371).rounded())) mph"
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            if status == .authorizedAlways || status == .authorized {
                manager.requestLocation()
            } else {
                self?.refresh(force: true)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let coord = loc.coordinate
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.lastCoordinate = coord
            let cityName = await self.reverseGeocodeCity(for: loc)
            self.fetchForecast(lat: coord.latitude, lon: coord.longitude, fallbackCity: cityName)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let city = self.settings.weatherManualCity.trimmingCharacters(in: .whitespacesAndNewlines)
            self.fetchByCityName(city.isEmpty ? "Sydney" : city)
        }
    }

    private func reverseGeocodeCity(for location: CLLocation) async -> String {
        do {
            let placemarks = try await CLGeocoder().reverseGeocodeLocation(location)
            if let p = placemarks.first {
                return p.locality ?? p.administrativeArea ?? p.country ?? settings.weatherManualCity
            }
        } catch {
            // Fall back silently
        }
        return settings.weatherManualCity
    }

    // MARK: - Open-Meteo Geocoding + Forecast API (No API Key Required)

    private func fetchByCityName(_ city: String) {
        fetchTask?.cancel()
        isRefreshing = true
        lastError = nil

        fetchTask = Task { [weak self] in
            guard let self else { return }
            defer { self.isRefreshing = false }

            guard var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return }
            comps.queryItems = [
                URLQueryItem(name: "name", value: city),
                URLQueryItem(name: "count", value: "1"),
                URLQueryItem(name: "language", value: "en"),
                URLQueryItem(name: "format", value: "json")
            ]
            guard let url = comps.url else { return }

            do {
                let (data, _) = try await session.data(from: url)
                guard !Task.isCancelled else { return }
                let geo = try JSONDecoder().decode(GeocodingResponse.self, from: data)
                guard let first = geo.results?.first else {
                    self.lastError = "City '\(city)' not found."
                    return
                }
                self.lastGeocodedCity = first.name
                await self.performForecastRequest(lat: first.latitude, lon: first.longitude, cityName: first.name)
            } catch {
                if !Task.isCancelled {
                    self.lastError = error.localizedDescription
                }
            }
        }
    }

    private func fetchForecast(lat: Double, lon: Double, fallbackCity: String) {
        fetchTask?.cancel()
        isRefreshing = true
        lastError = nil

        fetchTask = Task { [weak self] in
            guard let self else { return }
            defer { self.isRefreshing = false }
            await self.performForecastRequest(lat: lat, lon: lon, cityName: fallbackCity)
        }
    }

    private func performForecastRequest(lat: Double, lon: Double, cityName: String) async {
        guard var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { return }
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", lon)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,is_day,weather_code,wind_speed_10m,uv_index"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,uv_index,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "5")
        ]
        guard let url = comps.url else { return }

        do {
            let (data, response) = try await session.data(from: url)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                self.lastError = "Weather API unavailable."
                return
            }
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            let isDay = (decoded.current.is_day ?? 1) == 1
            let mapped = Self.mapWMO(code: decoded.current.weather_code, isDay: isDay)

            let dateParser = DateFormatter()
            dateParser.dateFormat = "yyyy-MM-dd"
            let dayNameFmt = DateFormatter()
            dayNameFmt.dateFormat = "EEE"

            var forecasts: [DailyForecast] = []
            let count = min(
                decoded.daily.time.count,
                min(decoded.daily.weather_code.count,
                    min(decoded.daily.temperature_2m_max.count, decoded.daily.temperature_2m_min.count))
            )
            // Build day1..day4 starting from tomorrow if available
            let startIdx = count >= 5 ? 1 : 0
            for offset in 0..<4 {
                let idx = startIdx + offset
                guard idx < count else { break }
                let rawDate = decoded.daily.time[idx]
                let dayLabel: String
                if let d = dateParser.date(from: rawDate) {
                    dayLabel = dayNameFmt.string(from: d)
                } else {
                    dayLabel = "D\(offset + 1)"
                }
                let dayInfo = Self.mapWMO(code: decoded.daily.weather_code[idx], isDay: true)
                forecasts.append(DailyForecast(
                    id: offset + 1,
                    dayName: dayLabel,
                    icon: dayInfo.icon,
                    condition: dayInfo.condition,
                    high: decoded.daily.temperature_2m_max[idx],
                    low: decoded.daily.temperature_2m_min[idx]
                ))
            }

            let todayHigh = decoded.daily.temperature_2m_max.first ?? decoded.current.temperature_2m
            let todayLow = decoded.daily.temperature_2m_min.first ?? decoded.current.temperature_2m

            // Parse next 4 upcoming hours
            var hourlyList: [HourlyForecast] = []
            if let h = decoded.hourly {
                let isoHourFmt = DateFormatter()
                isoHourFmt.dateFormat = "yyyy-MM-dd'T'HH:mm"
                let outHourFmt = DateFormatter()
                outHourFmt.dateFormat = "ha"
                let now = Date()
                let hCount = min(h.time.count, min(h.temperature_2m.count, h.weather_code.count))
                for idx in 0..<hCount where hourlyList.count < 4 {
                    if let d = isoHourFmt.date(from: h.time[idx]), d >= now.addingTimeInterval(-1800) {
                        let isHDay = (h.is_day?.indices.contains(idx) == true ? (h.is_day?[idx] ?? 1) : 1) == 1
                        let mappedH = Self.mapWMO(code: h.weather_code[idx], isDay: isHDay)
                        let uv = h.uv_index?.indices.contains(idx) == true ? (h.uv_index?[idx] ?? 0) : 0
                        hourlyList.append(HourlyForecast(
                            id: hourlyList.count + 1,
                            timeLabel: outHourFmt.string(from: d),
                            icon: mappedH.icon,
                            temperature: h.temperature_2m[idx],
                            uvIndex: uv
                        ))
                    }
                }
            }

            let curUV = decoded.current.uv_index ?? hourlyList.first?.uvIndex ?? 0

            self.snapshot = WeatherSnapshot(
                temperature: decoded.current.temperature_2m,
                feelsLike: decoded.current.apparent_temperature ?? decoded.current.temperature_2m,
                condition: mapped.condition,
                icon: mapped.icon,
                high: todayHigh,
                low: todayLow,
                humidity: decoded.current.relative_humidity_2m ?? 0,
                windSpeed: decoded.current.wind_speed_10m ?? 0,
                uvIndex: curUV,
                city: cityName.isEmpty ? settings.weatherManualCity : cityName,
                days: forecasts,
                hourly: hourlyList,
                lastUpdated: Date(),
                isLoaded: true
            )
            self.lastError = nil
        } catch {
            if !Task.isCancelled {
                self.lastError = error.localizedDescription
            }
        }
    }

    static func mapWMO(code: Int, isDay: Bool) -> (condition: String, icon: String) {
        switch code {
        case 0:
            return ("Clear", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1:
            return ("Mostly Clear", isDay ? "sun.min.fill" : "moon.fill")
        case 2:
            return ("Partly Cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3:
            return ("Overcast", "cloud.fill")
        case 45, 48:
            return ("Fog", "cloud.fog.fill")
        case 51, 53, 55:
            return ("Drizzle", "cloud.drizzle.fill")
        case 56, 57:
            return ("Freezing Drizzle", "cloud.sleet.fill")
        case 61, 63:
            return ("Rain", "cloud.rain.fill")
        case 65:
            return ("Heavy Rain", "cloud.heavyrain.fill")
        case 66, 67:
            return ("Freezing Rain", "cloud.sleet.fill")
        case 71, 73, 75, 77:
            return ("Snow", "cloud.snow.fill")
        case 80, 81, 82:
            return ("Showers", isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill")
        case 85, 86:
            return ("Snow Showers", "cloud.snow.fill")
        case 95, 96, 99:
            return ("Thunderstorm", "cloud.bolt.rain.fill")
        default:
            return ("Cloudy", "cloud.fill")
        }
    }
}

private struct GeocodingResponse: Decodable {
    struct Result: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
    }
    let results: [Result]?
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let apparent_temperature: Double?
        let relative_humidity_2m: Int?
        let is_day: Int?
        let weather_code: Int
        let wind_speed_10m: Double?
        let uv_index: Double?
    }
    struct Hourly: Decodable {
        let time: [String]
        let temperature_2m: [Double]
        let weather_code: [Int]
        let uv_index: [Double]?
        let is_day: [Int]?
    }
    struct Daily: Decodable {
        let time: [String]
        let weather_code: [Int]
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
    }
    let current: Current
    let hourly: Hourly?
    let daily: Daily
}
