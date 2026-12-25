import AVKit
import SwiftUI

/// A saved rhythm: the metronome's rhythms or a builder pattern, with its tempo.
struct Preset: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var bpm: Double
    var layers: [Layer]
    var subdivision = 1
    var info: String?  // library entries explain themselves

    static func == (a: Preset, b: Preset) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum PresetKind: String { case metronome, builder }

extension MetronomeEngine {
    func capture(_ kind: PresetKind, name: String) -> Preset {
        let layers = kind == .builder ? layers : (polyrhythm ? rhythms : [rhythms[0]])
        return Preset(name: name, bpm: bpm, layers: layers, subdivision: subdivision)
    }

    func apply(_ preset: Preset, to kind: PresetKind) {
        bpm = preset.bpm
        subdivision = preset.subdivision
        switch kind {
        case .builder:
            layers = Array(preset.layers.prefix(Self.maxLayers))
        case .metronome:
            for (i, layer) in preset.layers.prefix(2).enumerated() {
                var l = layer
                if l.steps > 12 { l.steps = 12 }
                rhythms[i] = l
            }
            polyrhythm = preset.layers.count > 1
        }
    }
}

/// Built-in patterns, each with a one-line explanation. They load into the rhythm builder.
enum Library {
    private static func mask(_ steps: [Int]) -> UInt32 { steps.reduce(0) { $0 | 1 << UInt32($1) } }
    private static func pulse(_ n: Int, _ sound: ClickSound = .hihat) -> Layer { Layer(steps: n, sound: sound) }
    private static func layer(_ n: Int, _ sound: ClickSound, on: [Int], accents: [Int] = [0]) -> Layer {
        Layer(steps: n, sound: sound, active: mask(on), accents: mask(accents))
    }

    static let all: [Preset] = [
        Preset(name: "3 against 2", bpm: 90, layers: [pulse(3, .wood), pulse(2, .bell)],
               info: "The hemiola: three even beats over two. Say \"nice cup of tea\" to feel it."),
        Preset(name: "4 against 3", bpm: 80, layers: [pulse(4, .wood), pulse(3, .clave)],
               info: "Four over three: \"pass the god-damn butter\"."),
        Preset(name: "5 against 4", bpm: 72, layers: [pulse(4, .wood), pulse(5, .rim)],
               info: "Five evenly spaced hits across a bar of four."),
        Preset(name: "7 against 4", bpm: 60, layers: [pulse(4, .kick), pulse(7, .clave)],
               info: "Seven over four: a slow, rolling tension that resolves on beat 1."),
        Preset(name: "Son clave 3-2", bpm: 100, layers: [pulse(4), layer(16, .clave, on: [0, 3, 6, 10, 12])],
               info: "The backbone of salsa and son: three hits, then two."),
        Preset(name: "Rumba clave 3-2", bpm: 100, layers: [pulse(4), layer(16, .clave, on: [0, 3, 7, 10, 12])],
               info: "Like son clave, with the third hit pushed late."),
        Preset(name: "Bossa nova", bpm: 120, layers: [pulse(4, .kick), layer(16, .rim, on: [0, 3, 6, 10, 13])],
               info: "The bossa clave: a son clave with its last hit moved later."),
        Preset(name: "Tresillo", bpm: 100, layers: [pulse(4, .kick), layer(8, .cowbell, on: [0, 3, 6])],
               info: "3 + 3 + 2: the cell behind reggaeton, Charleston and much of pop."),
        Preset(name: "6/8 bell", bpm: 80, layers: [pulse(4, .kick), layer(12, .cowbell, on: [0, 2, 4, 5, 7, 9, 11])],
               info: "The West African standard pattern over a four-beat pulse."),
        Preset(name: "Shuffle", bpm: 96, layers: [pulse(4, .kick), layer(12, .hihat, on: [0, 2, 3, 5, 6, 8, 9, 11])],
               info: "Triplets with the middle note left out: the swing and blues feel."),
        Preset(name: "Waltz", bpm: 150, layers: [layer(3, .wood, on: [0, 1, 2])],
               info: "ONE two three: a strong first beat in a bar of three."),
        Preset(name: "5/4 as 3 + 2", bpm: 170, layers: [layer(5, .wood, on: [0, 1, 2, 3, 4], accents: [0, 3])],
               info: "Five beats grouped three and two, accents on 1 and 4."),
        Preset(name: "7/8 as 2 + 2 + 3", bpm: 210, layers: [layer(7, .clave, on: Array(0..<7), accents: [0, 2, 4])],
               info: "Seven grouped short-short-long, as in Balkan music."),
    ]
}

