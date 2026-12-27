import CoreLocation
import SwiftUI
import XCTest
@testable import KramaIsland

private final class WeatherPreferences: WeatherSettings {
    var weatherEnabled = true
    var weatherAutoRefresh = false
    var weatherCache: Data?
}

private final class WeatherLocationStub: CLLocationManager {
    var status = CLAuthorizationStatus.authorizedAlways
    var prompts = 0
    var requests = 0
    override var authorizationStatus: CLAuthorizationStatus { status }
    override func requestWhenInUseAuthorization() { prompts += 1 }
    override func requestLocation() { requests += 1 }
    override func stopUpdatingLocation() {}
}

final class WeatherModuleTests: XCTestCase {
    // 22:00 UTC through 06:00 the following day. The first measurement is missing.
    private static let sample = Data("""
    {
      "latitude": 52.512604, "longitude": 13.419517,
      "current": {"temperature_2m": 27.8, "apparent_temperature": 31.4,
                  "weather_code": 2, "is_day": 1, "wind_speed_10m": 12.1},
      "hourly": {
        "time": [1798236000,1798239600,1798243200,1798246800,1798250400,1798254000,1798257600,1798261200,1798264800],
        "temperature_2m": [null,28,27,27,25,26,26,24,23],
        "precipitation_probability": [0,10,20,45,70,30,0,null],
        "weather_code": [2,1,2,61,95,3,0,0,0],
        "is_day": [1,1,1,1,0,0,0,0,0]
      }
    }
    """.utf8)
    private let start = Date(timeIntervalSince1970: 1_798_236_000 + 45 * 60)

    func testForecastStartsAtNextHourAndPreservesIndexesAcrossMidnight() throws {
        let weather = try OpenMeteo.decode(Self.sample, at: start)
        let hours = weather.upcoming(at: start)
        XCTAssertEqual(hours.map(\.temperature), [28, 27, 27, 25, 26, 26])
        XCTAssertEqual(hours.map(\.precipitationChance), [10, 20, 45, 70, 30, 0])
        XCTAssertEqual(hours.last?.symbol, "moon.stars.fill")
        let sixAM = Date(timeIntervalSince1970: 1_798_264_800)
        XCTAssertEqual(weather.upcoming(at: sixAM).map(\.temperature), [23])
        XCTAssertNil(weather.upcoming(at: sixAM).first?.precipitationChance)
        XCTAssertTrue(weather.upcoming(at: sixAM.addingTimeInterval(1)).isEmpty)
    }

    @MainActor
    func testPermissionIsExplicitAndLateCallbacksCannotRestartWeather() {
        let settings = WeatherPreferences()
        let manager = WeatherLocationStub()
        manager.status = .notDetermined
        let module = WeatherModule(settings: settings, locationManager: manager)
        module.locationManagerDidChangeAuthorization(manager)
        module.updateIfNeeded(preview: false)
        XCTAssertEqual(manager.prompts, 0)
        module.enableAutomaticUpdates()
        module.refresh()
        XCTAssertEqual(manager.prompts, 1)
        XCTAssertTrue(settings.weatherAutoRefresh)
        module.stop()
        manager.status = .authorizedAlways
        module.locationManagerDidChangeAuthorization(manager)
        module.updateIfNeeded(preview: false)
        XCTAssertEqual(manager.requests, 0)
        XCTAssertFalse(settings.weatherAutoRefresh)
        XCTAssertEqual(module.phase, .idle)
    }

