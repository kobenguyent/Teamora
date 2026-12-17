import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import UserNotifications

public enum HardwarePermissionStatus: String, Sendable {
    case granted = "Allowed"
    case denied = "Denied"
    case notDetermined = "Not Requested"
    case unavailable = "Bundled App Only"
}

public struct PermissionDiagnostics: Equatable, Sendable {
    public var camera: HardwarePermissionStatus
    public var microphone: HardwarePermissionStatus
    public var screenRecording: HardwarePermissionStatus
    public var notifications: HardwarePermissionStatus

    public init(
        camera: HardwarePermissionStatus = .notDetermined,
        microphone: HardwarePermissionStatus = .notDetermined,
        screenRecording: HardwarePermissionStatus = .notDetermined,
        notifications: HardwarePermissionStatus = .notDetermined
    ) {
        self.camera = camera
        self.microphone = microphone
        self.screenRecording = screenRecording
        self.notifications = notifications
    }
}

public enum SystemPrivacyPane: String {
    case camera = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
    case microphone = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
    case screenRecording = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    case notifications = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
}

@MainActor
public final class PermissionService {
    public init() {}

    public func refreshDiagnostics() async -> PermissionDiagnostics {
        let camera = mapAVStatus(AVCaptureDevice.authorizationStatus(for: .video))
        let microphone = mapAVStatus(AVCaptureDevice.authorizationStatus(for: .audio))
        let screen: HardwarePermissionStatus = CGPreflightScreenCaptureAccess() ? .granted : .notDetermined

        let notifications: HardwarePermissionStatus
        if Bundle.main.bundleURL.pathExtension.lowercased() == "app" {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                notifications = .granted
            case .denied:
                notifications = .denied
            case .notDetermined:
                notifications = .notDetermined
            @unknown default:
                notifications = .notDetermined
            }
        } else {
            notifications = .unavailable
        }

        return PermissionDiagnostics(
            camera: camera,
            microphone: microphone,
            screenRecording: screen,
            notifications: notifications
        )
    }

    public func requestCamera() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    public func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    public func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public func openSystemSettings(_ pane: SystemPrivacyPane) {
        if let url = URL(string: pane.rawValue) {
            NSWorkspace.shared.open(url)
        }
    }

    private func mapAVStatus(_ status: AVAuthorizationStatus) -> HardwarePermissionStatus {
        switch status {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }
}