/// Share link: rhythmia://pattern?bpm=120&sub=1&l=steps.active.accents.sound,…
enum PatternLink {
    static func url(_ preset: Preset) -> URL {
        var c = URLComponents()
        c.scheme = "rhythmia"
        c.host = "pattern"
        c.queryItems = [
            URLQueryItem(name: "bpm", value: String(Int(preset.bpm))),
            URLQueryItem(name: "sub", value: String(preset.subdivision)),
            URLQueryItem(name: "l", value: preset.layers.map { "\($0.steps).\($0.active).\($0.accents).\($0.sound.rawValue)" }.joined(separator: ",")),
        ]
        return c.url!
    }

    /// nil for anything that isn't a well-formed pattern link.
    static func preset(from url: URL) -> Preset? {
        guard url.scheme == "rhythmia", url.host == "pattern",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let layers: [Layer] = (value("l") ?? "").split(separator: ",").prefix(MetronomeEngine.maxLayers).compactMap { part in
            let f = part.split(separator: ".").compactMap { UInt32($0) }
            guard f.count == 4, (1...UInt32(Layer.maxSteps)).contains(f[0]), let sound = ClickSound(rawValue: Int(f[3])) else { return nil }
            let all = Layer.all(Int(f[0]))
            return Layer(steps: Int(f[0]), sound: sound, active: f[1] & all, accents: f[2] & all)
        }
        guard !layers.isEmpty else { return nil }
        let bpm = min(240, max(30, Double(value("bpm") ?? "") ?? 100))
        let sub = min(4, max(1, Int(value("sub") ?? "") ?? 1))
        return Preset(name: "Shared rhythm", bpm: bpm, layers: layers, subdivision: sub)
    }
}

/// Saved presets of one kind, in setlist order, persisted as JSON in UserDefaults.
struct PresetStore: DynamicProperty {
    @AppStorage private var data: Data
    @AppStorage private var currentID: String

    init(_ kind: PresetKind) {
        _data = AppStorage(wrappedValue: Data(), "presets.\(kind.rawValue)")
        _currentID = AppStorage(wrappedValue: "", "presets.\(kind.rawValue).current")
    }

    var list: [Preset] {
        get { (try? JSONDecoder().decode([Preset].self, from: data)) ?? [] }
        nonmutating set { data = (try? JSONEncoder().encode(newValue)) ?? data }
    }
    var current: Preset? {
        get { list.first { $0.id.uuidString == currentID } }
        nonmutating set { currentID = newValue?.id.uuidString ?? "" }
    }
}

