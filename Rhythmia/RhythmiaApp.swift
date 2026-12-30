import AppIntents
import CoreData
import SwiftData
import SwiftUI

@main
struct RhythmiaApp: App {
    @State private var metronome = MetronomeEngine.shared
    @State private var tuner = TunerEngine()
    @AppStorage("theme") private var theme = Theme.system

    init() {
        // Widgets, the Live Activity and Siri control the metronome through these.
        MetronomeControl.toggle = { MetronomeEngine.shared.toggle(.metronome) }
        MetronomeControl.stop = { MetronomeEngine.shared.stop() }
    }

    private static let container: ModelContainer = {
        #if DEBUG
        if ScreenshotMode.isOn { return ScreenshotMode.demoContainer() }
        #endif
        // Syncs through the iCloud container in the entitlements; local-only when the app has none.
        return try! ModelContainer(for: PracticeSession.self, configurations: ModelConfiguration(cloudKitDatabase: .automatic))
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(metronome)
                .environment(tuner)
                .themed(theme)
            #if os(macOS)
                .frame(minWidth: 860, minHeight: 640)
            #endif
        }
        .modelContainer(Self.container)
        #if os(macOS)
        .defaultSize(width: 1040, height: 760)
        .windowResizability(.contentMinSize)
        #endif
        #if os(macOS)
        Settings { SettingsView() }
        #endif
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case metronome, builder, tuner, stats
    var id: Self { self }

    var title: String {
        switch self {
        case .metronome: "Metronome"
        case .builder: "Rhythm builder"
        case .tuner: "Tuner"
        case .stats: "Stats"
        }
    }

    var symbol: String {
        switch self {
        case .metronome: "metronome"
        case .builder: "hexagon"
        case .tuner: "tuningfork"
        case .stats: "chart.bar.fill"
        }
    }

    @ViewBuilder var view: some View {
        switch self {
        case .metronome: MetronomeView()
        case .builder: BuilderView()
        case .tuner: TunerView()
        case .stats: StatsView()
        }
    }
}

struct RootView: View {
    @Environment(MetronomeEngine.self) private var metronome
    @Environment(\.modelContext) private var context
    @AppStorage("onboarded") private var onboarded = false
    private var showOnboarding: Binding<Bool> {
        #if DEBUG
        if ScreenshotMode.isOn { return .constant(false) }
        #endif
        return Binding { !onboarded } set: { if !$0 { onboarded = true } }
    }
    #if os(iOS)
    @AppStorage("theme") private var theme = Theme.system
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage("section") private var section = AppSection.metronome
    @State private var showSettings = false
    #else
    @State private var section: AppSection? = .metronome
    #endif

