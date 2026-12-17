import SwiftUI
import TeamoraCore

public extension WorkspaceAccent {
    var color: Color {
        switch self {
        case .indigo: return Color(red: 0.357, green: 0.373, blue: 0.780)
        case .violet: return Color(red: 0.486, green: 0.227, blue: 0.929)
        case .blue: return Color(red: 0.145, green: 0.388, blue: 0.922)
        case .teal: return Color(red: 0.051, green: 0.580, blue: 0.533)
        case .emerald: return Color(red: 0.020, green: 0.588, blue: 0.412)
        case .amber: return Color(red: 0.851, green: 0.467, blue: 0.024)
        case .rose: return Color(red: 0.882, green: 0.114, blue: 0.282)
        }
    }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [color, color.opacity(0.75)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

public enum TeamoraTheme {
    public static let brandPrimary = Color(red: 0.357, green: 0.373, blue: 0.780)
    public static let brandSecondary = Color(red: 0.486, green: 0.227, blue: 0.929)
    public static let callActive = Color(red: 0.133, green: 0.773, blue: 0.369)
    public static let callDanger = Color(red: 0.937, green: 0.267, blue: 0.267)

    public static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [brandPrimary, brandSecondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
