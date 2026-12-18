import SwiftUI

struct MetronomeView: View {
    @Environment(MetronomeEngine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        let rhythms = engine.polyrhythm ? engine.rhythms : [engine.rhythms[0]]
        ScrollView {
            AdaptiveStack {
                RhythmCircle(engine: engine, layers: rhythms, playing: engine.isPlaying(.metronome))

                VStack(spacing: 20) {
                    PillPicker(selection: $engine.polyrhythm, options: [false, true]) { poly in
                        Text(poly ? "2 rhythms" : "1 rhythm")
                    }
                    BPMControl(engine: engine)
                    PlayButton(engine: engine, source: .metronome)
                    ForEach(rhythms.indices, id: \.self) { i in
                        LayerRow(index: i, layer: $engine.rhythms[i], maxSteps: 12)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Toggle("Accent beat 1", isOn: $engine.accentFirstBeat)
                        .toggleStyle(SquashToggleStyle())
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
            Text("\(Int(engine.bpm))")
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: engine.bpm))
            Text("BPM").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Slower", systemImage: "minus") { engine.bpm = max(30, engine.bpm - 1) }
                Slider(value: $engine.bpm, in: 30...240, step: 1)
                Button("Faster", systemImage: "plus") { engine.bpm = min(240, engine.bpm + 1) }
            }
            .labelStyle(.iconOnly)
        }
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

/// Beats as neon dots on a circle, joined into a polygon per layer, with a thin hand sweeping once
/// per bar. Every frame reads the phase from the audio clock, so a dot lights exactly when it sounds.
/// `concentric` puts each layer on its own ring (builder); `onTap` makes dots tappable.
struct RhythmCircle: View {
    let engine: MetronomeEngine
    let layers: [Layer]
    let playing: Bool
    var concentric = false
    var onTap: ((_ layer: Int, _ step: Int) -> Void)?

    @AppStorage("visualOffsetMs") private var visualOffsetMs = 0.0

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: !playing)) { context in
                let phase = playing ? engine.barPhase(at: context.date, offset: visualOffsetMs / 1000) : nil
                let bar = Double(layers[0].steps) * 60 / engine.bpm
                Canvas { gc, size in
                    draw(in: &gc, size: size, phase: phase, barSeconds: bar)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                guard let onTap, let hit = Self.hit(location, size: geo.size, layers: layers, concentric: concentric) else { return }
                onTap(hit.layer, hit.step)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(minWidth: 280, maxWidth: 520)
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

    private func draw(in gc: inout GraphicsContext, size: CGSize, phase: Double?, barSeconds: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        func radius(_ size: CGSize, layer: Int) -> CGFloat { Self.radius(size, layer: layer, concentric: concentric) }
        func point(_ size: CGSize, layer: Int, fraction: Double) -> CGPoint {
            Self.point(size, layer: layer, fraction: fraction, concentric: concentric)
        }
        func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }

        for l in 0..<(concentric ? layers.count : 1) {
            gc.stroke(circle(center, radius(size, layer: l)), with: .color(.secondary.opacity(0.2)), lineWidth: 1)
        }

        // Thin, dimmed polygons through the beats that play.
        for (l, layer) in layers.enumerated() {
            let points = (0..<layer.steps).filter(layer.plays).map { point(size, layer: l, fraction: Double($0) / Double(layer.steps)) }
            guard points.count > 1 else { continue }
            var polygon = Path()
            polygon.addLines(points)
            if points.count > 2 { polygon.closeSubpath() }
            gc.stroke(polygon, with: .color(Palette.layer(l).opacity(0.4)), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }

        // Thin gray hand. It stops short of the innermost ring so it never shows through a dot's glow.
        let a = (phase ?? 0) * 2 * .pi - .pi / 2
        let length = radius(size, layer: layers.count - 1) - 20
        var hand = Path()
        hand.move(to: center)
        hand.addLine(to: CGPoint(x: center.x + length * cos(a), y: center.y + length * sin(a)))
        gc.stroke(hand, with: .color(.gray.opacity(phase == nil ? 0.35 : 0.8)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        gc.fill(circle(center, 3), with: .color(.gray))

        // Neon dots: always glowing, flaring with a white-hot core when they sound.
        for (l, layer) in layers.enumerated() {
            let color = Palette.layer(l)
            let decay = min(0.2, barSeconds / Double(layer.steps) * 0.8)
            let base: CGFloat = concentric ? 8 : (l == 0 ? 9 : 7)
            for step in 0..<layer.steps {
                let p = point(size, layer: l, fraction: Double(step) / Double(layer.steps))
                guard layer.plays(step) else {
                    gc.stroke(circle(p, 5), with: .color(color.opacity(0.35)), lineWidth: 1.5)
                    continue
                }
                var glow = 0.0
                if let phase {
                    var since = phase - Double(step) / Double(layer.steps)
                    if since < 0 { since += 1 }
                    glow = max(0, 1 - since * barSeconds / decay)
                }
                let r = base * (1 + 0.6 * glow)
                gc.drawLayer { layer in
                    layer.addFilter(.shadow(color: color, radius: 6 + 16 * glow))
                    layer.fill(circle(p, r), with: .color(color))
                }
                if glow > 0 {
                    gc.fill(circle(p, r * 0.45), with: .color(.white.opacity(0.9 * glow)))
                }
            }
        }
    }
}
