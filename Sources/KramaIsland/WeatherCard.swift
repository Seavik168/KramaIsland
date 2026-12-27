import SwiftUI

/// Both Home surfaces and the expanded Controls card share the same request and status.
struct WeatherCard: View {
    enum Style { case preview, home, controls }

    @ObservedObject var module: WeatherModule
    let now: Date
    let style: Style

    var body: some View {
        Group {
            if let weather = module.weather {
                forecast(weather)
            } else {
                setup
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear(perform: update)
        .onChange(of: style) { _ in update() }
        .onChange(of: now) { _ in update() }
    }

    private func update() {
        module.updateIfNeeded(preview: style == .preview)
    }

    private func forecast(_ weather: IslandWeather) -> some View {
        let hours = weather.upcoming(at: now)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: "location.fill").font(UI.caption(10)).foregroundStyle(UI.info)
                    .accessibilityHidden(true)
                Text("Weather").font(UI.title(12))
                Spacer(minLength: 0)
                freshness(weather.updatedAt)
                if module.phase.isLoading {
                    ProgressView().controlSize(.small).frame(width: 22, height: 22)
                        .accessibilityLabel("Updating weather")
                } else {
                    IconButton(symbol: "arrow.clockwise", help: "Refresh local weather", action: module.refresh)
                }
            }
            HStack(spacing: 5) {
                Image(systemName: weather.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: style == .controls ? 26 : 21, weight: .medium))
                    .accessibilityHidden(true)
                Text(degrees(weather.temperature))
                    .font(UI.numeral(style == .controls ? 30 : 26)).monospacedDigit()
                    .fixedSize()
                    .help("Temperature in degrees Celsius")
                    .accessibilityLabel("\(degrees(weather.temperature)) Celsius")
                VStack(alignment: .trailing, spacing: 2) {
                    Text(weather.description).font(UI.title(12))
                    Text("Feels like \(degrees(weather.apparentTemperature))")
                        .font(UI.caption(10.5)).foregroundStyle(UI.secondaryText)
                }
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .lineLimit(1)
            HStack(spacing: 4) {
                Image(systemName: "wind")
                Text("\(rounded(weather.windSpeed)) km/h")
                Spacer(minLength: 4)
                if let chance = hours.first?.precipitationChance {
                    Image(systemName: "drop.fill").foregroundStyle(UI.info)
                    Text("\(chance)%")
                        .accessibilityLabel("\(chance) percent chance of precipitation next hour")
                }
            }
            .font(UI.caption(11)).monospacedDigit().foregroundStyle(UI.secondaryText)
            .help("Wind speed and chance of precipitation next hour")
            if style == .controls, !hours.isEmpty {
                HairlineDivider()
                hourlyForecast(hours)
            }
        }
    }

    private func freshness(_ date: Date) -> some View {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        let age = minutes == 0 ? "Just now" : minutes < 60 ? "\(minutes)m ago" : "\(minutes / 60)h ago"
        let saved = module.phase.failed || now.timeIntervalSince(date) >= WeatherModule.refreshInterval
        let updated = date.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: 3) {
            if module.phase.failed { Image(systemName: "exclamationmark.circle") }
            Text(age)
        }
        .font(UI.metaFont).lineLimit(1)
        .foregroundStyle(saved ? UI.warning : UI.secondaryText)
        .help(module.phase.failed ? "Update failed. Showing weather from \(updated)." : "Updated at \(updated) by Open-Meteo")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(module.phase.failed ? "Update failed. Last updated \(age)" : "Updated \(age)")
    }

    private func hourlyForecast(_ hours: [IslandWeather.Hour]) -> some View {
        let showChance = hours.contains { ($0.precipitationChance ?? 0) > 0 }
        return HStack(spacing: 2) {
            ForEach(hours) { hour in
                VStack(spacing: 4) {
                    Text(hour.time, format: .dateTime.hour())
                        .font(UI.caption(9.5)).foregroundStyle(UI.secondaryText).minimumScaleFactor(0.8)
                    Image(systemName: hour.symbol)
                        .symbolRenderingMode(.multicolor).font(.system(size: 14, weight: .medium))
                        .frame(height: 17)
                        .accessibilityLabel(IslandWeather.description(for: hour.code))
                    Text(degrees(hour.temperature)).font(UI.numeral(11.5))
                    if showChance {
                        Text(hour.precipitationChance.map { "\($0)%" } ?? "–")
                            .font(UI.caption(9.5)).foregroundStyle(UI.info)
                    }
                }
                .lineLimit(1).monospacedDigit()
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor)
                    .font(.system(size: 16)).accessibilityHidden(true)
                Text("Local weather").font(UI.title(12))
            }
            Text(message).font(UI.body(11)).foregroundStyle(UI.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if module.phase.isLoading {
                    ProgressView().controlSize(.small).accessibilityLabel(message)
                } else if module.phase == .denied {
                    PillButton(title: "Open Settings", symbol: "gearshape", small: true) {
                        PrivacyPane.open(PrivacyPane.location)
                    }
                } else if module.phase.failed {
                    PillButton(title: "Try again", symbol: "arrow.clockwise", small: true, action: module.refresh)
                } else if module.automaticUpdates {
                    PillButton(title: "Update now", symbol: "arrow.clockwise", small: true, action: module.refresh)
                } else {
                    PillButton(title: "Auto-update", prominent: true, small: true,
                               help: "Update every 30 minutes while Weather is open", action: module.enableAutomaticUpdates)
                    PillButton(title: "Load once", small: true, action: module.refresh)
                }
            }
            .frame(height: 22)
        }
    }

    private var message: String {
        switch module.phase {
        case .idle where module.automaticUpdates && style == .preview:
            return "Open the island to update your forecast."
        case .idle: return "Open-Meteo uses your approximate location."
        case .authorizing: return "Allow location access to see your forecast."
        case .locating: return "Finding your location…"
        case .fetching: return "Getting your forecast…"
        case .denied: return "Allow location access for KramaIsland in System Settings."
        case .locationFailed: return "Couldn’t find your location."
        case .forecastFailed: return "Couldn’t reach the forecast service."
        }
    }

    private func rounded(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    private func degrees(_ value: Double) -> String { "\(rounded(value))°" }
}
