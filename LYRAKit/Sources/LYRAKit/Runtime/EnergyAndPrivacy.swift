import Foundation

// MARK: - Live energy changes

/// Delivers energy-state changes while a request runs, so work can stop the moment the device gets hot.
public protocol EnergyWatching: Sendable {
    func changes() -> AsyncStream<EnergyState>
}

/// Real implementation: Apple's documented notifications for thermal state and Low Power Mode.
public struct SystemEnergyWatch: EnergyWatching {
    public init() {}
    public func changes() -> AsyncStream<EnergyState> {
        AsyncStream { continuation in
            let center = NotificationCenter.default
            let names: [Notification.Name] = [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange]
            let tokens = names.map { name in
                center.addObserver(forName: name, object: nil, queue: nil) { _ in continuation.yield(EnergyState.current()) }
            }
            let box = ObserverTokens(tokens)
            continuation.onTermination = { _ in box.remove() }
        }
    }
}

private final class ObserverTokens: @unchecked Sendable {
    // Written once in init, read once in remove(); NotificationCenter tokens are thread-safe to remove.
    private let tokens: [any NSObjectProtocol]
    init(_ t: [any NSObjectProtocol]) { tokens = t }
    func remove() { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
}

/// For tests and for contexts with no live monitoring: never reports a change.
public struct NoEnergyWatch: EnergyWatching {
    public init() {}
    public func changes() -> AsyncStream<EnergyState> { AsyncStream { _ in } }
}

// MARK: - Bounded AI use

/// A sliding-window cap on model calls, so no loop, retry or automation can call the model without limit.
public actor CallBudget {
    public let maxCalls: Int
    public let window: Duration
    private var stamps: [ContinuousClock.Instant] = []

    public init(maxCalls: Int = 20, per window: Duration = .seconds(60)) {
        self.maxCalls = maxCalls; self.window = window
    }

    /// Records a call if the budget allows it.
    public func take() -> Bool {
        let now = ContinuousClock.now
        stamps.removeAll { now - $0 > window }
        guard stamps.count < maxCalls else { return false }
        stamps.append(now)
        return true
    }

    public var used: Int {
        let now = ContinuousClock.now
        return stamps.filter { now - $0 <= window }.count
    }
}

// MARK: - Temporary memory

/// Short-lived, in-memory storage (conversation turns, briefing context). Never written to disk.
/// Items expire after `ttl`; at most `capacity` are kept (oldest dropped first); `clear()` wipes everything.
public actor EphemeralStore<Value: Sendable> {
    public let ttl: Duration
    public let capacity: Int
    private var items: [(at: ContinuousClock.Instant, value: Value)] = []
    private let now: @Sendable () -> ContinuousClock.Instant

    public init(ttl: Duration, capacity: Int, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        precondition(capacity > 0)
        self.ttl = ttl; self.capacity = capacity; self.now = now
    }

    public func append(_ v: Value) {
        purge()
        items.append((now(), v))
        if items.count > capacity { items.removeFirst(items.count - capacity) }
    }

    /// Live (unexpired) values, oldest first.
    public func values() -> [Value] { purge(); return items.map(\.value) }
    public var count: Int { purge(); return items.count }
    public func clear() { items.removeAll() }

    private func purge() {
        let t = now()
        items.removeAll { t - $0.at > ttl }
    }
}

// MARK: - Privacy

public enum Privacy {
    /// Removes the user's request text from any diagnostic string before it is kept or shown.
    public static func redact(_ diagnostic: String, removing secrets: [String]) -> String {
        var out = diagnostic
        for s in secrets where s.count >= 3 { out = out.replacingOccurrences(of: s, with: "<redacted>") }
        return out
    }
}
