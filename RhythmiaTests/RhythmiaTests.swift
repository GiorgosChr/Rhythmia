import AVFoundation
import AudioToolbox
import Foundation
import Testing
@testable import Rhythmia

struct PitchTests {
    private func sine(_ f: Double, rate: Double = 48_000) -> [Float] {
        (0..<4096).map { Float(0.5 * sin(2 * .pi * f * Double($0) / rate)) }
    }

    @Test(arguments: [41.2, 82.41, 440.0, 1000.0])
    func detectsSineWithinOneCent(_ f: Double) throws {
        let detected = try #require(PitchDetector(sampleRate: 48_000).pitch(sine(f)))
        #expect(abs(1200 * log2(detected / f)) < 1)
    }

    @Test func silenceHasNoPitch() {
        #expect(PitchDetector(sampleRate: 48_000).pitch([Float](repeating: 0, count: 4096)) == nil)
    }

    @Test func noteMath() {
        let a = Note(frequency: 440)
        #expect(a.name == "A" && a.octave == 4 && abs(a.cents) < 0.001)
        let c = Note(frequency: 261.63)
        #expect(c.name == "C" && c.octave == 4)
        #expect(Note(frequency: 432, a4: 432).name == "A")
        #expect(abs(Note(frequency: 440 * pow(2, 10.0 / 1200)).cents - 10) < 0.001)
        #expect(Note(frequency: 41.2).octave == 1)
    }
}

struct MetronomeTests {
    /// Renders `frames` in odd-sized buffers (so beats fall mid-buffer) and returns click onsets.
    private func onsets(_ params: ClickRenderer.Params, frames: Int) -> [Int] {
        let renderer = ClickRenderer(sampleRate: 48_000)
        renderer.update(params)
        renderer.reset()
        var out = [Float](repeating: 0, count: frames)
        out.withUnsafeMutableBufferPointer { buf in
            var i = 0
            while i < buf.count {
                let n = min(471, buf.count - i)
                renderer.render(frames: n, into: buf.baseAddress! + i, hostTime: 1)
                i += n
            }
        }
        var onsets: [Int] = []
        var silent = Int.max
        for (i, x) in out.enumerated() {
            if x == 0 { silent += 1; continue }
            if silent >= 1000 { onsets.append(i) }
            silent = 0
        }
        return onsets
    }

