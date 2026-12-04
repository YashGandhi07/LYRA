import AVFoundation
import EventKit
import Foundation
import LYRAKit
import Speech
import UserNotifications

/// Reads permission state from the system. Reading never shows a prompt; this type never requests access.
struct SystemPermissions: PermissionReading {
    func state(of kind: PermissionKind) async -> PermissionState {
        switch kind {
        case .microphone:
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .granted
            case .denied: return .denied
            case .undetermined: return .notDetermined
            @unknown default: return .unavailable
            }
        case .speechRecognition:
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return .granted
            case .denied: return .denied
            case .restricted: return .restricted
            case .notDetermined: return .notDetermined
            @unknown default: return .unavailable
            }
        case .calendar: return Self.map(EKEventStore.authorizationStatus(for: .event))
        case .reminders: return Self.map(EKEventStore.authorizationStatus(for: .reminder))
        case .notifications:
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: return .granted
            case .denied: return .denied
            case .notDetermined: return .notDetermined
            @unknown default: return .unavailable
            }
        }
    }

    private static func map(_ s: EKAuthorizationStatus) -> PermissionState {
        switch s {
        case .fullAccess: .granted
        case .writeOnly, .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .unavailable
        }
    }
}
