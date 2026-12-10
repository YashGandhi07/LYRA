import Foundation
import Synchronization

// MARK: - Limits

/// Every bound LYRA enforces, in one place. Values are recorded in docs/DEVELOPMENT_LOG.md (Phase 1B).
public struct PipelineLimits: Sendable, Equatable {
    /// Maximum request length in characters (grapheme clusters), checked before any model call.
    public var maxCharacters: Int
    /// Maximum request size in UTF-8 bytes. Stops a few "characters" built from thousands of
    /// combining marks from slipping past the character limit.
    public var maxUTF8Bytes: Int
    /// Hard bound on one model call. On timeout the call is cancelled and nothing happens.
    public var generationTimeout: Duration
    /// How long a state-changing action waits for the user's answer. Timing out cancels the action.
    public var confirmationTimeout: Duration

    public init(maxCharacters: Int, maxUTF8Bytes: Int, generationTimeout: Duration, confirmationTimeout: Duration) {
        self.maxCharacters = maxCharacters; self.maxUTF8Bytes = maxUTF8Bytes
        self.generationTimeout = generationTimeout; self.confirmationTimeout = confirmationTimeout
    }

    public static let standard = PipelineLimits(maxCharacters: 500, maxUTF8Bytes: 2_000,
                                                generationTimeout: .seconds(15), confirmationTimeout: .seconds(30))
    /// Low Power Mode: shorter requests and a shorter generation bound (less work per request).
    public static let lowPower = PipelineLimits(maxCharacters: 200, maxUTF8Bytes: 800,
                                                generationTimeout: .seconds(8), confirmationTimeout: .seconds(30))
}

// MARK: - Energy

/// Device conditions that decide whether AI work may run. Read from supported public API only:
/// `ProcessInfo.thermalState` and `ProcessInfo.isLowPowerModeEnabled`.
public struct EnergyState: Sendable, Equatable {
    public enum Thermal: String, Sendable { case nominal, fair, serious, critical }
    public var thermal: Thermal
    public var lowPowerMode: Bool
    public init(thermal: Thermal, lowPowerMode: Bool) { self.thermal = thermal; self.lowPowerMode = lowPowerMode }

    public static func current() -> EnergyState {
        let info = ProcessInfo.processInfo
        let thermal: Thermal = switch info.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .critical   // unknown future state: be conservative
        }
        return EnergyState(thermal: thermal, lowPowerMode: info.isLowPowerModeEnabled)
    }
}

public enum EnergyPolicy {
    public enum Decision: Sendable, Equatable {
        case proceed(PipelineLimits)
        case refuse(EnergyState.Thermal)
    }
    /// - serious or critical thermal state: refuse (every LYRA request is optional work; the user can retry).
    /// - Low Power Mode: proceed with `PipelineLimits.lowPower`.
    /// - otherwise: proceed with the standard limits.
    public static func decide(_ s: EnergyState, standard: PipelineLimits) -> Decision {
        switch s.thermal {
        case .serious, .critical: return .refuse(s.thermal)
        case .nominal, .fair: return .proceed(s.lowPowerMode ? .lowPower : standard)
        }
    }
}

// MARK: - One request at a time

/// Allows one request in flight. A second request is rejected (`E_BUSY`) with a message, never queued
/// silently or dropped silently. The gate stays held until the model call itself has ended, even if
/// the user already got a timeout answer, so two model calls can never overlap.
public actor RequestGate {
    private var holds = 0
    public init() {}
    public var isBusy: Bool { holds > 0 }
    func tryAcquire() -> Bool {
        guard holds == 0 else { return false }
        holds = 1
        return true
    }
    func retain() { holds += 1 }
    func release() { holds = max(0, holds - 1) }
}

// MARK: - Timeout and cancellation

public enum RaceResult<T: Sendable>: Sendable {
    case value(T), timedOut, cancelled, failed(any Error)
}

private final class RaceBox<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<RaceResult<T>, Never>?
        var tasks: [Task<Void, Never>] = []
        var finished = false
    }
    /// One lock for everything: checking "finished" and recording a task must be a single step, or a task
    /// added while `finish` runs is never cancelled (it then keeps running and holding resources).
    private let state = Mutex(State())

    func set(_ c: CheckedContinuation<RaceResult<T>, Never>) { state.withLock { $0.continuation = c } }

    func add(_ t: Task<Void, Never>) {
        let finished = state.withLock { s -> Bool in
            if !s.finished { s.tasks.append(t) }
            return s.finished
        }
        if finished { t.cancel() }
    }

    /// The first result wins; later ones are ignored. The losers are cancelled.
    func finish(_ r: RaceResult<T>) {
        let (c, losers) = state.withLock { s -> (CheckedContinuation<RaceResult<T>, Never>?, [Task<Void, Never>]) in
            guard let c = s.continuation, !s.finished else { return (nil, []) }
            s.finished = true; s.continuation = nil
            defer { s.tasks = [] }
            return (c, s.tasks)
        }
        guard let c else { return }
        c.resume(returning: r)
        for t in losers { t.cancel() }
    }
}

/// Runs `operation` with a hard time bound. Returns promptly on timeout or cancellation of the caller,
/// even if the operation ignores cancellation (it is cancelled, and its late result is discarded).
/// The operation is always started, already cancelled if need be, so its own cleanup always runs
/// (the pipeline relies on this to release the one-at-a-time gate).
public func runWithTimeout<T: Sendable>(_ timeout: Duration,
                                        _ operation: @escaping @Sendable () async throws -> T) async -> RaceResult<T> {
    let box = RaceBox<T>()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { c in
            box.set(c)
            defer { if Task.isCancelled { box.finish(.cancelled) } }   // a cancellation that came before set(c)
            box.add(Task {
                do { box.finish(.value(try await operation())) }
                catch is CancellationError { box.finish(.cancelled) }
                catch { box.finish(.failed(error)) }
            })
            box.add(Task {
                try? await Task.sleep(for: timeout)
                box.finish(.timedOut)
            })
        }
    } onCancel: {
        box.finish(.cancelled)
    }
}

// MARK: - Real model calls are impossible in tests

/// The test suite must never reach the On-Device model. `OnDeviceGenerator` asks this guard first;
/// in a test process it stops the process (the whole suite fails) before any model API is touched.
public enum RealModelGuard {
    public static var isTestProcess: Bool {
        let env = ProcessInfo.processInfo.environment
        let name = ProcessInfo.processInfo.processName.lowercased()
        return env["LYRA_BLOCK_REAL_MODEL"] == "1"
            || env["XCTestConfigurationFilePath"] != nil
            || env["XCTestBundlePath"] != nil
            || env["XCTestSessionIdentifier"] != nil
            || name.contains("xctest")
            || name.contains("swiftpm-testing-helper")
            || name.hasSuffix("packagetests")
            || NSClassFromString("XCTestCase") != nil
    }

    static func checkRealCallAllowed() {
        if isTestProcess {
            fatalError("LYRA: a real On-Device model call was attempted inside the test suite. Tests must inject a scripted generator.")
        }
    }
}