    @MainActor
    func testFirstGrantLoadsOnceAndReopeningReusesTheResult() async throws {
        let settings = WeatherPreferences()
        let manager = WeatherLocationStub()
        manager.status = .notDetermined
        let module = WeatherModule(settings: settings, locationManager: manager, now: { self.start }) { _ in
            Self.sample
        }
        module.enableAutomaticUpdates()
        manager.status = .authorizedAlways
        module.locationManagerDidChangeAuthorization(manager)
        module.locationManagerDidChangeAuthorization(manager)
        XCTAssertEqual(manager.requests, 1)
        module.locationManager(manager, didUpdateLocations: [CLLocation(latitude: 52.52, longitude: 13.41)])
        await waitForResult(module)
        XCTAssertNotNil(module.weather)
        XCTAssertTrue(module.automaticUpdates)
        module.updateIfNeeded(preview: false)
        XCTAssertEqual(module.phase, .idle)
        XCTAssertEqual(manager.requests, 1)

        settings.weatherEnabled = false
        module.stop()
        module.updateIfNeeded(preview: false)
        XCTAssertNil(module.weather)
        XCTAssertNil(settings.weatherCache)
        XCTAssertFalse(settings.weatherAutoRefresh)
    }

    @MainActor
    func testLoadOncePersistsForecastWithoutCoordinatesOrAutomaticUpdates() async throws {
        let settings = WeatherPreferences()
        let manager = WeatherLocationStub()
        let module = WeatherModule(settings: settings, locationManager: manager, now: { self.start }) { url in
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.queryItems?.first(where: { $0.name == "latitude" })?.value, "52.52")
            XCTAssertEqual(components.queryItems?.first(where: { $0.name == "longitude" })?.value, "13.41")
            return Self.sample
        }
        module.locationManagerDidChangeAuthorization(manager)
        module.updateIfNeeded(preview: false)
        XCTAssertEqual(manager.requests, 0)
        module.refresh()
        module.refresh()
        XCTAssertEqual(manager.requests, 1)
        module.locationManager(manager, didUpdateLocations: [CLLocation(latitude: 52.519, longitude: 13.4058)])
        await waitForResult(module)
        let cache = try XCTUnwrap(settings.weatherCache)
        XCTAssertFalse(String(decoding: cache, as: UTF8.self).contains("latitude"))
        XCTAssertFalse(String(decoding: cache, as: UTF8.self).contains("longitude"))
        let restored = WeatherModule(settings: settings, locationManager: manager, now: { self.start.addingTimeInterval(3600) })
        XCTAssertEqual(try XCTUnwrap(restored.weather), module.weather)
        restored.updateIfNeeded(preview: false)
        XCTAssertEqual(manager.requests, 1)
        XCTAssertFalse(settings.weatherAutoRefresh)
        manager.status = .denied
        restored.locationManagerDidChangeAuthorization(manager)
        XCTAssertNil(restored.weather)
        XCTAssertNil(settings.weatherCache)
        XCTAssertEqual(restored.phase, .denied)
    }

    @MainActor
    func testAutoRefreshIsThrottledAndFailedUpdateKeepsLastResult() async throws {
        let settings = WeatherPreferences()
        settings.weatherAutoRefresh = true
        let saved = try OpenMeteo.decode(Self.sample, at: start)
        settings.weatherCache = try JSONEncoder().encode(saved)
        let manager = WeatherLocationStub()
        var date = start
        let module = WeatherModule(settings: settings, locationManager: manager, now: { date }) { _ in
            throw URLError(.notConnectedToInternet)
        }
        date.addTimeInterval(1799)
        module.updateIfNeeded(preview: false)
        date.addTimeInterval(1)
        module.updateIfNeeded(preview: true)
        XCTAssertEqual(manager.requests, 0)
        module.updateIfNeeded(preview: false)
        module.updateIfNeeded(preview: false)
        XCTAssertEqual(manager.requests, 1)
        module.locationManager(manager, didUpdateLocations: [CLLocation(latitude: 52.52, longitude: 13.41)])
        XCTAssertEqual(module.weather, saved)
        await waitForResult(module)
        XCTAssertEqual(module.phase, .forecastFailed)
        XCTAssertEqual(module.weather, saved)
        XCTAssertNotNil(settings.weatherCache)
        date.addTimeInterval(299)
        module.updateIfNeeded(preview: false)
        XCTAssertEqual(module.phase, .forecastFailed)
        date.addTimeInterval(1)
        module.updateIfNeeded(preview: false)
        XCTAssertTrue(module.phase.isLoading)
        module.cancelAutomaticUpdate()
        XCTAssertFalse(module.phase.isLoading)
        XCTAssertEqual(module.weather, saved)
        date = start.addingTimeInterval(6 * 3600)
        module.updateIfNeeded(preview: true)
        XCTAssertNil(module.weather)
        XCTAssertNil(settings.weatherCache)
    }

    @MainActor
    private func waitForResult(_ module: WeatherModule) async {
        let done = expectation(description: "Weather settled")
        let observer = module.$phase.first { !$0.isLoading }.sink { _ in done.fulfill() }
        await fulfillment(of: [done], timeout: 2)
        observer.cancel()
    }

    func testWeatherCodesMapToReadableConditions() {
        XCTAssertEqual(IslandWeather.description(for: 0), "Clear")
        XCTAssertEqual(IslandWeather.description(for: 61), "Rain")
        XCTAssertEqual(IslandWeather.description(for: 95), "Thunderstorm")
        XCTAssertEqual(IslandWeather.description(for: -1), "Conditions unavailable")
    }

    func testClearWeatherUsesDayOrNightSymbol() {
        XCTAssertEqual(IslandWeather.symbol(for: 0, isDay: true), "sun.max.fill")
        XCTAssertEqual(IslandWeather.symbol(for: 0, isDay: false), "moon.stars.fill")
    }
}

