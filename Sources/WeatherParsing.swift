import Foundation

/// Current weather as the calendar bubble shows it.
struct WeatherNow: Equatable {
    var temperature: Double
    var symbol: String   // SF Symbol name
    var high: Double? = nil   // today's highest and lowest temperature
    var low: Double? = nil
}

/// Latitude and longitude of the first place in an Open-Meteo geocoding answer.
func weatherPlace(_ data: Data) -> (latitude: Double, longitude: Double)? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let first = (root["results"] as? [[String: Any]])?.first,
          let latitude = first["latitude"] as? Double, let longitude = first["longitude"] as? Double else { return nil }
    return (latitude, longitude)
}

/// Temperature and sky of an Open-Meteo forecast answer asked for `current=temperature_2m,weather_code,is_day`,
/// with today's high and low when `daily=temperature_2m_max,temperature_2m_min` was asked too.
func weatherNow(_ data: Data) -> WeatherNow? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let current = root["current"] as? [String: Any],
          let temperature = current["temperature_2m"] as? Double, let code = current["weather_code"] as? Int else { return nil }
    let daily = root["daily"] as? [String: Any]
    return WeatherNow(temperature: temperature, symbol: weatherSymbol(code: code, day: (current["is_day"] as? Int ?? 1) == 1),
                      high: (daily?["temperature_2m_max"] as? [Double])?.first, low: (daily?["temperature_2m_min"] as? [Double])?.first)
}

/// SF Symbol for a WMO weather code.
func weatherSymbol(code: Int, day: Bool) -> String {
    switch code {
    case 0: day ? "sun.max.fill" : "moon.stars.fill"
    case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
    case 3: "cloud.fill"
    case 45, 48: "cloud.fog.fill"
    case 51...57: "cloud.drizzle.fill"
    case 61...67, 80...82: "cloud.rain.fill"
    case 71...77, 85, 86: "cloud.snow.fill"
    case 95...99: "cloud.bolt.rain.fill"
    default: "cloud.fill"
    }
}
