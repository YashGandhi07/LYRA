import Foundation

// Module 6: permission management. LYRAKit only REPORTS permission state through an injected reader;
// asking for a permission is always a deliberate user action in the app (never automatic, never at launch).

public enum PermissionKind: String, Sendable, CaseIterable {
    case microphone, speechRecognition, calendar, reminders, notifications
    public var purpose: String {
        switch self {
        case .microphone: "to hear you while you hold the talk button"
        case .speechRecognition: "to turn your voice into text on this device"
        case .calendar: "to read today's events for your schedule and briefings"
        case .reminders: "to read your reminders for briefings and planning"
        case .notifications: "to alert you about important job messages and briefings"
        }
    }
}

public enum PermissionState: String, Sendable { case notDetermined, granted, denied, restricted, unavailable }

public protocol PermissionReading: Sendable {
    func state(of kind: PermissionKind) async -> PermissionState
}

/// Used until the owner grants permissions, and in every test: nothing is granted.
public struct NothingGranted: PermissionReading {
    public init() {}
    public func state(of kind: PermissionKind) async -> PermissionState { .notDetermined }
}

public struct FixedPermissions: PermissionReading {
    public var states: [PermissionKind: PermissionState]
    public init(_ states: [PermissionKind: PermissionState]) { self.states = states }
    public func state(of kind: PermissionKind) async -> PermissionState { states[kind] ?? .notDetermined }
}

/// Decides whether a feature uses real data or the simulated fallback, and what to tell the user.
public enum DataSource: Equatable, Sendable {
    case real
    case simulated(reason: String)

    public static func choose(_ kind: PermissionKind, using reader: any PermissionReading) async -> DataSource {
        switch await reader.state(of: kind) {
        case .granted: .real
        case .notDetermined: .simulated(reason: "LYRA hasn't been given access \(kind.purpose) yet, so this uses sample data.")
        case .denied: .simulated(reason: "Access was turned off. You can allow it in Settings \(kind.purpose). Using sample data.")
        case .restricted: .simulated(reason: "Access is restricted on this device. Using sample data.")
        case .unavailable: .simulated(reason: "This isn't available on this device. Using sample data.")
        }
    }
}
