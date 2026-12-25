import SwiftUI

/// Three-screen introduction on first launch, with the shapes playing as it explains them.
struct Onboarding: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private struct Page {
        let title: String, text: String, layers: [Layer]
    }

    private let pages = [
        Page(title: "See the beat",
             text: "Each beat is a dot on a circle, joined into a shape. A hand runs along the lines and every dot lights up exactly as it clicks.",
             layers: [Layer(steps: 4, sound: .wood)]),
        Page(title: "Polyrhythms, made visible",
             text: "Stack rhythms on one circle, like 4 against 3, and watch how they line up. Tap a dot to accent or mute it.",
             layers: [Layer(steps: 4, sound: .wood), Layer(steps: 3, sound: .beep)]),
        Page(title: "Practise smarter",
             text: "Speed trainer, silent bars, subdivisions, a tuner with strobe mode, presets for your setlist, and goals that keep your streak going.",
             layers: [Layer(steps: 5, sound: .wood), Layer(steps: 3, sound: .beep), Layer(steps: 7, sound: .bell)]),
    ]

    var body: some View {
        let p = pages[page]
        VStack(spacing: 24) {
            DemoCircle(layers: p.layers, concentric: p.layers.count > 2)
                .frame(maxWidth: 300, maxHeight: 300)
                .id(page)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            VStack(spacing: 10) {
                Text(p.title).font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text(p.text).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .id("text\(page)")
            .transition(.opacity)
            .frame(maxWidth: 440)
            HStack(spacing: 8) {
                ForEach(pages.indices, id: \.self) { i in
                    Capsule().fill(i == page ? Palette.accent : .secondary.opacity(0.3))
                        .frame(width: i == page ? 22 : 8, height: 8)
                }
            }
            Button {
                if page < pages.count - 1 {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { page += 1 }
                } else {
                    dismiss()
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Get started")
                    .font(.headline).frame(maxWidth: 280, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(32)
        #if os(macOS)
        .frame(width: 560, height: 680)
        #endif
        .interactiveDismissDisabled()
    }
}

/// The real drawing, animated by the clock alone (no sound).
private struct DemoCircle: View {
    let layers: [Layer]
    let concentric: Bool

    var body: some View {
        TimelineView(.animation) { context in
            let barSeconds = 2.4
            let phase = (context.date.timeIntervalSinceReferenceDate / barSeconds).truncatingRemainder(dividingBy: 1)
            Canvas { gc, size in
                RhythmCircle.draw(in: &gc, size: size, layers: layers, concentric: concentric, phase: phase, barSeconds: barSeconds)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
