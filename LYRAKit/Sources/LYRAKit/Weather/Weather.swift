import Foundation

// Weather for the briefing, from Open-Meteo (open-meteo.com, data under CC BY 4.0, free for non-commercial use).
// Off until the user turns it on in Settings. This file only builds the request, checks and decodes the reply,
// and decides when a refresh is worth it; the app makes the single HTTPS request. Only an approximate position
// (rounded to 0.1°, roughly 11 km) leaves the device, never a name, an identifier or anything else.

public struct WeatherSnapshot: Codable, Sendable, Equatable {
    public struct Hour: Codable, Sendable, Equatable {
        public var time: Date
        public var temperature: Double          // °C
        public var code: Int
        public var precipitationChance: Int?    // %
    }
    public struct Day: Codable, Sendable, Equatable {
        public var date: Date
        public var high: Double
        public var low: Double
        public var code: Int
        public var sunrise: Date
        public var sunset: Date
        public var precipitationChance: Int?
    }

    public var fetchedAt: Date
    public var latitude: Double
    public var longitude: Double
    public var temperature: Double              // °C
    public var apparentTemperature: Double
    public var code: Int                        // WMO weather interpretation code
    public var isDay: Bool
    public var windSpeed: Double                // km/h
    public var humidity: Int?
    public var hours: [Hour]                    // the next 12 hours
    public var days: [Day]                      // today first

    public var condition: WeatherCondition { WeatherCondition(code: code) }
    public var today: Day? { days.first }
}

/// The WMO codes Open-Meteo uses, grouped into what LYRA shows and the sky it draws.
public enum WeatherCondition: String, Sendable, CaseIterable {
    case clear, mostlyClear, partlyCloudy, overcast, fog, drizzle, rain, freezingRain, snow, showers, snowShowers, thunderstorm, unknown

    public init(code: Int) {
        self = switch code {
        case 0: .clear
        case 1: .mostlyClear
        case 2: .partlyCloudy
        case 3: .overcast
        case 45, 48: .fog
        case 51, 53, 55: .drizzle
        case 56, 57, 66, 67: .freezingRain
        case 61, 63, 65: .rain
        case 71, 73, 75, 77: .snow
        case 80, 81, 82: .showers
        case 85, 86: .snowShowers
        case 95, 96, 99: .thunderstorm
        default: .unknown
        }
    }

    public var label: String {
        switch self {
        case .clear: "Clear"
        case .mostlyClear: "Mostly clear"
        case .partlyCloudy: "Partly cloudy"
        case .overcast: "Cloudy"
        case .fog: "Fog"
        case .drizzle: "Drizzle"
        case .rain: "Rain"
        case .freezingRain: "Freezing rain"
        case .snow: "Snow"
        case .showers: "Showers"
        case .snowShowers: "Snow showers"
        case .thunderstorm: "Thunderstorms"
        case .unknown: "Unknown"
        }
    }

    /// SF Symbol name (multicolour variants exist for all of these).
    public func symbol(isDay: Bool) -> String {
        switch self {
        case .clear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .mostlyClear, .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .overcast: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain, .showers: "cloud.rain.fill"
        case .freezingRain: "cloud.sleet.fill"
        case .snow, .snowShowers: "cloud.snow.fill"
        case .thunderstorm: "cloud.bolt.rain.fill"
        case .unknown: "questionmark.circle"
        }
    }

    /// How much cloud the briefing's sky should draw, 0…1.
    public var cloudCover: Double {
        switch self {
        case .clear: 0
        case .mostlyClear: 0.2
        case .partlyCloudy: 0.5
        case .unknown: 0.3
        case .overcast, .fog: 0.9
        default: 0.8
        }
    }
}

public enum OpenMeteo {
    public static let host = "api.open-meteo.com"
    public static let attribution = "Weather data by Open-Meteo.com (CC BY 4.0)"
    public static let attributionURL = URL(string: "https://open-meteo.com/")!

    public enum Failure: Error, Equatable, Sendable { case invalidLocation, malformed, implausible }

    /// Rounds to one decimal place, about 11 km: enough for a forecast, too coarse to identify a home.
    public static func approximate(_ degrees: Double) -> Double { (degrees * 10).rounded() / 10 }

