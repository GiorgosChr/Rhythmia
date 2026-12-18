import SwiftUI

/// Neon accents. Violet is the app's main color (also the AccentColor asset and the icon).
enum Palette {
    static let accent = Color(red: 0.72, green: 0.25, blue: 1.00)  // violet
    static let pink = Color(red: 1.00, green: 0.18, blue: 0.58)
    static let layers: [Color] = [
        accent,
        Color(red: 0.00, green: 0.92, blue: 1.00),  // cyan
        pink,
        Color(red: 0.30, green: 1.00, blue: 0.10),  // lime
    ]
    static let inTune = accent  // tuner band and in-tune state
    static let warning = Color(red: 1.00, green: 0.62, blue: 0.04)

    static func layer(_ index: Int) -> Color { layers[index % layers.count] }
}
