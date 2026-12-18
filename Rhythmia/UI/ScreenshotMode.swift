#if DEBUG
import SwiftData
import SwiftUI

/// Debug-only: launch with `-screenshots` to use sample stats in memory (the real log is untouched).
/// On macOS, `-screenshots <folder>` also saves a picture of each tab there and quits.
enum ScreenshotMode {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-screenshots")

    static var folder: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screenshots"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1], isDirectory: true)
    }

    /// Two weeks of practice with a 9-day streak, plus a few recording sessions.
    static func demoContainer() -> ModelContainer {
        let container = try! ModelContainer(for: PracticeSession.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let today = Calendar.current.startOfDay(for: .now)
        let practice = [35, 50, 20, 45, 60, 30, 40, 55, 25, 0, 30, 0, 45, 20]  // minutes, today first
        let recording = [15, 0, 30, 0, 0, 20, 0, 45, 0, 0, 0, 0, 25, 0]
        for day in 0..<14 {
            let start = Calendar.current.date(byAdding: .day, value: -day, to: today)!.addingTimeInterval(18 * 3600)
            if practice[day] > 0 {
                context.insert(PracticeSession(start: start, duration: Double(practice[day] * 60), bpm: 100, rhythms: "4", kind: .practice))
            }
            if recording[day] > 0 {
                context.insert(PracticeSession(start: start.addingTimeInterval(3600), duration: Double(recording[day] * 60), bpm: 0, rhythms: "", kind: .recording))
            }
        }
        try! context.save()
        return container
    }

    #if os(macOS)
    /// Captures the app's own window (title bar included).
    @MainActor static func capture(_ name: String) {
        guard let folder, let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution])
        else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }
    #endif
}
#endif
