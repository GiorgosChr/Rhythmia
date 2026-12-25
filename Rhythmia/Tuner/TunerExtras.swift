import AVFoundation
import SwiftUI

/// Strobe display: bands of stripes drift left when flat and right when sharp, faster the further
/// off you are, and stand still when you're in tune. Finer than a needle for the last cent.
struct StrobeView: View {
    let cents: Double?
    let inTune: Bool

    var body: some View {
        TimelineView(.animation(paused: cents == nil)) { context in
            Canvas { gc, size in
                let t = context.date.timeIntervalSinceReferenceDate
                let rows = 3
                let rowHeight = size.height / CGFloat(rows)
                let color = cents == nil ? Color.secondary.opacity(0.25) : inTune ? Palette.accent : Palette.pink
                for r in 0..<rows {
                    let period = 36.0 / Double(r + 1)  // finer stripes run faster, like a real strobe disc
                    let speed = (cents ?? 0) * 2.5 * Double(r + 1)
                    let offset = (t * speed).truncatingRemainder(dividingBy: period)
                    var x = -period + offset
                    while x < size.width {
                        let rect = CGRect(x: x, y: CGFloat(r) * rowHeight + 3, width: period / 2, height: rowHeight - 6)
                        gc.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(color))
                        x += period
                    }
                }
            }
        }
        .background(.quaternary.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .center) {  // the still line in the middle is the target
            Rectangle().fill(.primary.opacity(0.5)).frame(width: 2)
        }
        .accessibilityLabel(cents.map { String(format: "%+.0f cents", $0) } ?? "No note")
    }
}

/// A steady reference pitch to tune by ear (a sine with a touch of second harmonic).
@Observable
final class ToneGenerator {
    private(set) var frequency: Double?
    @ObservationIgnored private var engine: AVAudioEngine?

    func play(_ frequency: Double) {
        stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let format = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48_000, channels: 1)!
        let node = Self.sine(frequency, format: format)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        guard (try? engine.start()) != nil else { return }
        self.engine = engine
        self.frequency = frequency
    }

    func stop() {
        engine?.stop()
        engine = nil
        frequency = nil
    }

    private static func sine(_ frequency: Double, format: AVAudioFormat) -> AVAudioSourceNode {
        let rate = format.sampleRate, step = 2 * Double.pi * frequency / rate
        var phase = 0.0, frame = 0.0
        return AVAudioSourceNode(format: format) { _, _, frames, list in
            guard let out = UnsafeMutableAudioBufferListPointer(list)[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            for i in 0..<Int(frames) {
                let fadeIn = min(1, frame / (rate * 0.04))  // no click at the start
                out[i] = Float(0.25 * fadeIn * (sin(phase) + 0.3 * sin(2 * phase)))
                phase += step
                if phase > 2 * .pi { phase -= 2 * .pi }
                frame += 1
            }
            return noErr
        }
    }
}
