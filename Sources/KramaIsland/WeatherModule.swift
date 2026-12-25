import CoreLocation
import Foundation
import SwiftUI

struct IslandWeather: Equatable {
    struct Hour: Identifiable, Equatable {
        let id: String
        let time: String
        let temperature: Double
        let code: Int
        let precipitationChance: Int
    }

    let temperature: Double
    let apparentTemperature: Double
    let code: Int
    let windSpeed: Double
    let isDay: Bool
    let hours: [Hour]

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

/// Only an explicit Load or Refresh action starts a request. Opening Home and receiving
/// the initial authorization callback must never send coordinates.
final class WeatherModule: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var weather: IslandWeather?
    @Published private(set) var message = "Load with approximate location via Open-Meteo"
    @Published private(set) var isLoading = false

    private let locationManager = CLLocationManager()
    private var task: URLSessionDataTask?
    private var lastLocation: CLLocation?
    private var awaitingPermission = false
    private var requestID = UUID()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    func refresh() {
        guard AppSettings.shared.weatherEnabled, !isLoading else { return }
        guard CLLocationManager.locationServicesEnabled() else {
            message = "Location Services is turned off"
            return
        }
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if let lastLocation, Date().timeIntervalSince(lastLocation.timestamp) < 15 * 60 {
                fetch(for: lastLocation)
            } else {
                isLoading = true
                message = "Finding your location…"
                locationManager.requestLocation()
            }
        case .notDetermined:
            message = "Allow location to show your forecast"
            awaitingPermission = true
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            message = "Allow location in System Settings to load weather"
        @unknown default:
            message = "Location permission is unavailable"
        }
    }

    func stop() {
        awaitingPermission = false
        requestID = UUID()
        task?.cancel()
        task = nil
        lastLocation = nil
        weather = nil
        isLoading = false
        message = "Load with approximate location via Open-Meteo"
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .restricted, .denied:
            stop()
            message = "Allow location in System Settings to load weather"
        case .authorizedAlways, .authorizedWhenInUse:
            if awaitingPermission {
                awaitingPermission = false
                refresh()
            }
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isLoading, task == nil, AppSettings.shared.weatherEnabled, let location = locations.last else { return }
        lastLocation = location
        fetch(for: location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard isLoading, task == nil else { return }
        isLoading = false
        message = "Could not find your location"
    }

    private func fetch(for location: CLLocation) {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        let locale = Locale(identifier: "en_US_POSIX")
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", locale: locale, location.coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", locale: locale, location.coordinate.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability,weather_code"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        guard let url = components.url else { return }
        let id = UUID()
        requestID = id
        task?.cancel()
        isLoading = true
        message = "Loading forecast…"
        task = URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard let self else { return }
            let result: Result<IslandWeather, Error> = Result {
                if let error { throw error }
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let data else {
                    throw URLError(.badServerResponse)
                }
                let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
                let hours = Self.forecastIndices(times: decoded.hourly.time, current: decoded.current.time)
                    .compactMap { index -> IslandWeather.Hour? in
                        let time = decoded.hourly.time[index]
                        guard let temperature = decoded.hourly.temperature2m[safe: index],
                              let code = decoded.hourly.weatherCode[safe: index] else { return nil }
                        return IslandWeather.Hour(
                            id: "\(time)-\(index)", time: Self.hourLabel(time), temperature: temperature,
                            code: code, precipitationChance: decoded.hourly.precipitationProbability[safe: index] ?? 0
                        )
                    }
                return IslandWeather(
                    temperature: decoded.current.temperature2m, apparentTemperature: decoded.current.apparentTemperature,
                    code: decoded.current.weatherCode, windSpeed: decoded.current.windSpeed10m,
                    isDay: decoded.current.isDay == 1, hours: hours
                )
            }
            DispatchQueue.main.async {
                guard self.requestID == id else { return }
                self.task = nil
                self.isLoading = false
                switch result {
                case .success(let weather): self.weather = weather; self.message = "Updated now"
                case .failure: self.weather = nil; self.message = "Forecast unavailable — try again"
                }
            }
        }
        task?.resume()
    }

    /// Both arrays use the forecast location's ISO local time. Keep original indexes
    /// for the parallel temperature, condition and precipitation fields.
    static func forecastIndices(times: [String], current: String) -> [Int] {
        Array(times.indices.filter { times[$0] >= current }.prefix(6))
    }

    private static func hourLabel(_ apiTime: String) -> String {
        let clock = apiTime.split(separator: "T").last.map(String.init) ?? apiTime
        let parts = clock.split(separator: ":")
        guard let hour = Int(parts.first ?? "") else { return clock }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "h a"
        return formatter.string(from: Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date())
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let time: String
        let temperature2m: Double
        let apparentTemperature: Double
        let weatherCode: Int
        let isDay: Int
        let windSpeed10m: Double
        enum CodingKeys: String, CodingKey {
            case time
            case temperature2m = "temperature_2m", apparentTemperature = "apparent_temperature"
            case weatherCode = "weather_code", isDay = "is_day", windSpeed10m = "wind_speed_10m"
        }
    }
    struct Hourly: Decodable {
        let time: [String]
        let temperature2m: [Double]
        let precipitationProbability: [Int]
        let weatherCode: [Int]
        enum CodingKeys: String, CodingKey {
            case time, temperature2m = "temperature_2m", precipitationProbability = "precipitation_probability"
            case weatherCode = "weather_code"
        }
    }
    let current: Current
    let hourly: Hourly
}