/// Saved presets (a setlist you can reorder) plus, in the builder, the library.
struct PresetsSheet: View {
    let kind: PresetKind
    let engine: MetronomeEngine
    private var store: PresetStore
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    init(kind: PresetKind, engine: MetronomeEngine) {
        self.kind = kind
        self.engine = engine
        store = PresetStore(kind)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Name", text: $name, prompt: Text("Song or exercise name"))
                            .onSubmit(save)
                        Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Save the current \(kind == .builder ? "pattern" : "rhythm")")
                }
                Section {
                    if store.list.isEmpty {
                        Text("Nothing saved yet. Saved presets form a setlist you can step through while playing.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.list) { preset in
                        row(preset, detail: "\(Int(preset.bpm)) BPM · " + preset.layers.map { "\($0.steps)" }.joined(separator: ":"))
                    }
                    .onMove { store.list.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { store.list.remove(atOffsets: $0) }
                } header: {
                    Text("Setlist")
                }
                if kind == .builder {
                    Section("Library") {
                        ForEach(Library.all) { preset in row(preset, detail: preset.info ?? "") }
                    }
                }
            }
            .navigationTitle("Presets")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                #endif
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func row(_ preset: Preset, detail: String) -> some View {
        Button {
            engine.apply(preset, to: kind)
            store.current = store.list.contains(preset) ? preset : nil
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(preset.name).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let preset = engine.capture(kind, name: trimmed)
        store.list.append(preset)
        store.current = preset
        name = ""
    }
}

/// Presets button, share link and, once a setlist preset is loaded, previous/next to step through it live.
struct PresetBar: View {
    let kind: PresetKind
    let engine: MetronomeEngine
    private var store: PresetStore
    @State private var showing = false
    @State private var rendering = false
    @State private var video: URL?
    @State private var naming = false
    @State private var name = ""

    init(kind: PresetKind, engine: MetronomeEngine) {
        self.kind = kind
        self.engine = engine
        store = PresetStore(kind)
    }

    var body: some View {
        let list = store.list, current = store.current
        let index = current.flatMap { c in list.firstIndex(of: c) }
        HStack(spacing: 10) {
            Button("Save", systemImage: "bookmark") {
                name = engine.capture(kind, name: "").layers.map { "\($0.steps)" }.joined(separator: ":") + " at \(Int(engine.bpm)) BPM"
                naming = true
            }
            .keyboardShortcut("s", modifiers: .command)
            .help("Save the current rhythm as a preset (⌘S)")
            Button("Presets", systemImage: "list.bullet.rectangle") { showing = true }
            if let index {
                Button("Previous", systemImage: "chevron.left") { step(list, to: index - 1) }
                    .labelStyle(.iconOnly).disabled(index == 0)
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Text(list[index].name).font(.callout.weight(.semibold)).lineLimit(1)
                Button("Next", systemImage: "chevron.right") { step(list, to: index + 1) }
                    .labelStyle(.iconOnly).disabled(index == list.count - 1)
                    .keyboardShortcut(.rightArrow, modifiers: .command)
            }
            Menu {
                ShareLink(item: PatternLink.url(engine.capture(kind, name: "Rhythm")),
                          subject: Text("A rhythm from Rhythmia"),
                          message: Text("Open this in Rhythmia:")) {
                    Label("Share link", systemImage: "link")
                }
                Button("Share video…", systemImage: "film", action: makeVideo)
            } label: {
                if rendering { ProgressView().controlSize(.small) } else { Label("Share", systemImage: "square.and.arrow.up") }
            }
            .fixedSize()
            .disabled(rendering)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .sheet(isPresented: $showing) { PresetsSheet(kind: kind, engine: engine) }
        .sheet(item: $video) { url in VideoSheet(url: url) }
        .alert("Save preset", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { save() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the tempo, rhythm, accents and subdivision. Saved presets form your setlist.")
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let preset = engine.capture(kind, name: trimmed.isEmpty ? "Untitled" : trimmed)
        store.list.append(preset)
        store.current = preset
    }

    private func makeVideo() {
        let preset = engine.capture(kind, name: "")
        rendering = true
        Task {
            video = try? await VideoExport.make(layers: preset.layers, bpm: preset.bpm, subdivision: preset.subdivision,
                                                accents: engine.accents, concentric: kind == .builder,
                                                polymeter: engine.polymeter)
            rendering = false
        }
    }

    private func step(_ list: [Preset], to i: Int) {
        guard list.indices.contains(i) else { return }
        engine.apply(list[i], to: kind)
        store.current = list[i]
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

/// Preview of the exported video, with share and save.
private struct VideoSheet: View {
    let url: URL
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VideoPlayerView(url: url).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 16))
                HStack {
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button("Save…", systemImage: "square.and.arrow.down") { saving = true }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("Video")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileMover(isPresented: $saving, file: url) { _ in }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}

/// AVKit's player, looping.
private struct VideoPlayerView: View {
    let url: URL
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                let queue = AVQueuePlayer()
                looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
                player = queue
                queue.play()
            }
            .onDisappear { player?.pause() }
    }
}
