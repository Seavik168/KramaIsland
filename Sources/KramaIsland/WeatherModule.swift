import Combine
import CoreLocation
import Foundation

struct IslandWeather: Codable, Equatable {
    struct Hour: Identifiable, Codable, Equatable {
        var id: Date { time }
        let time: Date
        let temperature: Double
        let code: Int
        let isDay: Bool
        let precipitationChance: Int?

        var symbol: String { IslandWeather.symbol(for: code, isDay: isDay) }
    }

    let updatedAt: Date
    let temperature: Double
    let apparentTemperature: Double
    let code: Int
    let windSpeed: Double
    let isDay: Bool
    let hours: [Hour]

    func upcoming(at date: Date) -> [Hour] {
        Array(hours.lazy.filter { $0.time >= date }.prefix(6))
    }

    var symbol: String { Self.symbol(for: code, isDay: isDay) }
    var description: String { Self.description(for: code) }

    static func symbol(for code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func description(for code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Foggy"
        case 51, 53, 55, 56, 57: return "Drizzle"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "Rain"
        case 71, 73, 75, 77, 85, 86: return "Snow"
        case 95, 96, 99: return "Thunderstorm"
        default: return "Conditions unavailable"
        }
    }
}

protocol WeatherSettings: AnyObject {
    var weatherEnabled: Bool { get }
    var weatherAutoRefresh: Bool { get set }
    var weatherCache: Data? { get set }
}

extension AppSettings: WeatherSettings {
    var weatherCache: Data? {
        get { UserDefaults.standard.data(forKey: "weatherForecast") }
        set { UserDefaults.standard.set(newValue, forKey: "weatherForecast") }
    }
}

/// One request at a time across Home and Controls. A location grant alone is never
/// consent to send coordinates. Only explicit actions can prompt for permission.
final class WeatherModule: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Phase: Equatable {
        case idle, authorizing, locating, fetching, denied, locationFailed, forecastFailed