private extension Array {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}

struct WeatherCard: View {
    @ObservedObject var module: WeatherModule

    var body: some View {
        Group {
            if let weather = module.weather {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Image(systemName: weather.symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(UI.info)
                            .frame(width: 28, height: 28).background(UI.tileFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Current location").font(UI.metaFont).foregroundStyle(UI.secondaryText)
                            Text(weather.description).font(UI.title(11))
                        }
                        Spacer(minLength: 2)
                        Text("\(Int(weather.temperature.rounded()))°").font(UI.numeral(23)).monospacedDigit()
                        IconButton(symbol: "arrow.clockwise", size: 22, help: "Refresh weather") { module.refresh() }
                    }
                    HStack(spacing: 5) {
                        weatherDetail("Feels", "\(Int(weather.apparentTemperature.rounded()))°", symbol: "person.fill")
                        weatherDetail("Wind", "\(Int(weather.windSpeed.rounded())) km/h", symbol: "wind")
                    }
                    if !weather.hours.isEmpty {
                        HStack(spacing: 3) {
                            ForEach(weather.hours) { hour in
                                VStack(spacing: 3) {
                                    Text(hour.time).font(.system(size: 8, weight: .medium)).foregroundStyle(UI.tertiaryText)
                                    Image(systemName: IslandWeather.symbol(for: hour.code)).font(.system(size: 10, weight: .medium)).foregroundStyle(UI.secondaryText)
                                    Text("\(Int(hour.temperature.rounded()))°").font(.system(size: 9, weight: .semibold, design: .rounded))
                                    Text(hour.precipitationChance > 0 ? "\(hour.precipitationChance)%" : " ")
                                        .font(.system(size: 7.5, weight: .medium, design: .rounded)).foregroundStyle(UI.info)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: module.isLoading ? "location.fill" : "cloud.sun.fill").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UI.info).frame(width: 26, height: 26).background(UI.tileFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Local Weather").font(UI.title(10.5))
                        Text(module.message).font(UI.body(9)).foregroundStyle(UI.secondaryText).lineLimit(2)
                    }
                    Spacer(minLength: 2)
                    PillButton(title: module.isLoading ? "Loading" : "Load", symbol: "location.fill", small: true) { module.refresh() }
                        .disabled(module.isLoading)
                }
            }
        }
        .islandCard(padding: UI.cardPadding)
    }

    private func weatherDetail(_ label: String, _ value: String, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold))
            Text(label).font(.system(size: 8.5, weight: .medium))
            Spacer(minLength: 0)
            Text(value).font(.system(size: 8.5, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .foregroundStyle(UI.secondaryText).padding(.horizontal, 6).padding(.vertical, 4)
        .background(UI.tileFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
