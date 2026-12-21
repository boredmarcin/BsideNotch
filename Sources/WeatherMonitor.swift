import Foundation
import Observation

/// Weather widget's data: current weather for the city typed in the settings, from Open-Meteo (no key, no account).
/// Nothing is asked while weather is off or the city is empty; the city name is the only thing sent.
@MainActor @Observable final class WeatherMonitor {
    static let shared = WeatherMonitor()
    private(set) var now: WeatherNow?
    private(set) var missing = false   // the city typed in was not found
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var place: (city: String, latitude: Double, longitude: Double)?

    /// Called at launch and when the city changes: reads at once, then every half hour, or every minute until a failed read succeeds.
    func apply() {
        reading?.cancel()
        if Demo.on { now = Demo.weather; return onChange() }
        guard Prefs.bool(Prefs.weather), !city.isEmpty else { now = nil; return onChange() }
        reading = Task {
            while !Task.isCancelled {
                let done = await read()
                try? await Task.sleep(for: .seconds(done ? 1800 : 60))
            }
        }
    }

    private var city: String { Prefs.string(Prefs.weatherCity).trimmingCharacters(in: .whitespaces) }

    /// False when Open-Meteo could not be reached.
    private func read() async -> Bool {
        let city = city
        if place?.city != city {
            place = nil
            now = nil
            missing = false
            onChange()
            var search = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
            search.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
            guard let data = await fetch(search.url) else { return false }
            guard let found = weatherPlace(data) else {
                missing = city == self.city
                onChange()
                return true
            }
            place = (city, found.latitude, found.longitude)
        }
        guard let place else { return false }
        var forecast = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        forecast.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)), URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"), URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "temperature_unit", value: Locale.current.measurementSystem == .us ? "fahrenheit" : "celsius"),
        ]
        guard let data = await fetch(forecast.url), !Task.isCancelled, city == self.city else { return false }
        now = weatherNow(data) ?? now
        onChange()
        return true
    }

    private func fetch(_ url: URL?) async -> Data? {
        guard let url, let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
