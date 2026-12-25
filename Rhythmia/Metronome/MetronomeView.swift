import SwiftUI

struct MetronomeView: View {
    @Environment(MetronomeEngine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        let rhythms = engine.polyrhythm ? engine.rhythms : [engine.rhythms[0]]
        ScrollView {
            AdaptiveStack {
                RhythmCircle(engine: engine, layers: rhythms, playing: engine.isPlaying(.metronome)) { layer, step in
                    engine.rhythms[layer].cycle(step)
                }

                VStack(spacing: 20) {
                    PillPicker(selection: $engine.polyrhythm, options: [false, true]) { poly in
                        Text(poly ? "2 rhythms" : "1 rhythm")
                    }
                    BPMControl(engine: engine)
                    HStack(spacing: 12) {
                        PlayButton(engine: engine, source: .metronome)
                        TapTempoButton(engine: engine)
                    }
                    PresetBar(kind: .metronome, engine: engine)
                    ForEach(rhythms.indices, id: \.self) { i in
                        LayerRow(index: i, layer: $engine.rhythms[i], maxSteps: 12)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if engine.polyrhythm {
                        MeterPicker(engine: engine, layers: rhythms)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Toggle("High beats", isOn: $engine.accents)
                        .toggleStyle(SquashToggleStyle())
                    Text("Tap a dot to choose: beat, high beat (a higher click), or no beat.")
                        .font(.footnote).foregroundStyle(.secondary)
                    PracticeTools(engine: engine)
                }
                .frame(maxWidth: 340)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: engine.polyrhythm)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Shared by the metronome and the builder

/// Polyrhythm (all layers share the bar) or polymeter (all share the beat). Only the timing
/// changes: beats, high beats and sounds stay as they are.
struct MeterPicker: View {
    @Bindable var engine: MetronomeEngine
    let layers: [Layer]

    var body: some View {
        VStack(spacing: 6) {
            PillPicker(selection: $engine.polymeter, options: [false, true]) { meter in
                Text(meter ? "Polymeter" : "Polyrhythm")
            }
            Text(caption)
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.snappy, value: caption)
        }
    }

    private var caption: String {
        let counts = layers.map { String($0.steps) }
        let list = ListFormatter.localizedString(byJoining: counts)
        guard engine.polymeter else { return "\(list) beats share one bar and meet on every beat 1." }
        let beats = MetronomeEngine.alignBeats(layers), bars = beats / layers[0].steps
        return "Same beat length: \(list) line up every \(beats) beats (\(bars) \(bars == 1 ? "bar" : "bars") of \(layers[0].steps))."
    }
}

/// Side by side on macOS and iPad, stacked on iPhone.
struct AdaptiveStack<Content: View>: View {
    @ViewBuilder let content: () -> Content
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular }
    #else
    private let wide = true
    #endif

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 32)) : AnyLayout(VStackLayout(spacing: 24))
        layout { content() }
    }
}

struct BPMControl: View {
    @Bindable var engine: MetronomeEngine

    var body: some View {
        VStack(spacing: 4) {
            // While the speed trainer runs, show the tempo the audio thread is actually playing.
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let bpm = engine.trainer.on ? engine.live()?.bpm ?? engine.bpm : engine.bpm
                Text("\(Int(bpm.rounded()))")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: bpm))
                    .animation(.snappy, value: bpm)
            }
            HStack(spacing: 6) {
                Text("BPM").font(.caption).foregroundStyle(.secondary)
                Text(Self.tempoName(engine.bpm)).font(.caption.italic()).foregroundStyle(.tertiary)
            }
            HStack {
                Button("Slower", systemImage: "minus") { engine.bpm = max(30, engine.bpm - 1) }
                // Rounded in the binding, not with `step:`: macOS draws a tick per step, which merge into a line.
                Slider(value: Binding { engine.bpm } set: { engine.bpm = $0.rounded() }, in: 30...240)
                Button("Faster", systemImage: "plus") { engine.bpm = min(240, engine.bpm + 1) }
            }
            .labelStyle(.iconOnly)
        }
    }

    static func tempoName(_ bpm: Double) -> String {
        switch bpm {
        case ..<60: "Largo"
        case ..<76: "Adagio"
        case ..<108: "Andante"
        case ..<120: "Moderato"
        case ..<156: "Allegro"
        case ..<176: "Vivace"
        default: "Presto"
        }
    }
}

/// Tap along to set the tempo.
struct TapTempoButton: View {
    let engine: MetronomeEngine
    @State private var taps: [Date] = []