        var isLoading: Bool { self == .authorizing || self == .locating || self == .fetching }
        var failed: Bool { self == .locationFailed || self == .forecastFailed }
    }

    static let refreshInterval: TimeInterval = 30 * 60
    private static let retryInterval: TimeInterval = 5 * 60
    private static let cacheLifetime: TimeInterval = 6 * 60 * 60

    @Published private(set) var weather: IslandWeather?
    @Published private(set) var phase = Phase.idle
    var automaticUpdates: Bool { settings.weatherAutoRefresh }

    private let settings: WeatherSettings
    private let locationManager: CLLocationManager
    private let load: (URL) async throws -> Data
    private let now: () -> Date
    private var task: Task<Void, Never>?
    private var lastLocation: CLLocation?
    private var failedAt: Date?
    private var automaticRequest = false

    init(settings: WeatherSettings = AppSettings.shared, locationManager: CLLocationManager = CLLocationManager(),
         now: @escaping () -> Date = Date.init, load: @escaping (URL) async throws -> Data = OpenMeteo.load) {
        self.settings = settings
        self.locationManager = locationManager
        self.now = now
        self.load = load
        super.init()
        locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        locationManager.delegate = self
        if !settings.weatherEnabled {
            stop()
        } else if let data = settings.weatherCache {
            if authorized, let saved = try? JSONDecoder().decode(IslandWeather.self, from: data),
               Self.isUsable(saved, at: now()) {
                weather = saved
            } else {
                settings.weatherCache = nil
            }
        }
    }

    private var authorized: Bool {
        locationManager.authorizationStatus == .authorizedAlways
    }

    private var requestAllowed: Bool {
        settings.weatherEnabled && authorized && (!automaticRequest || settings.weatherAutoRefresh)
    }

    private static func isUsable(_ forecast: IslandWeather, at date: Date) -> Bool {
        (0..<cacheLifetime).contains(date.timeIntervalSince(forecast.updatedAt))
    }

    /// Driven by the existing Shade clock only while a weather surface is presented.
    func updateIfNeeded(preview: Bool) {
        let date = now()
        if let weather, !Self.isUsable(weather, at: date) {
            self.weather = nil
            settings.weatherCache = nil
        }
        guard !preview, settings.weatherEnabled, automaticUpdates, authorized,
              !phase.isLoading else { return }
        if let weather, date.timeIntervalSince(weather.updatedAt) < Self.refreshInterval { return }
        if let failedAt, (0..<Self.retryInterval).contains(date.timeIntervalSince(failedAt)) { return }
        start(automatic: true)
    }

    func enableAutomaticUpdates() {
        guard settings.weatherEnabled, !phase.isLoading else { return }
        settings.weatherAutoRefresh = true
        refresh()
    }

    func refresh() {
        start(automatic: false)
    }

    private func start(automatic: Bool) {
        guard settings.weatherEnabled, !phase.isLoading else { return }
        automaticRequest = automatic
        switch locationManager.authorizationStatus {
        case .authorizedAlways:
            if let lastLocation, (0..<15 * 60).contains(now().timeIntervalSince(lastLocation.timestamp)) {
                fetch(for: lastLocation)
            } else {
                phase = .locating
                locationManager.requestLocation()
            }
        case .notDetermined:
            guard !automatic else { return }
            phase = .authorizing
            locationManager.requestWhenInUseAuthorization()
        default:
            stop()
            phase = .denied
        }
    }

    func cancelAutomaticUpdate() {
        if automaticRequest && phase.isLoading { cancel() }
    }

    private func cancel() {
        task?.cancel()
        task = nil
        if phase == .locating { locationManager.stopUpdatingLocation() }
        automaticRequest = false
        phase = .idle
    }

    func stop() {
        cancel()
        lastLocation = nil
        weather = nil
        failedAt = nil
        settings.weatherCache = nil
        if settings.weatherAutoRefresh { settings.weatherAutoRefresh = false }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard settings.weatherEnabled else { return }
        switch manager.authorizationStatus {
        case .restricted, .denied:
            stop()
            phase = .denied
        case .authorizedAlways:
            if phase == .authorizing {
                phase = .idle
                refresh()
            } else if phase == .denied {
                phase = .idle
            }
        case .notDetermined:
            if phase != .authorizing, weather != nil || phase.isLoading { stop() }
        @unknown default: stop()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard phase == .locating else { return }
        guard requestAllowed else {
            cancel()
            return
        }
        guard let location = locations.last, location.horizontalAccuracy >= 0,
              CLLocationCoordinate2DIsValid(location.coordinate) else {
            fail(.locationFailed)
            return
        }
        lastLocation = location
        fetch(for: location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard phase == .locating else { return }
        fail(.locationFailed)
    }

    private func fail(_ reason: Phase) {
        failedAt = now()
        phase = reason
    }

    private func fetch(for location: CLLocation) {
        guard let url = OpenMeteo.url(for: location.coordinate) else {
            fail(.forecastFailed)
            return
        }
        phase = .fetching
        task = Task { @MainActor [weak self, load] in
            guard let self, !Task.isCancelled else { return }
            guard self.requestAllowed else { self.cancel(); return }
            let data = try? await load(url)
            guard !Task.isCancelled else { return }
            self.task = nil
            guard self.requestAllowed else {
                self.cancel()
                return
            }
            guard let data, let forecast = try? OpenMeteo.decode(data, at: self.now()) else {
                self.fail(.forecastFailed)
                return
            }
            self.weather = forecast
            self.settings.weatherCache = try? JSONEncoder().encode(forecast)
            self.failedAt = nil
            self.phase = .idle
        }
    }
}

enum OpenMeteo {
    // A request URL contains the rounded coordinates. Persist only the decoded forecast.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        return URLSession(configuration: config)
    }()

    static func load(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    static func url(for coordinate: CLLocationCoordinate2D) -> URL? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        let locale = Locale(identifier: "en_US_POSIX")
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", locale: locale, coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", locale: locale, coordinate.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability,weather_code,is_day"),
            URLQueryItem(name: "forecast_hours", value: "13"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        return components.url
    }

    static func decode(_ data: Data, at date: Date) throws -> IslandWeather {
        let response = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
        let current = response.current
        let hourly = response.hourly
        // Keep each hour aligned with its fields, even if a measurement is missing.
        let hours = hourly.time.indices.compactMap { index -> IslandWeather.Hour? in
            guard let temperature = hourly.temperature2m[safe: index],
                  let code = hourly.weatherCode[safe: index],
                  let day = hourly.isDay[safe: index] else { return nil }
            return IslandWeather.Hour(
                time: Date(timeIntervalSince1970: hourly.time[index]), temperature: temperature,
                code: code, isDay: day == 1, precipitationChance: hourly.precipitationProbability[safe: index]
            )
        }
        return IslandWeather(
            updatedAt: date, temperature: current.temperature2m, apparentTemperature: current.apparentTemperature,
            code: current.weatherCode, windSpeed: current.windSpeed10m, isDay: current.isDay == 1, hours: hours
        )
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let temperature2m: Double
        let apparentTemperature: Double
        let weatherCode: Int
        let isDay: Int
        let windSpeed10m: Double
        enum CodingKeys: String, CodingKey {
            case temperature2m = "temperature_2m", apparentTemperature = "apparent_temperature"
            case weatherCode = "weather_code", isDay = "is_day", windSpeed10m = "wind_speed_10m"
        }
    }
    struct Hourly: Decodable {
        let time: [TimeInterval]
        let isDay: [Int?]
        let temperature2m: [Double?]
        let precipitationProbability: [Int?]
        let weatherCode: [Int?]
        enum CodingKeys: String, CodingKey {
            case time, temperature2m = "temperature_2m", precipitationProbability = "precipitation_probability"
            case weatherCode = "weather_code", isDay = "is_day"
        }
    }
    let current: Current
    let hourly: Hourly
}

private extension Array {
    subscript<Value>(safe index: Index) -> Value? where Element == Value? {
        indices.contains(index) ? self[index] : nil
    }
}
