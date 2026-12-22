import SwiftUI

enum BackgroundTheme: String, CaseIterable, Identifiable {
    case ivory
    case sage
    case mist
    case sand
    case lavender

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ivory: return "아이보리"
        case .sage: return "세이지"
        case .mist: return "미스트"
        case .sand: return "샌드"
        case .lavender: return "라벤더"
        }
    }

    var color: Color {
        switch self {
        case .ivory:
            return Color(red: 0.96, green: 0.94, blue: 0.90)
        case .sage:
            return Color(red: 0.89, green: 0.93, blue: 0.89)
        case .mist:
            return Color(red: 0.89, green: 0.92, blue: 0.95)
        case .sand:
            return Color(red: 0.94, green: 0.90, blue: 0.85)
        case .lavender:
            return Color(red: 0.92, green: 0.90, blue: 0.94)
        }
    }
}

@Observable
final class BackgroundThemeStore {
    private static let storageKey = "selectedBackgroundTheme"

    var selected: BackgroundTheme {
        didSet {
            UserDefaults.standard.set(selected.rawValue, forKey: Self.storageKey)
        }
    }

    init() {
        if let rawValue = UserDefaults.standard.string(forKey: Self.storageKey),
           let theme = BackgroundTheme(rawValue: rawValue) {
            selected = theme
        } else {
            selected = .ivory
        }
    }
}
