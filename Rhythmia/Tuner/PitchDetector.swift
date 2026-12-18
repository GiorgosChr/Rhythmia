import Accelerate
import Foundation

/// YIN pitch detection (de Cheveigné & Kawahara, 2002).
struct PitchDetector {
    let sampleRate: Double
    var minFrequency = 30.0
    var maxFrequency = 2000.0
    var threshold: Float = 0.15
    var minRMS: Float = 0.01

    /// Fundamental frequency of `x`, or nil for silence or unpitched input.
    /// `x.count` should be at least 2 × sampleRate / minFrequency (4096 at 48 kHz covers 30 Hz).
    func pitch(_ x: [Float]) -> Double? {
        let w = x.count / 2
        let tauMax = min(w - 2, Int(sampleRate / minFrequency))
        let tauMin = max(2, Int(sampleRate / maxFrequency))
        guard tauMax > tauMin + 2 else { return nil }

        return x.withUnsafeBufferPointer { buf -> Double? in
            let p = buf.baseAddress!
            var e1: Float = 0
            vDSP_svesq(p, 1, &e1, vDSP_Length(w))
            guard (e1 / Float(w)).squareRoot() >= minRMS else { return nil }

            // d(τ) = Σ (x[j] − x[j+τ])² = e1 + e2(τ) − 2·r(τ), with e2 as a sliding energy.
            var diff = [Float](repeating: 0, count: tauMax + 2)
            var cmnd = [Float](repeating: 1, count: tauMax + 2)
            var e2 = e1
            var running: Float = 0
            for tau in 1...(tauMax + 1) {
                e2 += p[tau + w - 1] * p[tau + w - 1] - p[tau - 1] * p[tau - 1]
                var r: Float = 0
                vDSP_dotpr(p, 1, p + tau, 1, &r, vDSP_Length(w))
                diff[tau] = max(0, e1 + e2 - 2 * r)
                running += diff[tau]
                cmnd[tau] = running > 0 ? diff[tau] * Float(tau) / running : 1
            }

            var tau = tauMin
            while tau <= tauMax, cmnd[tau] >= threshold { tau += 1 }
            guard tau <= tauMax else { return nil }
            while tau < tauMax, cmnd[tau + 1] < cmnd[tau] { tau += 1 }

            // Parabolic interpolation on the raw difference for sub-sample accuracy.
            let a = diff[tau - 1], b = diff[tau], c = diff[tau + 1]
            let denom = a - 2 * b + c
            let shift = denom > 0 ? max(-1, min(1, 0.5 * (a - c) / denom)) : 0
            return sampleRate / (Double(tau) + Double(shift))
        }
    }
}

struct Note: Equatable {
    static let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    let name: String
    let octave: Int
    let cents: Double

    /// Nearest chromatic note.
    init(frequency: Double, a4: Double = 440) {
        let midi = 69 + 12 * log2(frequency / a4)
        let n = Int(midi.rounded())
        self.init(midi: n, cents: (midi - Double(n)) * 100)
    }

    /// Offset from a target note, e.g. a guitar string.
    init(frequency: Double, target midi: Int, a4: Double = 440) {
        self.init(midi: midi, cents: 1200 * log2(frequency / Self.frequency(midi: midi, a4: a4)))
    }

    private init(midi: Int, cents: Double) {
        name = Self.names[(midi % 12 + 12) % 12]
        octave = Int((Double(midi) / 12).rounded(.down)) - 1
        self.cents = cents
    }

    static func frequency(midi: Int, a4: Double) -> Double { a4 * pow(2, Double(midi - 69) / 12) }

    /// "E2", "C♯4", …
    static func label(midi: Int) -> String {
        "\(names[(midi % 12 + 12) % 12])\(Int((Double(midi) / 12).rounded(.down)) - 1)"
    }
}