    var body: some View {
        Button("Tap", systemImage: "hand.tap") { tap() }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .help("Tap at least twice in time to set the BPM")
    }

    /// Average of the last few tap intervals; a pause of 2 s starts over.
    private func tap() {
        let now = Date.now
        if let last = taps.last, now.timeIntervalSince(last) > 2 { taps = [] }
        taps = Array((taps + [now]).suffix(6))
        guard taps.count >= 2, let first = taps.first else { return }
        let interval = now.timeIntervalSince(first) / Double(taps.count - 1)
        engine.bpm = min(240, max(30, (60 / interval).rounded()))
    }
}

/// Subdivisions, count-in, silent bars and the speed trainer.
struct PracticeTools: View {
    @Bindable var engine: MetronomeEngine
    @AppStorage("toolsOpen") private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Subdivision").font(.subheadline.weight(.medium))
                PillPicker(selection: $engine.subdivision, options: [1, 2, 3, 4]) { n in
                    Text(["Off", "8ths", "Triplets", "16ths"][n - 1]).font(.callout)
                }
                Toggle("Count-in bar", isOn: $engine.countIn).toggleStyle(SquashToggleStyle())
                Toggle("Silent bars", isOn: $engine.gap.on).toggleStyle(SquashToggleStyle())
                if engine.gap.on {
                    Stepper("Play \(engine.gap.play) bars", value: $engine.gap.play, in: 1...16)
                    Stepper("Mute \(engine.gap.mute) bars", value: $engine.gap.mute, in: 1...16)
                }
                Toggle("Speed trainer", isOn: $engine.trainer.on).toggleStyle(SquashToggleStyle())
                if engine.trainer.on {
                    Stepper("+\(Int(engine.trainer.step)) BPM", value: $engine.trainer.step, in: 1...20)
                    Stepper("every \(engine.trainer.every) bars", value: $engine.trainer.every, in: 1...32)
                    Stepper("up to \(Int(engine.trainer.target)) BPM", value: $engine.trainer.target, in: 40...300, step: 5)
                }
            }
            .padding(.top, 10)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: engine.gap.on)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: engine.trainer.on)
        } label: {
            Label("Practice tools", systemImage: "slider.horizontal.3").font(.headline)
        }
        .padding(14)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct LayerRow: View {
    let index: Int
    @Binding var layer: Layer
    let maxSteps: Int

    var body: some View {
        HStack {
            Circle()
                .fill(Palette.layer(index))
                .frame(width: 12, height: 12)
                .shadow(color: Palette.layer(index), radius: 4)
            Stepper("\(layer.steps) beats", value: $layer.steps, in: 1...maxSteps)
            Picker("Sound", selection: $layer.sound) {
                ForEach(ClickSound.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}

struct PlayButton: View {
    let engine: MetronomeEngine
    let source: MetronomeEngine.Source

    var body: some View {
        let playing = engine.isPlaying(source)
        Button(playing ? "Stop" : "Play", systemImage: playing ? "stop.fill" : "play.fill") {
            engine.toggle(source)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.space, modifiers: [])
    }
}

/// Beats as neon dots on a circle, joined into a polygon per layer. A thin gray hand per layer has its
/// tip on the polygon's lines, so it reaches each dot as it sounds; the dot flares and sends out a ripple.
/// Everything is drawn from the audio clock (`barPhase`), not a timer.
/// `concentric` puts each layer on its own ring (builder); `onTap` makes dots tappable.
struct RhythmCircle: View {
    let engine: MetronomeEngine
    let layers: [Layer]
    let playing: Bool
    var concentric = false
    var onTap: ((_ layer: Int, _ step: Int) -> Void)?

    @AppStorage("visualOffsetMs") private var visualOffsetMs = 0.0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var maxSide: CGFloat { sizeClass == .compact ? 320 : 520 }  // leave room for the controls on phones
    #else
    private let maxSide: CGFloat = 520
    #endif

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: !playing)) { context in
                let phase = playing ? engine.barPosition(at: context.date, offset: visualOffsetMs / 1000) : Self.stillPhase
                let live = playing ? engine.live() : nil
                let bar = Double(layers[0].steps) * 60 / (live?.bpm ?? engine.bpm)
                Canvas { gc, size in
                    Self.draw(in: &gc, size: size, layers: layers, concentric: concentric, phase: phase, barSeconds: bar,
                              polymeter: engine.polymeter, quiet: live?.muted == true)
                }
                .overlay {
                    if let live, live.countingIn || live.muted {
                        Text(live.countingIn ? "Count-in" : "Silent bar · keep time")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .offset(y: 34)
                            .transition(.opacity)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                guard let onTap, let hit = Self.hit(location, size: geo.size, layers: layers, concentric: concentric) else { return }
                onTap(hit.layer, hit.step)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(minWidth: 280, maxWidth: maxSide)
        .accessibilityElement()
        .accessibilityLabel(layers.map { String($0.steps) }.joined(separator: " against ") + " beats")
    }

    /// Margin leaves room for a flaring dot's glow, so it isn't clipped at the edge.
    static func radius(_ size: CGSize, layer: Int, concentric: Bool) -> CGFloat {
        let outer = min(size.width, size.height) / 2 - 38
        return concentric ? outer * (1 - 0.18 * CGFloat(layer)) : outer
    }

    static func point(_ size: CGSize, layer: Int, fraction: Double, concentric: Bool) -> CGPoint {
        let r = radius(size, layer: layer, concentric: concentric)
        let a = fraction * 2 * .pi - .pi / 2  // beat 1 at 12 o'clock
        return CGPoint(x: size.width / 2 + r * cos(a), y: size.height / 2 + r * sin(a))
    }

    /// The dot nearest to a click, within 26 pt.
    static func hit(_ location: CGPoint, size: CGSize, layers: [Layer], concentric: Bool) -> (layer: Int, step: Int)? {
        var best: (layer: Int, step: Int, distance: CGFloat)?
        for (l, layer) in layers.enumerated() {
            for s in 0..<layer.steps {
                let p = point(size, layer: l, fraction: Double(s) / Double(layer.steps), concentric: concentric)
                let d = hypot(p.x - location.x, p.y - location.y)
                if d < 26, d < best?.distance ?? .infinity { best = (l, s, d) }
            }
        }
        return best.map { ($0.layer, $0.step) }
    }

    #if DEBUG
    private static let stillPhase: Double? = ScreenshotMode.isOn ? 0.42 : nil  // README shots show the hands mid-bar
    #else
    private static let stillPhase: Double? = nil
    #endif

    /// Where a layer's tracer is: `t` of the way (by time) from one playing beat to the next.
    /// One playing beat keeps it on that dot; two make it bounce along the line.
    static func tracer(_ layer: Layer, phase: Double) -> (from: Int, to: Int, t: Double)? {
        let on = (0..<layer.steps).filter(layer.plays)
        guard let first = on.first, let last = on.last else { return nil }
        let n = Double(layer.steps)
        let i = on.lastIndex { Double($0) / n <= phase }
        let from = i.map { on[$0] } ?? last
        let to = i.map { $0 + 1 < on.count ? on[$0 + 1] : first } ?? first
        var start = Double(from) / n, end = Double(to) / n
        if i == nil { start -= 1 }  // before the bar's first playing beat: coming from the last one
        if end <= start { end += 1 }
        return (from, to, (phase - start) / (end - start))
    }

    /// Draws one frame; static so the video export can draw frames at any phase.
    /// `phase` counts bars of rhythm 1 (only its fraction matters for a polyrhythm).
    static func draw(in gc: inout GraphicsContext, size: CGSize, layers: [Layer], concentric: Bool,
                     phase position: Double?, barSeconds: Double, polymeter: Bool = false, quiet: Bool = false) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        func radius(_ size: CGSize, layer: Int) -> CGFloat { Self.radius(size, layer: layer, concentric: concentric) }
        func point(_ size: CGSize, layer: Int, fraction: Double) -> CGPoint {
            Self.point(size, layer: layer, fraction: fraction, concentric: concentric)
        }
        func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }

        // Polymeter: a layer's cycle is its own beat count at rhythm 1's beat length.
        func cycle(_ layer: Layer) -> Double {
            polymeter ? Double(layer.steps) / Double(layers[0].steps) : 1
        }
        func phase(_ layer: Layer) -> Double? {
            position.map { let x = $0 / cycle(layer); return x - x.rounded(.down) }
        }
        func since(_ step: Int, of layer: Layer) -> Double? {  // seconds since this step last sounded
            guard let phase = phase(layer) else { return nil }
            var x = phase - Double(step) / Double(layer.steps)
            if x < 0 { x += 1 }
            return x * barSeconds * cycle(layer)
        }

        // Soft violet glow behind the circle; it breathes when every layer is back on beat 1 together.
        let together = layers.map { since(0, of: $0) ?? .infinity }.max() ?? .infinity
        let downbeat = max(0, 1 - together / 0.35)
        let outer = radius(size, layer: 0)
        gc.fill(circle(center, outer * 1.15), with: .radialGradient(
            Gradient(colors: [Palette.accent.opacity(0.10 + 0.10 * downbeat), .clear]),
            center: center, startRadius: 0, endRadius: outer * 1.15))

        for l in 0..<(concentric ? layers.count : 1) {
            gc.stroke(circle(center, radius(size, layer: l)), with: .color(.secondary.opacity(0.2)), lineWidth: 1)
        }

        // Thin, dimmed polygons through the beats that play.
        for (l, layer) in layers.enumerated() {
            let points = (0..<layer.steps).filter(layer.plays).map { point(size, layer: l, fraction: Double($0) / Double(layer.steps)) }
            guard points.count > 1 else { continue }
            var polygon = Path()
            polygon.addLines(points)
            if points.count > 2 {
                polygon.closeSubpath()
                gc.fill(polygon, with: .color(Palette.layer(l).opacity(0.05)))
            }
            gc.stroke(polygon, with: .color(Palette.layer(l).opacity(0.4)), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }

        // A thin hand per layer. Its tip runs along the polygon's lines (not the circle), so its
        // length changes as it goes, and it reaches each dot exactly as it sounds.
        for (l, layer) in layers.enumerated() {
            guard let at = Self.tracer(layer, phase: phase(layer) ?? 0) else { continue }
            let a = point(size, layer: l, fraction: Double(at.from) / Double(layer.steps))
            let b = point(size, layer: l, fraction: Double(at.to) / Double(layer.steps))
            let tip = CGPoint(x: a.x + (b.x - a.x) * at.t, y: a.y + (b.y - a.y) * at.t)
            // Stop short near a dot, so the hand never shows through its glow.
            let length = hypot(tip.x - center.x, tip.y - center.y)
            let gap = max(0, 18 - min(hypot(tip.x - a.x, tip.y - a.y), hypot(tip.x - b.x, tip.y - b.y)))
            guard length > gap else { continue }
            let k = (length - gap) / length
            var hand = Path()
            hand.move(to: center)
            hand.addLine(to: CGPoint(x: center.x + (tip.x - center.x) * k, y: center.y + (tip.y - center.y) * k))
            // One rhythm: a gray hand. A polyrhythm: each hand in its rhythm's color.
            let handColor = layers.count > 1 ? Palette.layer(l) : .gray
            gc.stroke(hand, with: .color(handColor.opacity(position == nil ? 0.4 : 0.85)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        gc.fill(circle(center, 3), with: .color(.gray))

        // Neon dots: always glowing, flaring with a white-hot core when they sound.
        for (l, layer) in layers.enumerated() {
            let color = Palette.layer(l)
            let beat = barSeconds * cycle(layer) / Double(layer.steps)
            let decay = min(0.2, beat * 0.8)
            let base: CGFloat = concentric ? 8 : (l == 0 ? 9 : 7)
            for step in 0..<layer.steps {
                let p = point(size, layer: l, fraction: Double(step) / Double(layer.steps))
                guard layer.plays(step) else {
                    gc.stroke(circle(p, 5), with: .color(color.opacity(0.35)), lineWidth: 1.5)
                    continue
                }
                let glow = quiet ? 0 : max(0, 1 - (since(step, of: layer) ?? .infinity) / decay)
                let r = base * (layer.accented(step) ? 1.3 : 1) * (1 + 0.6 * glow)
                if layer.accented(step) {  // accent: a thin halo ring
                    gc.stroke(circle(p, r + 5), with: .color(color.opacity(0.55)), lineWidth: 1.5)
                }
                gc.drawLayer { layer in
                    layer.addFilter(.shadow(color: color, radius: 6 + 16 * glow))
                    layer.fill(circle(p, r), with: .color(color))
                }
                if glow > 0 {
                    gc.fill(circle(p, r * 0.45), with: .color(.white.opacity(0.9 * glow)))
                }
                // Ripple: a ring that spreads out and fades after each click.
                let rippleTime = min(0.5, beat * 0.9)
                if !quiet, let t = since(step, of: layer), t < rippleTime {
                    let x = t / rippleTime
                    gc.stroke(circle(p, base + 22 * x), with: .color(color.opacity(0.6 * (1 - x))), lineWidth: 2 * (1 - x) + 0.5)
                }
            }
        }
    }
}