    var body: some View {
        navigation
            .modifier(BeatFeedback(engine: metronome))
            .sheet(isPresented: showOnboarding) { Onboarding() }
            .onOpenURL { url in  // shared rhythm links open in the rhythm builder
                guard let preset = PatternLink.preset(from: url) else { return }
                metronome.apply(preset, to: .builder)
                section = .builder
            }
            .onAppear {
                // Skip auto-logging while the manual timer runs, so time isn't counted twice.
                metronome.onFinish = { [context] run in
                    if UserDefaults.standard.double(forKey: "timerStart") == 0 { PracticeSession.log(run, in: context) }
                }
                PracticeSession.syncWidget(context)
                #if os(macOS)
                // Set the Dock icon explicitly: LaunchServices can keep showing a stale or generic icon for dev builds.
                if let icon = NSImage(named: "AppIcon") { NSApp.applicationIconImage = icon }
                #endif
            }
            // Sessions synced from another device: refresh the widget's copy.
            .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).receive(on: RunLoop.main)) { _ in
                PracticeSession.syncWidget(context)
            }
            .onReceive(NotificationCenter.default.publisher(for: Self.willTerminate)) { _ in
                metronome.stop()  // logs the running session
                try? context.save()
            }
        #if os(iOS)
            .onChange(of: metronome.isPlaying, initial: true) { updateIdleTimer() }
            .onChange(of: keepAwake) { updateIdleTimer() }
        #endif
    }

    #if os(iOS)
    private static let willTerminate = UIApplication.willTerminateNotification
    /// The macOS window background (light #ECECEC, dark #1E1E1E), so both platforms look the same.
    private static let windowBackground = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0x1E / 255, green: 0x1E / 255, blue: 0x1E / 255, alpha: 1)
        : UIColor(red: 0xEC / 255, green: 0xEC / 255, blue: 0xEC / 255, alpha: 1) })

    private var navigation: some View {
        // Native TabView with its bar hidden, so the tab bar can be a gliding PillPicker.
        TabView(selection: $section) {
            ForEach(AppSection.allCases) { s in
                NavigationStack {
                    s.view
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Self.windowBackground.ignoresSafeArea())
                        .navigationTitle(s.title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            Button("Settings", systemImage: "gearshape") { showSettings = true }
                        }
                }
                .toolbar(.hidden, for: .tabBar)
                .tag(s)
            }
        }
        .safeAreaInset(edge: .bottom) {
            PillPicker(selection: $section, options: AppSection.allCases) { s in
                VStack(spacing: 2) {
                    Image(systemName: s.symbol).font(.title3)
                    Text(s.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal)
            .padding(.bottom, 4)
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .navigationTitle("Settings")
                    .toolbar { Button("Done") { showSettings = false } }
            }
            .themed(theme)
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = keepAwake && metronome.isPlaying
    }
    #else
    private static let willTerminate = NSApplication.willTerminateNotification

    private var navigation: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { s in
                Label(s.title, systemImage: s.symbol)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } detail: {
            let s = section ?? .metronome
            s.view.navigationTitle(s.title)
        }
        #if DEBUG
        .task {
            guard ScreenshotMode.folder != nil else { return }
            let window = NSApp.windows.first { $0.isVisible }
            window?.setContentSize(CGSize(width: 1040, height: 760))
            // An inactive window grays out the accent color; activation can take a few tries.
            for _ in 0..<40 where !NSApp.isActive {
                NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .milliseconds(250))
            }
            for s in AppSection.allCases {
                section = s
                try? await Task.sleep(for: .seconds(2))  // tuner mic start, stats skeleton
                // Only capture once the window shows this tab, so a file never gets another tab's image.
                for _ in 0..<20 where window?.title != s.title { try? await Task.sleep(for: .milliseconds(250)) }
                ScreenshotMode.capture("mac-\(s.rawValue)")
            }
            NSApp.terminate(nil)
        }
        #endif
    }
    #endif
}

struct SettingsView: View {
    @AppStorage("theme") private var theme = Theme.system
    @AppStorage("visualOffsetMs") private var visualOffsetMs = 0.0
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("flash") private var flash = false

    var body: some View {
        Form {
            Section("Appearance") {
                PillPicker(selection: $theme, options: Theme.allCases) { Text($0.title) }
            }
            Section {
                LabeledContent("Visual offset", value: "\(Int(visualOffsetMs)) ms")
                Slider(value: Binding { visualOffsetMs } set: { visualOffsetMs = ($0 / 5).rounded() * 5 }, in: -150...150)
                #if os(iOS)
                Toggle("Keep screen awake while playing", isOn: $keepAwake)
                    .toggleStyle(SquashToggleStyle())
                Toggle("Haptic on every beat", isOn: $haptics)
                    .toggleStyle(SquashToggleStyle())
                #endif
                Toggle("Flash the screen on every beat", isOn: $flash)
                    .toggleStyle(SquashToggleStyle())
            } header: {
                Text("Metronome")
            } footer: {
                Text("Shifts the animation if the dots look early or late compared to the click, e.g. on Bluetooth headphones.")
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 440)
        .fixedSize()
        #endif
    }
}

/// "Start Rhythmia" in Siri, Spotlight and the Shortcuts app.
struct RhythmiaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ToggleMetronomeIntent(),
                    phrases: ["Start \(.applicationName)", "Stop \(.applicationName)", "Start the \(.applicationName) metronome"],
                    shortTitle: "Metronome", systemImageName: "metronome")
    }
}
