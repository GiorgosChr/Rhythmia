import SwiftUI

struct TunerView: View {
    @Environment(TunerEngine.self) private var tuner
    @Environment(MetronomeEngine.self) private var metronome
    @Environment(\.openURL) private var openURL
    @AppStorage("a4") private var a4 = 440.0
    @AppStorage("tuneTolerance") private var tolerance = 5.0
    @AppStorage("tuningID") private var tuningID = Tuning.standard.id
    @AppStorage("customTunings") private var customData = Data()
    @AppStorage("tunerStrobe") private var strobe = false
    @State private var lockedString: Int?
    @State private var editing: Tuning?
    @State private var tone = ToneGenerator()

    private var customTunings: [Tuning] { (try? JSONDecoder().decode([Tuning].self, from: customData)) ?? [] }
    /// nil = chromatic.
    private var tuning: Tuning? {
        #if DEBUG
        if ScreenshotMode.isOn { return .standard }  // README shots: standard tuning, whatever is saved
        #endif
        return (Tuning.presets + customTunings).first { $0.id == tuningID }
    }

    var body: some View {
        Group {
            switch tuner.status {
            case .denied:
                ContentUnavailableView {
                    Label("Microphone access needed", systemImage: "mic.slash")
                } description: {
                    Text("Allow Rhythmia to use the microphone to tune your instrument.")
                } actions: {
                    Button("Open Settings") { openURL(Self.privacySettings) }
                }
            case .unavailable:
                ContentUnavailableView("No microphone available", systemImage: "mic.slash")
            default:
                ScrollView { tunerBody }
            }
        }
        .onAppear {
            metronome.stop()  // the mic would hear the clicks
            Task { await tuner.start() }
        }
        .onDisappear { tuner.stop(); tone.stop() }
        .onChange(of: tuningID) { lockedString = nil }
        .sheet(item: $editing) { t in
            TuningEditor(tuning: t, isNew: !customTunings.contains { $0.id == t.id }, onSave: save, onDelete: { delete(t) })
        }
    }

