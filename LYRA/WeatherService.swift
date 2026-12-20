import CoreLocation
import Foundation
import LYRAKit
import Observation

/// Weather for the Daily Briefing, from Open-Meteo. Off by default: nothing is requested until the user turns it on
/// in Settings → Weather, and turning it off deletes the cached forecast.
///
/// One HTTPS request per refresh, only while LYRA is open, at most every 30 minutes (2 hours in Low Power Mode or
/// when the device is warm). The request carries an approximate position (0.1°, about 11 km) and nothing else:
/// an ephemeral session, no cookies, no cache, no identifiers. The location is read once per refresh; only the
/// rounded position that comes back with the forecast is kept, with the cached forecast.
@MainActor @Observable
final class WeatherService {
    static let shared = WeatherService()

    enum Status: Equatable { case off, idle, locating, loading, failed(String) }

    private static let enabledKey = "weather.enabled", cacheKey = "weather.snapshot"
    private let defaults: UserDefaults

    private(set) var snapshot: WeatherSnapshot?
    /// The city for the rounded forecast position (Apple's geocoder, once per new position; cached, never the exact location).
    private(set) var placeName: String? = UserDefaults.standard.string(forKey: "weather.place")
    private(set) var status: Status
    private(set) var lastAttempt: Date?
    private var inFlight = false

    var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        status = defaults.bool(forKey: Self.enabledKey) ? .idle : .off
        if let data = defaults.data(forKey: Self.cacheKey) {
            snapshot = try? JSONDecoder().decode(WeatherSnapshot.self, from: data)
            if snapshot == nil { HealthLog.shared.record("Weather", "The saved forecast couldn't be read; a new one will be fetched when weather updates.") }
        }
    }

    /// The forecast if it is recent enough to still be true.
    var current: WeatherSnapshot? {
        guard let snapshot, WeatherPolicy.isDisplayable(snapshot, now: Date()) else { return nil }
        return snapshot
    }

    func setEnabled(_ on: Bool) {
        defaults.set(on, forKey: Self.enabledKey)
        if on {
            status = .idle
            Task { await refresh(userAsked: true) }
        } else {
            snapshot = nil; lastAttempt = nil; placeName = nil
            defaults.removeObject(forKey: "weather.place"); defaults.removeObject(forKey: "weather.placeKey")
            defaults.removeObject(forKey: Self.cacheKey)
            status = .off
        }
    }

    private func nameThePlace(_ s: WeatherSnapshot) async {
        let key = String(format: "%.1f,%.1f", s.latitude, s.longitude)
        guard defaults.string(forKey: "weather.placeKey") != key else { return }
        let marks = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: s.latitude, longitude: s.longitude))
        guard let city = marks?.first?.locality else { return }
        placeName = city
        defaults.set(city, forKey: "weather.place"); defaults.set(key, forKey: "weather.placeKey")
    }

    /// Refreshes if the policy allows. `userAsked` is a pull to refresh or the first time weather is turned on.
    func refresh(userAsked: Bool = false) async {
        guard isEnabled, !inFlight else { return }
        let energy = EnergyState.current()
        let constrained = energy.lowPowerMode || energy.thermal == .serious || energy.thermal == .critical
        let last = [snapshot?.fetchedAt, lastAttempt].compactMap { $0 }.max()
        guard WeatherPolicy.shouldFetch(lastFetch: last, now: Date(), constrained: constrained, userAsked: userAsked) else { return }
        inFlight = true
        defer { inFlight = false }
        lastAttempt = Date()

        status = .locating
        guard let place = await Self.approximateLocation() else {
            status = .failed("LYRA couldn't get your approximate location. Check Location access for LYRA in Settings.")
            return
        }
        status = .loading
        do {
            let url = try OpenMeteo.requestURL(latitude: place.latitude, longitude: place.longitude)
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.httpShouldHandleCookies = false
            let config = URLSessionConfiguration.ephemeral
            config.waitsForConnectivity = false
            config.allowsExpensiveNetworkAccess = true
            config.allowsConstrainedNetworkAccess = !constrained
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw OpenMeteo.Failure.malformed }
            let s = try OpenMeteo.decode(data, fetchedAt: Date())
            snapshot = s
            Task { await nameThePlace(s) }
            defaults.set(try JSONEncoder().encode(s), forKey: Self.cacheKey)
            status = .idle
        } catch is OpenMeteo.Failure {
            status = .failed("The weather service sent something LYRA couldn't read, so it isn't shown.")
        } catch {
            status = .failed("Couldn't reach the weather service. Check your connection and pull to refresh.")
        }
    }

    /// One location reading, then location services stop. Asks for When In Use access the first time.
    private static func approximateLocation() async -> CLLocationCoordinate2D? {
        #if os(iOS)
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        #else
        let manager = CLLocationManager()
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        defer { withExtendedLifetime(manager) {} }
        #endif
        return await withTaskGroup(of: CLLocationCoordinate2D?.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let l = update.location { return l.coordinate }
                        if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted { return nil }
                    }
                } catch {}
                return nil
            }
            group.addTask { try? await Task.sleep(for: .seconds(15)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