    private func expectOnsets(_ got: [Int], _ want: [Int]) {
        #expect(got.count == want.count)
        for (g, w) in zip(got, want) { #expect(abs(g - w) <= 1) }
    }

    /// 3:2 at 120 BPM: a 1.5 s bar, layer 1 at 0, 0.5, 1.0 s and layer 2 at 0, 0.75 s.
    /// Polymeter 4 against 5 at 120 BPM: each beat is 0.5 s for both layers, so the 5 layer's beat 1
    /// comes every 2.5 s, and both are on beat 1 together every 20 beats (10 s).
    @Test func polymeterSharesTheBeat() {
        func render(_ second: Layer) -> [Float] {
            let renderer = ClickRenderer(sampleRate: 1000)
            var p = MetronomeEngine.params([Layer(steps: 4, sound: .beep, active: 0), second], bpm: 120, accents: false, subdivision: 1)
            p.polymeter = true
            renderer.update(p)
            renderer.reset()
            var out = [Float](repeating: 0, count: 10_500)
            out.withUnsafeMutableBufferPointer { renderer.render(frames: 10_500, into: $0.baseAddress!, hostTime: 1) }
            return out
        }
        // Which beats (0.5 s apart) have sound; layer 1 is silent, so it is all layer 2.
        func beats(_ out: [Float]) -> [Int] { (0..<21).filter { b in out[b * 500..<b * 500 + 60].contains { $0 != 0 } } }
        #expect(beats(render(Layer(steps: 5, sound: .beep, active: 1))) == [0, 5, 10, 15, 20])
        #expect(beats(render(Layer(steps: 5, sound: .beep))) == Array(0..<21))
        #expect(MetronomeEngine.alignBeats([Layer(steps: 4, sound: .beep), Layer(steps: 5, sound: .beep)]) == 20)
        let midi = [UInt8](MIDIExport.data(layers: [Layer(steps: 4, sound: .beep), Layer(steps: 5, sound: .wood)], bpm: 120, bars: 5, polymeter: true))
        #expect(Array(zip(midi, midi.dropFirst())).filter { $0 == (0x99, MIDIExport.note(.wood)) }.count == 20)
    }

    @Test func polyrhythmClicksLandOnTheirSamples() {
        let p = ClickRenderer.Params(bpm: 120, count: 2, steps: SIMD4(3, 2, 1, 1), sounds: SIMD4(repeating: 2))
        expectOnsets(onsets(p, frames: 72_000), [0, 24_000, 36_000, 48_000])
    }

    /// Builder mask: 4 steps with only steps 0 and 2 on, at 120 BPM (one step = 24 000 samples).
    @Test func maskedStepsStaySilent() {
        let p = ClickRenderer.Params(bpm: 120, count: 1, steps: SIMD4(4, 1, 1, 1), masks: SIMD4(0b0101, 0, 0, 0), sounds: SIMD4(repeating: 2))
        expectOnsets(onsets(p, frames: 96_000), [0, 48_000])
    }

    /// 2 beats at 120 BPM with eighths: beats at 0 and 24 000, quiet clicks halfway between.
    @Test func subdivisionsFallBetweenBeats() {
        var p = ClickRenderer.Params(bpm: 120, count: 1, steps: SIMD4(2, 1, 1, 1), sounds: SIMD4(repeating: 2))
        p.subdivision = 2
        expectOnsets(onsets(p, frames: 48_000), [0, 12_000, 24_000, 36_000])
    }

    /// One beat per bar from 120 BPM, +60 every bar, capped at 180: beats 24 000, then 16 000 samples apart.
    @Test func trainerRaisesTheTempoPerBar() {
        var p = ClickRenderer.Params(bpm: 120, count: 1, steps: SIMD4(1, 1, 1, 1), sounds: SIMD4(repeating: 2))
        (p.trainerStep, p.trainerEvery, p.trainerTarget) = (60, 1, 180)
        expectOnsets(onsets(p, frames: 60_000), [0, 24_000, 40_000, 56_000])
    }

    /// Play 1 bar, mute 1 bar, one beat per bar at 120 BPM.
    @Test func silentBarsMute() {
        var p = ClickRenderer.Params(bpm: 120, count: 1, steps: SIMD4(1, 1, 1, 1), sounds: SIMD4(repeating: 2))
        (p.playBars, p.muteBars) = (1, 1)
        expectOnsets(onsets(p, frames: 90_000), [0, 48_000])
    }

    /// The count-in clicks every beat of rhythm 1, even masked ones, then the pattern starts.
    @Test func countInPlaysEveryBeatFirst() {
        var p = ClickRenderer.Params(bpm: 120, count: 1, steps: SIMD4(2, 1, 1, 1), masks: SIMD4(0b01, 0, 0, 0), sounds: SIMD4(repeating: 2))
        p.countIn = true
        expectOnsets(onsets(p, frames: 90_000), [0, 24_000, 48_000])
    }

    /// A high beat is the same sound a fifth up: about 1.5× as many zero crossings as a normal one.
    @Test func highBeatsAreHigherPitched() {
        let renderer = ClickRenderer(sampleRate: 48_000)
        renderer.update(ClickRenderer.Params(bpm: 120, count: 1, steps: SIMD4(2, 1, 1, 1), masks: SIMD4(0b11, 0, 0, 0),
                                             sounds: SIMD4(repeating: ClickSound.beep.rawValue), accents: SIMD4(0b01, 0, 0, 0)))
        renderer.reset()
        var out = [Float](repeating: 0, count: 48_000)
        out.withUnsafeMutableBufferPointer { renderer.render(frames: 48_000, into: $0.baseAddress!, hostTime: 1) }
        func crossings(_ from: Int) -> Int { (from..<from + 1200).filter { out[$0] * out[$0 + 1] < 0 }.count }
        let ratio = Double(crossings(0)) / Double(crossings(24_000))
        #expect(abs(ratio - 1.5) < 0.1)
    }

    @Test func tapCyclesOnAccentOff() {
        var layer = Layer(steps: 4, sound: .wood)
        #expect(layer.accented(0) && !layer.accented(1))
        layer.cycle(1); #expect(layer.accented(1))
        layer.cycle(1); #expect(!layer.plays(1))
        layer.cycle(1); #expect(layer.plays(1) && !layer.accented(1))
        let old = #"{"steps":3,"active":7,"sound":1}"#.data(using: .utf8)!  // saved before accents existed
        #expect(try! JSONDecoder().decode(Layer.self, from: old).accents == 1)
    }

    @Test func patternLinkRoundTrip() throws {
        var layer = Layer(steps: 5, sound: .clave)
        layer.cycle(2); layer.cycle(3); layer.cycle(3)  // beat 3 accented, beat 4 off
        let preset = Preset(name: "x", bpm: 133, layers: [layer, Layer(steps: 3, sound: .kick)], subdivision: 3)
        let back = try #require(PatternLink.preset(from: PatternLink.url(preset)))
        #expect(back.bpm == 133 && back.subdivision == 3)
        #expect(back.layers.map(\.steps) == [5, 3] && back.layers[0].active == layer.active && back.layers[0].accents == layer.accents)
        #expect(back.layers[1].sound == .kick)
        #expect(PatternLink.preset(from: URL(string: "rhythmia://pattern?l=99.1.1.1")!) == nil)  // 99 steps: rejected
        #expect(PatternLink.preset(from: URL(string: "https://example.com")!) == nil)
    }

    /// What the preset store writes and reads back: names, tempo and accents survive.
    @Test func presetsSurviveSaving() throws {
        var layer = Layer(steps: 5, sound: .rim)
        layer.cycle(1)
        let list = [Preset(name: "Song A", bpm: 128, layers: [layer], subdivision: 2), Library.all[0]]
        let back = try JSONDecoder().decode([Preset].self, from: JSONEncoder().encode(list))
        #expect(back.map(\.name) == ["Song A", "3 against 2"])
        #expect(back[0].bpm == 128 && back[0].subdivision == 2 && back[0].layers[0].accents == layer.accents)
    }

    @Test func libraryPatternsAreValid() {
        for preset in Library.all {
            #expect(!preset.layers.isEmpty && preset.layers.count <= MetronomeEngine.maxLayers)
            for layer in preset.layers {
                #expect((1...Layer.maxSteps).contains(layer.steps) && layer.plays(0))
                #expect(layer.active & ~Layer.all(layer.steps) == 0)
            }
        }
    }

    /// One bar at 240 BPM: a 1 s square video with an audio track.
    @MainActor @Test func videoExportHasPictureAndSound() async throws {
        let url = try await VideoExport.make(layers: [Layer(steps: 4, sound: .wood)], bpm: 240, subdivision: 1,
                                             accents: true, concentric: false, bars: 1)
        let asset = AVURLAsset(url: url)
        let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await video.load(.naturalSize) == CGSize(width: 1080, height: 1080))
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        #expect(abs(try await asset.load(.duration).seconds - 1) < 0.1)
    }

