import Foundation

/// Reconnection delays: 30 s, then doubling, at most 10 minutes. Bounded, so a dead carrier or network never causes
/// a tight retry loop or steady battery drain.
public enum ReconnectBackoff {
    public static let first = 30, maximum = 600
    public static func delay(afterFailures n: Int) -> Int {
        guard n > 0 else { return 0 }
        return min(maximum, first << min(n - 1, 5))
    }
}

/// Loading saved data without losing it. Storage is passed in as closures, so the same logic serves the app's settings store
/// in the app and a dictionary in tests.
public enum SafeStore {
    public enum Load<T> { case missing, loaded(T), damaged }

    /// Damaged data (unreadable, or written by a newer LYRA) is copied to `key + ".unreadable"` the first time it is
    /// seen, and is never deleted here. The caller then uses its default.
    public static func load<T: Decodable>(_ type: T.Type, key: String,
                                          read: (String) -> Data?, write: (Data, String) -> Void) -> Load<T> {
        guard let data = read(key) else { return .missing }
        if let v = try? JSONDecoder().decode(T.self, from: data) { return .loaded(v) }
        let backup = key + ".unreadable"
        if read(backup) == nil { write(data, backup) }
        return .damaged
    }
}
