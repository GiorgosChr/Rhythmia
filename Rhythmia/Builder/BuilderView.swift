import SwiftUI

/// Rhythm builder: stack up to 4 layers, each on its own ring, and tap dots to turn beats on or off.
struct BuilderView: View {
    @Environment(MetronomeEngine.self) private var engine
    @State private var midi: MIDIDocument?

    var body: some View {
        @Bindable var engine = engine
        ScrollView {
            AdaptiveStack {
                RhythmCircle(engine: engine, layers: engine.layers, playing: engine.isPlaying(.builder), concentric: true) { layer, step in
                    engine.layers[layer].cycle(step)
                }

                VStack(spacing: 20) {
                    BPMControl(engine: engine)
                    HStack(spacing: 12) {
                        PlayButton(engine: engine, source: .builder)
                        TapTempoButton(engine: engine)
                    }
                    PresetBar(kind: .builder, engine: engine)
                    ForEach(Array(engine.layers.enumerated()), id: \.element.id) { i, layer in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                LayerRow(index: i, layer: $engine.layers[i], maxSteps: Layer.maxSteps)
                                Button("Remove layer", systemImage: "minus.circle.fill") {
                                    engine.layers.removeAll { $0.id == layer.id }
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .disabled(engine.layers.count == 1)
                            }
                            BeatToggles(layer: $engine.layers[i], color: Palette.layer(i))
                        }
                        .padding(12)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if engine.layers.count > 1 {
                        MeterPicker(engine: engine, layers: engine.layers)
                    }
                    HStack(spacing: 24) {
                        Button("Add layer", systemImage: "plus.circle") {
                            let steps = [5, 2, 6, 7][engine.layers.count % 4]
                            engine.layers.append(Layer(steps: steps, sound: ClickSound.allCases[engine.layers.count % ClickSound.allCases.count]))
                        }
                        .disabled(engine.layers.count >= MetronomeEngine.maxLayers)
                        Button("Randomize", systemImage: "dice") {
                            var rng = SystemRandomNumberGenerator()
                            engine.layers = Layer.randomPair(using: &rng)
                        }
                        .help("Replace the pattern with a random 2-layer polyrhythm")
                    }
                    PracticeTools(engine: engine)
                    Button("Export MIDI", systemImage: "square.and.arrow.up") {
                        // A polymeter exports until the layers line up again (4–32 bars).
                        let bars = engine.polymeter ? min(32, max(4, MetronomeEngine.alignBeats(engine.layers) / engine.layers[0].steps)) : 4
                        midi = MIDIDocument(data: MIDIExport.data(layers: engine.layers, bpm: engine.bpm, bars: bars,
                                                                  accent: engine.accents, polymeter: engine.polymeter))
                    }
                    .help("Save the pattern as a MIDI file (GM drums, channel 10)")
                    Text("Tap a number or a dot to choose: beat, high beat (a higher click), or no beat. The outer ring sets the bar: BPM counts its beats.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 340)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: engine.layers.count)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .fileExporter(isPresented: Binding { midi != nil } set: { if !$0 { midi = nil } },
                      document: midi, contentType: .midi,
                      defaultFilename: "Rhythmia " + engine.layers.map { "\($0.steps)" }.joined(separator: "-")) { _ in }
    }
}

/// One numbered button per beat; lit beats play. Wraps onto more rows for long layers.
private struct BeatToggles: View {
    @Binding var layer: Layer
    let color: Color

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 32), spacing: 6)], spacing: 6) {
            ForEach(0..<layer.steps, id: \.self) { step in
                let on = layer.plays(step), loud = layer.accented(step)
                Button { layer.cycle(step) } label: {
                    Text(loud ? "\(step + 1)›" : "\(step + 1)")
                        .font(loud ? .callout.weight(.black) : .callout.bold())
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .foregroundStyle(on ? .black : .secondary)
                        .background(on ? color : .clear, in: Capsule())
                        .overlay(Capsule().stroke(loud ? .white.opacity(0.9) : color.opacity(on ? 0 : 0.6), lineWidth: loud ? 2 : 1.5))
                        .shadow(color: on ? color.opacity(0.7) : .clear, radius: 5)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Beat \(step + 1)")
                .accessibilityValue(loud ? "High beat" : on ? "Beat" : "No beat")
                .accessibilityAddTraits(.isToggle)
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: layer.active)
    }
}