    @Test func layerToggleAndRegrid() {
        var layer = Layer(steps: 4, sound: .wood)
        #expect((0..<4).allSatisfy(layer.plays))
        layer.toggle(1)
        #expect(!layer.plays(1) && layer.plays(2))
        layer.steps = 5
        #expect((0..<5).allSatisfy(layer.plays) && !layer.plays(5))
    }

    /// 5 (beats 1, 3, 4) against 3 over 2 bars: 6 + 6 notes, each on and off, on GM channel 10.
    @Test func midiExport() {
        var five = Layer(steps: 5, sound: .wood)
        five.toggle(1); five.toggle(4)
        let bytes = [UInt8](MIDIExport.data(layers: [five, Layer(steps: 3, sound: .bell)], bpm: 120, bars: 2))
        #expect(Array(bytes.prefix(4)) == Array("MThd".utf8))
        #expect(bytes[12] == 0x01 && bytes[13] == 0xE0)  // 480 ppq
        let ons = zip(bytes, bytes.dropFirst()).filter { $0.0 == 0x99 }.map(\.1)
        #expect(ons.filter { $0 == 76 }.count == 6 && ons.filter { $0 == 81 }.count == 6)
        #expect(Array(bytes.suffix(3)) == [0xFF, 0x2F, 0])
        // 500 000 µs per quarter at 120 BPM.
        #expect(Array(bytes[22..<29]) == [0, 0xFF, 0x51, 3, 0x07, 0xA1, 0x20])
        // Core Audio's own parser accepts it.
        var sequence: MusicSequence?
        NewMusicSequence(&sequence)
        #expect(MusicSequenceFileLoadData(sequence!, Data(bytes) as CFData, .midiType, []) == noErr)
        var tracks: UInt32 = 0
        MusicSequenceGetTrackCount(sequence!, &tracks)
        #expect(tracks == 1)
        DisposeMusicSequence(sequence!)
    }

