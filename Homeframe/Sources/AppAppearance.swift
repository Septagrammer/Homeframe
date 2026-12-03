import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppAccent: String, CaseIterable, Identifiable {
    case orange
    case blue
    case green
    case purple
    case pink

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .orange: .orange
        case .blue: .blue
        case .green: .green
        case .purple: .purple
        case .pink: .pink
        }
    }
}
