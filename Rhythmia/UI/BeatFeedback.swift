import SwiftUI
#if os(iOS)
import UIKit
#endif

/// A haptic tap (iPhone) and an optional screen flash on every beat of rhythm 1, for loud rooms.
/// Driven by the audio clock like the visuals; silent bars stay silent.
struct BeatFeedback: ViewModifier {
    let engine: MetronomeEngine
    @AppStorage("haptics") private var haptics = true
    @AppStorage("flash") private var flash = false
    @AppStorage("visualOffsetMs") private var visualOffsetMs = 0.0
    @State private var flashOpacity = 0.0
    #if os(iOS)
    @State private var generator = UIImpactFeedbackGenerator(style: .rigid)
    #endif

    private struct Beat: Equatable { let bar: Int, step: Int, accent: Bool }

    func body(content: Content) -> some View {
        content
            .overlay {
                Palette.accent.opacity(flashOpacity).ignoresSafeArea().allowsHitTesting(false)
            }
            .background {
                if engine.isPlaying && (haptics || flash) {
                    TimelineView(.animation) { context in
                        Color.clear.onChange(of: beat(at: context.date)) { _, beat in
                            if let beat { fire(beat) }
                        }
                    }
                }
            }
    }

    private func beat(at date: Date) -> Beat? {
        guard let phase = engine.barPhase(at: date, offset: visualOffsetMs / 1000), let live = engine.live(),
              !live.muted, let layer = engine.activeLayers.first else { return nil }
        let step = Int(phase * Double(layer.steps))
        guard live.countingIn || layer.plays(step) else { return nil }
        return Beat(bar: live.bar, step: step, accent: live.countingIn ? step == 0 : engine.accents && layer.accented(step))
    }

    private func fire(_ beat: Beat) {
        #if os(iOS)
        if haptics { generator.impactOccurred(intensity: beat.accent ? 1 : 0.6) }
        #endif
        guard flash else { return }
        flashOpacity = beat.accent ? 0.35 : 0.2
        withAnimation(.easeOut(duration: 0.18)) { flashOpacity = 0 }
    }
}