    @Test func randomPairIsTwoDistinctLayersWithBeatOne() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let pair = Layer.randomPair(using: &rng)
            #expect(pair.count == 2)
            #expect(pair[0].steps != pair[1].steps && pair[0].sound != pair[1].sound)
            for layer in pair {
                #expect((2...9).contains(layer.steps) && layer.plays(0))
                #expect(layer.active & ~Layer.all(layer.steps) == 0)
            }
        }
    }

    /// 5 beats with only 1, 3 and 4 playing: steps 0, 2, 3 at 120 BPM over a 5-step bar.
    @Test func fiveFourPlayingOneThreeFour() {
        var layer = Layer(steps: 5, sound: .click)
        layer.toggle(1)
        layer.toggle(4)
        #expect(layer.active == 0b01101)
        let p = ClickRenderer.Params(bpm: 120, count: 1, steps: SIMD4(5, 1, 1, 1), masks: SIMD4(layer.active, 0, 0, 0), sounds: SIMD4(repeating: 2))
        expectOnsets(onsets(p, frames: 120_000), [0, 48_000, 72_000])
    }

    @Test func clickingADotFindsItsBeat() {
        let size = CGSize(width: 400, height: 400)
        let layers = [Layer(steps: 5, sound: .wood), Layer(steps: 3, sound: .beep), Layer(steps: 7, sound: .bell)]
        for (l, layer) in layers.enumerated() {
            for s in 0..<layer.steps {
                let p = RhythmCircle.point(size, layer: l, fraction: Double(s) / Double(layer.steps), concentric: true)
                let hit = RhythmCircle.hit(CGPoint(x: p.x + 5, y: p.y - 5), size: size, layers: layers, concentric: true)
                #expect(hit?.layer == l && hit?.step == s)
            }
        }
        #expect(RhythmCircle.hit(CGPoint(x: 200, y: 200), size: size, layers: layers, concentric: true) == nil)
    }
}

struct TuningTests {
    @Test func targetsNearestString() {
        let standard = Tuning.standard
        #expect(standard.nearestString(to: 82.0, a4: 440) == 0)   // low E
        #expect(standard.nearestString(to: 330.0, a4: 440) == 5)  // high E
        #expect(Tuning.sevenString[0].nearestString(to: 61.7, a4: 440) == 0)  // low B
        let n = Note(frequency: 112, target: 45)  // A2 is 110 Hz
        #expect(n.name == "A" && n.octave == 2 && abs(n.cents - 31.2) < 0.1)
        #expect(Note.label(midi: 40) == "E2" && Note.label(midi: 35) == "B1")
    }

    @Test func presetsHaveTheRightStringCounts() {
        #expect(Tuning.sixString.allSatisfy { $0.strings.count == 6 })
        #expect(Tuning.sevenString.allSatisfy { $0.strings.count == 7 })
        #expect(Set(Tuning.presets.map(\.id)).count == Tuning.presets.count)
    }
}

struct StatsTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func daysAgo(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: now)! }

    @Test func tracerFollowsPlayingBeats() {
        var layer = Layer(steps: 4, sound: .wood)
        #expect(RhythmCircle.tracer(layer, phase: 0.375)! == (1, 2, 0.5))   // halfway along edge 2→3
        #expect(RhythmCircle.tracer(layer, phase: 0.875)! == (3, 0, 0.5))   // last edge wraps to beat 1
        layer.toggle(0)                                                     // beats 2, 3, 4 play
        #expect(RhythmCircle.tracer(layer, phase: 0.125)! == (3, 1, 0.75))  // from beat 4, across the gap
        layer = Layer(steps: 4, sound: .wood); layer.toggle(1); layer.toggle(2); layer.toggle(3)
        #expect(RhythmCircle.tracer(layer, phase: 0.6)! == (0, 0, 0.6))     // one beat: stays on its dot
    }

    @Test func streak() {
        #expect(PracticeStats.streak([], now: now, calendar: calendar) == 0)
        #expect(PracticeStats.streak([daysAgo(0), daysAgo(1), daysAgo(2)], now: now, calendar: calendar) == 3)
        #expect(PracticeStats.streak([daysAgo(1), daysAgo(2)], now: now, calendar: calendar) == 2)
        #expect(PracticeStats.streak([daysAgo(0), daysAgo(2)], now: now, calendar: calendar) == 1)
        #expect(PracticeStats.streak([daysAgo(2)], now: now, calendar: calendar) == 0)
    }

    @Test func dailyTotals() {
        let entries = [
            PracticeEntry(start: daysAgo(0), duration: 60, kind: .practice),
            PracticeEntry(start: daysAgo(0), duration: 30, kind: .practice),
            PracticeEntry(start: daysAgo(3), duration: 600, kind: .recording),
        ]
        let daily = PracticeStats.daily(entries, days: 7, now: now, calendar: calendar)
        #expect(daily.count == 7)
        #expect(daily.last?.seconds == 90)
        #expect(daily[3].seconds == 600)
        #expect(daily.map(\.seconds).reduce(0, +) == 690)
    }
}
