import SwiftUI
import WatchKit

/// Apple Watch: a metronome you feel. A tap on the wrist on every beat (a stronger one on beat 1),
/// with the same shape on screen. Turn the Digital Crown to change the tempo.
@main
struct RhythmiaWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchMetronomeView() }
    }
}

@Observable
final class WatchMetronome {
    var bpm = 100.0 { didSet { if playing { realign() } } }
    var beats = 4 { didSet { if playing { realign() } } }
    private(set) var startedAt: Date?
    @ObservationIgnored private var task: Task<Void, Never>?

    var playing: Bool { startedAt != nil }
    var barSeconds: Double { Double(beats) * 60 / bpm }

    func phase(at date: Date) -> Double? {
        startedAt.map { (date.timeIntervalSince($0) / barSeconds).truncatingRemainder(dividingBy: 1) }
    }

    func toggle() { playing ? stop() : start() }

    func start() {
        startedAt = .now
        task = Task { @MainActor [weak self] in
            var beat = 0
            while let self, let start = startedAt, !Task.isCancelled {
                let due = start.addingTimeInterval(Double(beat) * 60 / bpm)
                if due.timeIntervalSinceNow > 0 { try? await Task.sleep(for: .seconds(due.timeIntervalSinceNow)) }
                guard !Task.isCancelled, startedAt == start else { beat = 0; continue }  // realigned meanwhile
                WKInterfaceDevice.current().play(beat % beats == 0 ? .directionUp : .click)
                beat += 1
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        startedAt = nil
    }

    /// A tempo or beat change restarts the bar from now, so the next tap is a clean beat 1.
    private func realign() {
        stop()
        start()
    }
}

struct WatchMetronomeView: View {
    @State private var metronome = WatchMetronome()
    @State private var crown = 100.0

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                TimelineView(.animation(paused: !metronome.playing)) { context in
                    Canvas { gc, size in draw(&gc, size, phase: metronome.phase(at: context.date)) }
                }
                VStack(spacing: -2) {
                    Text("\(Int(metronome.bpm))").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("BPM").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .focusable()
            .digitalCrownRotation($crown, from: 30, through: 240, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { metronome.bpm = crown.rounded() }

            HStack {
                Button { metronome.beats = max(1, metronome.beats - 1) } label: { Image(systemName: "minus") }
                Button { metronome.toggle() } label: {
                    Image(systemName: metronome.playing ? "stop.fill" : "play.fill").font(.title3)
                }
                .tint(Color.accentColor)
                Button { metronome.beats = min(12, metronome.beats + 1) } label: { Image(systemName: "plus") }
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 4)
    }

    /// Dots on a circle joined into a polygon, and a hand whose tip runs along the lines.
    private func draw(_ gc: inout GraphicsContext, _ size: CGSize, phase: Double?) {
        let n = metronome.beats
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = min(size.width, size.height) / 2 - 8
        func point(_ i: Int) -> CGPoint {
            let a = Double(i) / Double(n) * 2 * .pi - .pi / 2
            return CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
        }
        let accent = Color.accentColor
        if n > 1 {
            var polygon = Path()
            polygon.addLines((0..<n).map(point))
            if n > 2 { polygon.closeSubpath() }
            gc.stroke(polygon, with: .color(accent.opacity(0.45)), lineWidth: 1.5)
        }
        if let phase, n > 1 {
            let x = phase * Double(n), k = Int(x) % n
            let a = point(k), b = point((k + 1) % n), t = x - Double(Int(x))
            var hand = Path()
            hand.move(to: center)
            hand.addLine(to: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            gc.stroke(hand, with: .color(.gray.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        for i in 0..<n {
            var glow = 0.0
            if let phase {
                var since = phase - Double(i) / Double(n)
                if since < 0 { since += 1 }
                glow = max(0, 1 - since * metronome.barSeconds / 0.18)
            }
            let p = point(i), size = (i == 0 ? 6.0 : 4.5) * (1 + 0.6 * glow)
            gc.drawLayer { layer in
                layer.addFilter(.shadow(color: accent, radius: 3 + 8 * glow))
                layer.fill(Path(ellipseIn: CGRect(x: p.x - size, y: p.y - size, width: 2 * size, height: 2 * size)), with: .color(accent))
            }
        }
    }
}