extension WeatherModuleTests {
    @MainActor
    func testWeatherLayouts() throws {
        guard let path = ProcessInfo.processInfo.environment["ISLAND_REVIEW_PATH"] else {
            throw XCTSkip("Set ISLAND_REVIEW_PATH to capture the weather layouts")
        }
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let settings = WeatherPreferences()
        let empty = WeatherModule(settings: settings, locationManager: WeatherLocationStub())
        settings.weatherCache = try JSONEncoder().encode(OpenMeteo.decode(Self.sample, at: start))
        let loaded = WeatherModule(settings: settings, locationManager: WeatherLocationStub(), now: { self.start })
        let deniedManager = WeatherLocationStub()
        deniedManager.status = .denied
        let denied = WeatherModule(settings: WeatherPreferences(), locationManager: deniedManager)
        denied.locationManagerDidChangeAuthorization(deniedManager)
        let stale = WeatherModule(settings: settings, locationManager: WeatherLocationStub(), now: { self.start })
        stale.refresh()
        stale.locationManager(WeatherLocationStub(), didFailWithError: URLError(.notConnectedToInternet))
        let later = start.addingTimeInterval(70 * 60)
        let cards = VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 20) {
                WeatherCard(module: empty, now: start, style: .home).frame(width: 155, height: HomeLayout.rowHeight)
                WeatherCard(module: loaded, now: start, style: .home).frame(width: 185, height: HomeLayout.rowHeight)
                WeatherCard(module: stale, now: later, style: .preview).frame(width: 155, height: HomeLayout.rowHeight)
            }
            HStack(alignment: .top, spacing: 20) {
                WeatherCard(module: loaded, now: start, style: .controls).islandCard().frame(width: 228)
                WeatherCard(module: stale, now: later, style: .controls).islandCard().frame(width: 284)
            }
            HStack(alignment: .top, spacing: 20) {
                WeatherCard(module: empty, now: start, style: .controls).islandCard().frame(width: 228)
                WeatherCard(module: denied, now: start, style: .controls).islandCard().frame(width: 284)
            }
        }
        .padding(20).foregroundStyle(UI.primaryText).background(Color(white: 0.05)).environment(\.colorScheme, .dark)
        for theme in IslandTheme.allCases {
            let renderer = ImageRenderer(content: cards.environment(\.islandTheme, theme))
            renderer.scale = 2
            let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: directory.appending(path: "weather-\(theme.rawValue).png"))
        }
    }
}