    private var tunerBody: some View {
        let tuning = tuning
        let target = tuner.frequency.flatMap { f in tuning.map { lockedString ?? $0.nearestString(to: f, a4: a4) } }
        let note: Note? = tuner.frequency.map { f in
            if let tuning, let target { Note(frequency: f, target: tuning.strings[target], a4: a4) } else { Note(frequency: f, a4: a4) }
        }
        let inTune = note.map { abs($0.cents) <= tolerance } ?? false

        return VStack(spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { tuningMenu; inputMenu }
                VStack(spacing: 10) { tuningMenu; inputMenu }
            }

            VStack(spacing: 12) {
                Group {
                    if strobe {
                        StrobeView(cents: note?.cents, inTune: inTune).frame(height: 120)
                    } else {
                        CentsGauge(cents: note?.cents, tolerance: tolerance).aspectRatio(2, contentMode: .fit)
                    }
                }
                .frame(maxWidth: 340)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.25), value: strobe)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(note?.name ?? "–").font(.system(size: 88, weight: .bold, design: .rounded))
                    Text(note.map { "\($0.octave)" } ?? " ").font(.title.bold()).foregroundStyle(.secondary)
                }
                .foregroundStyle(inTune ? Palette.inTune : .primary)
                .shadow(color: inTune ? Palette.inTune.opacity(0.8) : .clear, radius: 12)
                .animation(.easeOut(duration: 0.2), value: inTune)
                Text(note.map { inTune ? "In tune" : String(format: "%+.0f cents", $0.cents) } ?? "Play a note")
                    .font(.title3)
                    .monospacedDigit()
                    .foregroundStyle(note == nil ? .secondary : inTune ? Palette.inTune : .primary)
                Text(tuner.frequency.map { String(format: "%.1f Hz", $0) } ?? " ")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .skeleton(tuner.status != .running)

            if let tuning { strings(tuning, target: target, inTune: inTune) }

            HStack(spacing: 16) {
                PillPicker(selection: $strobe, options: [false, true]) { Text($0 ? "Strobe" : "Needle") }
                    .frame(width: 180)
                referenceButton(tuning)
            }

            // Side by side when there's room, stacked on narrow phones.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) { a4Stepper; tolerancePicker }
                VStack(spacing: 12) { a4Stepper; tolerancePicker }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
    }

    /// Plays the locked string (or A4 in chromatic mode) so you can tune by ear. The tuner pauses
    /// meanwhile, because the mic would hear the tone.
    private func referenceButton(_ tuning: Tuning?) -> some View {
        let midi = tuning.map { $0.strings[lockedString ?? 0] } ?? 69
        let playing = tone.frequency != nil
        return Button(playing ? "Stop tone" : "Play \(Note.label(midi: midi))", systemImage: playing ? "speaker.slash.fill" : "speaker.wave.2.fill") {
            if playing {
                tone.stop()
                Task { await tuner.start() }
            } else {
                tuner.stop()
                tone.play(Note.frequency(midi: midi, a4: a4))
            }
        }
        .buttonStyle(.bordered)
        .help(tuning == nil ? "Play A4" : "Play the locked string (lock one by tapping it), or the lowest string")
    }

    private var a4Stepper: some View {
        Stepper("A4 = \(Int(a4)) Hz", value: $a4, in: 415...466).fixedSize()
    }

    private var tolerancePicker: some View {
        PillPicker(selection: $tolerance, options: [2.0, 5.0, 10.0]) { Text("±\(Int($0))¢") }
            .frame(width: 210)
            .help("How close counts as in tune")
    }

    private var tuningMenu: some View {
        Menu {
            Picker("Tuning", selection: $tuningID) {
                Text("Chromatic").tag(Tuning.chromaticID)
                Section("6-string") { ForEach(Tuning.sixString) { Text($0.name).tag($0.id) } }
                Section("7-string") { ForEach(Tuning.sevenString) { Text($0.name).tag($0.id) } }
                if !customTunings.isEmpty {
                    Section("Custom") { ForEach(customTunings) { Text($0.name).tag($0.id) } }
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("New custom tuning…", systemImage: "plus") {
                editing = Tuning(id: UUID().uuidString, name: "My tuning", strings: tuning?.strings ?? Tuning.standard.strings)
            }
            if let tuning, customTunings.contains(tuning) {
                Button("Edit \(tuning.name)…", systemImage: "pencil") { editing = tuning }
            }
        } label: {
            Label(tuning?.name ?? "Chromatic", systemImage: "guitars")
        }
        .fixedSize()
    }

    private var inputMenu: some View {
        @Bindable var tuner = tuner
        let name = tuner.inputs.first { $0.id == tuner.selectedInputID }?.name ?? "Default input"
        return Menu {
            Picker("Input", selection: $tuner.selectedInputID) {
                Text("System default").tag(String?.none)
                ForEach(tuner.inputs) { Text($0.name).tag(Optional($0.id)) }
            }
            .pickerStyle(.inline)
        } label: {
            Label(name, systemImage: "mic")
        }
        .fixedSize()
        .help("Microphone or audio interface the tuner listens to")
    }

    private func strings(_ tuning: Tuning, target: Int?, inTune: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ForEach(tuning.strings.indices, id: \.self) { i in
                    let isTarget = i == target
                    Button { lockedString = lockedString == i ? nil : i } label: {
                        Text(Note.label(midi: tuning.strings[i]))
                            .font(.callout.bold())
                            .frame(minWidth: 42, minHeight: 34)
                            .background(
                                isTarget ? (inTune ? Palette.inTune : Palette.warning).opacity(0.3) : Color.secondary.opacity(0.12),
                                in: Capsule()
                            )
                            .overlay(Capsule().stroke(lockedString == i ? Color.accentColor : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(lockedString == nil ? "Detects the string automatically. Tap one to lock it." : "Locked. Tap it again for automatic.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func save(_ t: Tuning) {
        var list = customTunings
        if let i = list.firstIndex(where: { $0.id == t.id }) { list[i] = t } else { list.append(t) }
        customData = (try? JSONEncoder().encode(list)) ?? customData
        tuningID = t.id
    }

    private func delete(_ t: Tuning) {
        customData = (try? JSONEncoder().encode(customTunings.filter { $0.id != t.id })) ?? customData
        tuningID = Tuning.standard.id
    }

    #if os(iOS)
    private static let privacySettings = URL(string: UIApplication.openSettingsURLString)!
    #else
    private static let privacySettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
    #endif
}

private struct TuningEditor: View {
    @State var tuning: Tuning
    let isNew: Bool
    let onSave: (Tuning) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $tuning.name)
                Section("Strings, lowest first") {
                    ForEach(tuning.strings.indices, id: \.self) { i in
                        // Bounds-checked binding: a removed row can still be read once while SwiftUI diffs.
                        let midi = Binding(
                            get: { tuning.strings.indices.contains(i) ? tuning.strings[i] : 40 },
                            set: { if tuning.strings.indices.contains(i) { tuning.strings[i] = $0 } }
                        )
                        Stepper(value: midi, in: 24...84) {
                            LabeledContent("String \(tuning.strings.count - i)", value: Note.label(midi: midi.wrappedValue))
                        }
                    }
                    HStack {
                        Button("Add string", systemImage: "plus") {
                            tuning.strings.append(min(84, (tuning.strings.last ?? 40) + 5))
                        }
                        .disabled(tuning.strings.count >= 9)
                        Spacer()
                        Button("Remove top string", systemImage: "minus") { tuning.strings.removeLast() }
                            .disabled(tuning.strings.count <= 1)
                    }
                    .buttonStyle(.borderless)
                }
                if !isNew {
                    Button("Delete tuning", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "New tuning" : "Edit tuning")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(tuning)
                        dismiss()
                    }
                    .disabled(tuning.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 460)
        #endif
    }
}

/// Half-circle gauge from −50 to +50 cents, with the in-tune band shaded.
struct CentsGauge: View {
    let cents: Double?
    let tolerance: Double

    var body: some View {
        let inTune = cents.map { abs($0) <= tolerance } ?? false
        let color = cents.map { inTune ? Palette.inTune : abs($0) <= 20 ? Palette.warning : Palette.pink } ?? .secondary
        ZStack {
            Canvas { gc, size in
                let (center, radius) = Self.geometry(size)
                var band = Path()
                band.move(to: center)
                band.addArc(center: center, radius: radius, startAngle: .radians(Self.angle(-tolerance)), endAngle: .radians(Self.angle(tolerance)), clockwise: false)
                band.closeSubpath()
                gc.fill(band, with: .color(Palette.inTune.opacity(inTune ? 0.35 : 0.15)))
                var edge = Path()
                edge.addArc(center: center, radius: radius, startAngle: .radians(Self.angle(-tolerance)), endAngle: .radians(Self.angle(tolerance)), clockwise: false)
                gc.stroke(edge, with: .color(Palette.inTune), style: StrokeStyle(lineWidth: 5, lineCap: .round))

                for k in stride(from: -50, through: 50, by: 10) {
                    let a = Self.angle(Double(k))
                    let inner = radius * (k == 0 ? 0.78 : 0.87)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + inner * cos(a), y: center.y + inner * sin(a)))
                    tick.addLine(to: CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a)))
                    gc.stroke(tick, with: .color(.secondary.opacity(k == 0 ? 0.9 : 0.5)), lineWidth: k == 0 ? 3 : 1.5)
                }
            }
            Needle(cents: cents ?? 0)
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .shadow(color: inTune ? Palette.inTune : .clear, radius: 6)
                .opacity(cents == nil ? 0.3 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: cents)
        }
        .animation(.easeOut(duration: 0.2), value: tolerance)
        .accessibilityElement()
        .accessibilityLabel(cents.map { String(format: "%+.0f cents", $0) } ?? "No pitch")
    }

    /// −50 ¢ points left, 0 up, +50 ¢ right (screen coordinates, y down).
    static func angle(_ cents: Double) -> Double { (-90 + max(-50, min(50, cents)) * 1.8) * .pi / 180 }

    static func geometry(_ size: CGSize) -> (CGPoint, CGFloat) {
        (CGPoint(x: size.width / 2, y: size.height - 4), min(size.width / 2, size.height) - 10)
    }
}

private struct Needle: Shape {
    var cents: Double
    var animatableData: Double {
        get { cents }
        set { cents = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let (center, radius) = CentsGauge.geometry(rect.size)
        let a = CentsGauge.angle(cents)
        var p = Path()
        p.move(to: center)
        p.addLine(to: CGPoint(x: center.x + radius * 0.92 * cos(a), y: center.y + radius * 0.92 * sin(a)))
        return p
    }
}
