import XCTest
@testable import KramaIsland

final class WeatherModuleTests: XCTestCase {
    func testForecastStartsAtNextHourAndPreservesIndexesAcrossMidnight() {
        let times = ["2026-12-25T00:00", "2026-12-25T22:00", "2026-12-25T23:00"]
            + (0...6).map { "2026-12-26T0\($0):00" }
        XCTAssertEqual(WeatherModule.forecastIndices(times: times, current: "2026-12-25T22:45"), [2, 3, 4, 5, 6, 7])
        XCTAssertEqual(WeatherModule.forecastIndices(times: times, current: "2026-12-26T06:00"), [9])
        XCTAssertTrue(WeatherModule.forecastIndices(times: times, current: "2026-12-26T07:00").isEmpty)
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