    /// The one request LYRA makes. Celsius, km/h and Unix times; converted for display on the device.
    public static func requestURL(latitude: Double, longitude: Double) throws(Failure) -> URL {
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            throw .invalidLocation
        }
        var c = URLComponents()
        c.scheme = "https"; c.host = host; c.path = "/v1/forecast"
        c.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.1f", approximate(latitude))),
            URLQueryItem(name: "longitude", value: String(format: "%.1f", approximate(longitude))),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: "3"),
        ]
        return c.url!
    }

    private struct Response: Decodable {
        struct Current: Decodable {
            var temperature_2m: Double; var apparent_temperature: Double; var weather_code: Int
            var is_day: Int; var wind_speed_10m: Double; var relative_humidity_2m: Int?
        }
        struct Hourly: Decodable {
            var time: [Double]; var temperature_2m: [Double?]; var weather_code: [Int?]; var precipitation_probability: [Int?]?
        }
        struct Daily: Decodable {
            var time: [Double]; var weather_code: [Int?]; var temperature_2m_max: [Double?]; var temperature_2m_min: [Double?]
            var sunrise: [Double?]; var sunset: [Double?]; var precipitation_probability_max: [Int?]?
        }
        var latitude: Double; var longitude: Double
        var current: Current; var hourly: Hourly; var daily: Daily
    }

    /// Decodes and checks a reply. Anything malformed or physically implausible is refused rather than shown.
    public static func decode(_ data: Data, fetchedAt: Date) throws(Failure) -> WeatherSnapshot {
        guard data.count <= 512_000, let r = try? JSONDecoder().decode(Response.self, from: data) else { throw .malformed }
        let plausible: (Double) -> Bool = { $0.isFinite && (-90...60).contains($0) }
        guard plausible(r.current.temperature_2m), plausible(r.current.apparent_temperature),
              (0...99).contains(r.current.weather_code), r.current.wind_speed_10m >= 0, r.current.wind_speed_10m < 500 else {
            throw .implausible
        }
        let h = r.hourly, d = r.daily
        guard h.temperature_2m.count == h.time.count, h.weather_code.count == h.time.count,
              d.weather_code.count == d.time.count, d.temperature_2m_max.count == d.time.count,
              d.temperature_2m_min.count == d.time.count, d.sunrise.count == d.time.count, d.sunset.count == d.time.count else {
            throw .malformed
        }
        var hours: [WeatherSnapshot.Hour] = []
        for i in h.time.indices {
            let t = Date(timeIntervalSince1970: h.time[i])
            guard t >= fetchedAt.addingTimeInterval(-3_600), hours.count < 12,
                  let temp = h.temperature_2m[i], plausible(temp), let code = h.weather_code[i] else { continue }
            hours.append(.init(time: t, temperature: temp, code: code, precipitationChance: h.precipitation_probability?[i]))
        }
        var days: [WeatherSnapshot.Day] = []
        for i in d.time.indices {
            guard let hi = d.temperature_2m_max[i], let lo = d.temperature_2m_min[i], plausible(hi), plausible(lo), hi >= lo,
                  let code = d.weather_code[i], let rise = d.sunrise[i], let set = d.sunset[i] else { continue }
            days.append(.init(date: Date(timeIntervalSince1970: d.time[i]), high: hi, low: lo, code: code,
                              sunrise: Date(timeIntervalSince1970: rise), sunset: Date(timeIntervalSince1970: set),
                              precipitationChance: d.precipitation_probability_max?[i]))
        }
        return WeatherSnapshot(fetchedAt: fetchedAt, latitude: approximate(r.latitude), longitude: approximate(r.longitude),
                               temperature: r.current.temperature_2m, apparentTemperature: r.current.apparent_temperature,
                               code: r.current.weather_code, isDay: r.current.is_day == 1, windSpeed: r.current.wind_speed_10m,
                               humidity: r.current.relative_humidity_2m, hours: hours, days: days)
    }
}

/// When to ask for fresh weather. Requests are rare by design: at most every 30 minutes while LYRA is open,
/// every 2 hours in Low Power Mode or when the device is hot, never in the background, and never more than
/// once every 10 minutes even when the user pulls to refresh.
public enum WeatherPolicy {
    public static let refreshAfter: TimeInterval = 30 * 60
    public static let constrainedRefreshAfter: TimeInterval = 2 * 3_600
    public static let minimumGap: TimeInterval = 10 * 60
    /// Older than this, the weather is not shown at all (it would no longer be true).
    public static let maxDisplayAge: TimeInterval = 6 * 3_600

    public static func shouldFetch(lastFetch: Date?, now: Date, constrained: Bool, userAsked: Bool) -> Bool {
        guard let lastFetch, lastFetch <= now else { return true }
        let age = now.timeIntervalSince(lastFetch)
        if userAsked { return age >= minimumGap }
        return age >= (constrained ? constrainedRefreshAfter : refreshAfter)
    }

    public static func isDisplayable(_ s: WeatherSnapshot, now: Date) -> Bool {
        s.fetchedAt <= now.addingTimeInterval(60) && now.timeIntervalSince(s.fetchedAt) <= maxDisplayAge
    }

    /// One sentence for the spoken briefing, with temperatures already formatted for the user's locale.
    public static func spokenLine(_ s: WeatherSnapshot, temperature: (Double) -> String) -> String {
        var line = "It's \(temperature(s.temperature)) and \(s.condition.label.lowercased())"
        if let t = s.today { line += ", with a high of \(temperature(t.high)) and a low of \(temperature(t.low))" }
        if let p = s.today?.precipitationChance, p >= 40 { line += ". There's a \(p) percent chance of rain or snow" }
        return line + "."
    }
}
