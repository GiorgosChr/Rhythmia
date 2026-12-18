import Foundation

/// String pitches as MIDI note numbers, lowest string first.
struct Tuning: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var strings: [Int]

    static let chromaticID = "chromatic"

    /// Index of the string closest in pitch to `frequency`.
    func nearestString(to frequency: Double, a4: Double) -> Int {
        strings.indices.min {
            abs(log2(frequency / Note.frequency(midi: strings[$0], a4: a4))) < abs(log2(frequency / Note.frequency(midi: strings[$1], a4: a4)))
        } ?? 0
    }

    static let sixString: [Tuning] = [
        Tuning(id: "6-standard", name: "Standard (E)", strings: [40, 45, 50, 55, 59, 64]),
        Tuning(id: "6-eb", name: "Half step down (E♭)", strings: [39, 44, 49, 54, 58, 63]),
        Tuning(id: "6-d", name: "Whole step down (D)", strings: [38, 43, 48, 53, 57, 62]),
        Tuning(id: "6-drop-d", name: "Drop D", strings: [38, 45, 50, 55, 59, 64]),
        Tuning(id: "6-drop-c#", name: "Drop C♯", strings: [37, 44, 49, 54, 58, 63]),
        Tuning(id: "6-drop-c", name: "Drop C", strings: [36, 43, 48, 53, 57, 62]),
        Tuning(id: "6-drop-b", name: "Drop B", strings: [35, 42, 47, 52, 56, 61]),
        Tuning(id: "6-open-g", name: "Open G", strings: [38, 43, 50, 55, 59, 62]),
        Tuning(id: "6-open-d", name: "Open D", strings: [38, 45, 50, 54, 57, 62]),
        Tuning(id: "6-open-e", name: "Open E", strings: [40, 47, 52, 56, 59, 64]),
        Tuning(id: "6-open-a", name: "Open A", strings: [40, 45, 52, 57, 61, 64]),
        Tuning(id: "6-open-c", name: "Open C", strings: [36, 43, 48, 55, 60, 64]),
        Tuning(id: "6-dadgad", name: "DADGAD", strings: [38, 45, 50, 55, 57, 62]),
    ]

    static let sevenString: [Tuning] = [
        Tuning(id: "7-standard", name: "Standard (B)", strings: [35, 40, 45, 50, 55, 59, 64]),
        Tuning(id: "7-bb", name: "Half step down (B♭)", strings: [34, 39, 44, 49, 54, 58, 63]),
        Tuning(id: "7-drop-a", name: "Drop A", strings: [33, 40, 45, 50, 55, 59, 64]),
        Tuning(id: "7-drop-g#", name: "Drop G♯", strings: [32, 39, 44, 49, 54, 58, 63]),
        Tuning(id: "7-drop-g", name: "Drop G", strings: [31, 38, 43, 48, 53, 57, 62]),
        Tuning(id: "7-open-g", name: "Open G (Russian)", strings: [38, 43, 47, 50, 55, 59, 62]),
    ]

    static let standard = sixString[0]
    static let presets = sixString + sevenString
}
