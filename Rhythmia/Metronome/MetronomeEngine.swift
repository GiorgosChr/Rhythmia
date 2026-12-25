import AVFoundation
import Observation
import os

enum ClickSound: Int, CaseIterable, Identifiable, Codable {
    // New sounds go at the end: saved patterns store the raw value.
    case beep, wood, click, bell, rim, clave, hihat, cowbell, kick
    var id: Self { self }
    var title: String {
        switch self {
        case .beep: "Beep"
        case .wood: "Wood"
        case .click: "Click"
        case .bell: "Bell"
        case .rim: "Rimshot"
        case .clave: "Clave"
        case .hihat: "Hi-hat"
        case .cowbell: "Cowbell"
        case .kick: "Kick"
        }
    }
}

/// One rhythm: `steps` evenly spaced beats per bar, of which the bits of `active` play
/// and the bits of `accents` play loud.
struct Layer: Codable, Equatable, Identifiable {
    static let maxSteps = 16

    var id = UUID()
    var steps: Int {
        didSet { if steps != oldValue { active = Self.all(steps); accents = 1 } }  // a new grid starts fully on
    }
    var active: UInt32
    var accents: UInt32 = 1
    var sound: ClickSound

    init(steps: Int, sound: ClickSound, active: UInt32? = nil, accents: UInt32 = 1) {
        self.steps = steps
        self.active = active ?? Self.all(steps)
        self.accents = accents
        self.sound = sound
    }

    init(from decoder: Decoder) throws {  // patterns saved before accents existed
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        steps = try c.decode(Int.self, forKey: .steps)
        active = try c.decode(UInt32.self, forKey: .active)
        accents = try c.decodeIfPresent(UInt32.self, forKey: .accents) ?? 1
        sound = try c.decode(ClickSound.self, forKey: .sound)
    }

    func plays(_ step: Int) -> Bool { active & (1 << UInt32(step)) != 0 }
    func accented(_ step: Int) -> Bool { plays(step) && accents & (1 << UInt32(step)) != 0 }
    mutating func toggle(_ step: Int) { active ^= 1 << UInt32(step) }

    /// Tap cycle: beat → high beat (a different pitch) → no beat → beat.
    mutating func cycle(_ step: Int) {
        let bit: UInt32 = 1 << UInt32(step)
        if !plays(step) {
            active |= bit; accents &= ~bit
        } else if accents & bit == 0 {
            accents |= bit
        } else {
            active &= ~bit; accents &= ~bit
        }
    }

    static func all(_ steps: Int) -> UInt32 { (1 << UInt32(steps)) - 1 }

    /// A random 2-layer polyrhythm: two different beat counts (2–9), different sounds,
    /// beat 1 always plays and each other beat plays about 2 times in 3.
    static func randomPair<G: RandomNumberGenerator>(using rng: inout G) -> [Layer] {
        let counts = Array((2...9).shuffled(using: &rng).prefix(2))
        let sounds = Array(ClickSound.allCases.shuffled(using: &rng).prefix(2))
        return zip(counts, sounds).map { steps, sound in
            var layer = Layer(steps: steps, sound: sound)
            for step in 1..<steps where Int.random(in: 0..<3, using: &rng) == 0 { layer.toggle(step) }
            return layer
        }
    }
}

/// Plays either the metronome (1 or 2 full rhythms) or the builder's pattern (up to 4 layers).
/// BPM counts the first layer's steps. Polyrhythm: all layers share one bar. Polymeter: all layers
/// share the beat length, so each goes round at its own speed and they line up every `alignBeats`.
@Observable
final class MetronomeEngine {
    enum Source { case metronome, builder }

    struct Run: Equatable {
        let start: Date
        let end: Date
        let bpm: Int
        let rhythms: String
    }

    static let maxLayers = 4
    /// One engine for the app, so intents from widgets and Siri reach the same metronome.
    static let shared = MetronomeEngine()

    var bpm = 100.0 { didSet { push() } }
    var source = Source.metronome { didSet { push() } }
    var polyrhythm = MetronomeEngine.demo { didSet { push() } }
    var rhythms = [Layer(steps: 4, sound: .wood), Layer(steps: 3, sound: .beep)] { didSet { push() } }
    var layers = MetronomeEngine.savedLayers() {
        didSet {
            push()
            if !Self.demo { UserDefaults.standard.set(try? JSONEncoder().encode(layers), forKey: "builderLayers") }
        }
    }
    var accents = true { didSet { push() } }
    var polymeter = !MetronomeEngine.demo && UserDefaults.standard.bool(forKey: "polymeter") {
        didSet { if !Self.demo { UserDefaults.standard.set(polymeter, forKey: "polymeter") }; push() }
    }
    /// Clicks per beat of the first rhythm (1 = none, 2 = eighths, 3 = triplets, 4 = sixteenths).
    var subdivision = 1 { didSet { push() } }
    /// One bar of clicks on the main beat before the pattern starts.
    var countIn = false { didSet { push() } }
    var gap = Gap() { didSet { push() } }
    var trainer = Trainer() { didSet { push() } }
    private(set) var isPlaying = false

    /// Silent bars: play `play` bars, then mute `mute` bars, to test your own timing.
    struct Gap: Codable, Equatable { var on = false, play = 2, mute = 2 }
    /// Speed trainer: add `step` BPM every `every` bars, up to `target`.
    struct Trainer: Codable, Equatable { var on = false, step = 5.0, every = 4, target = 160.0 }

    /// What the audio thread is doing right now (the trainer changes the tempo as it plays).
    struct Live: Equatable { var bpm: Double, bar: Int, muted: Bool, countingIn: Bool }

    func live() -> Live? {
        guard isPlaying else { return nil }
        let s = renderer.snapshot()
        return Live(bpm: s.bpm > 0 ? s.bpm : bpm, bar: s.bar, muted: s.muted, countingIn: s.bar < 0)
    }

    /// Called with every finished run (stop, interruption, quit).
    @ObservationIgnored var onFinish: ((Run) -> Void)?

    var activeLayers: [Layer] {
        switch source {
        case .metronome: polyrhythm ? rhythms : [rhythms[0]]
        case .builder: layers
        }
    }
    var barSeconds: Double { Double(activeLayers[0].steps) * 60 / bpm }

    /// Polymeter: beats until every layer is back on beat 1 together (the LCM of the beat counts).
    static func alignBeats(_ layers: [Layer]) -> Int {
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        return layers.map(\.steps).reduce(1) { $0 / gcd($0, $1) * $1 }
    }
    var rhythmLabel: String { activeLayers.map { String($0.steps) }.joined(separator: ":") }

    func isPlaying(_ s: Source) -> Bool { isPlaying && source == s }

    private let engine = AVAudioEngine()
    private let renderer: ClickRenderer
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var latency: TimeInterval = 0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        renderer = ClickRenderer(sampleRate: rate > 0 ? rate : 48_000)
        let node = renderer.makeNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: renderer.format)
        push()
        observe()
    }

    /// Play/stop button for one screen: stops if that screen is playing, otherwise plays it
    /// (switching over live if the other screen was playing).
    func toggle(_ s: Source) {
        if isPlaying(s) {
            stop()
        } else {
            source = s
            start()
        }
    }

    func start() {
        guard !isPlaying else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        #endif
        renderer.reset()
        do { try engine.start() } catch { return }
        latency = engine.outputNode.presentationLatency
        isPlaying = true
        startedAt = .now
        #if os(iOS)
        PlaybackActivity.start(bpm: Int(bpm.rounded()), rhythm: rhythmLabel)
        #endif
    }

    func stop() {
        guard isPlaying else { return }
        engine.stop()
        isPlaying = false
        #if os(iOS)
        PlaybackActivity.end()
        #endif
        if let startedAt {
            onFinish?(Run(start: startedAt, end: .now, bpm: Int(bpm.rounded()), rhythms: rhythmLabel))
        }
        startedAt = nil
    }

    /// Bar phase (0..<1) that is audible at `date`; see `barPosition`.
    func barPhase(at date: Date, offset: TimeInterval = 0) -> Double? {
        barPosition(at: date, offset: offset).map { $0 - $0.rounded(.down) }
    }

    /// Bars of rhythm 1 played so far (negative during the count-in), audible at `date`, from the
    /// audio render clock. nil when stopped or before the first click reaches the speaker.
    /// `offset` is the user's visual calibration (seconds, positive = later visuals).
    func barPosition(at date: Date, offset: TimeInterval = 0) -> Double? {
        guard isPlaying else { return nil }
        let s = renderer.snapshot()
        guard s.firstHost != 0 else { return nil }
        let now = AVAudioTime.seconds(forHostTime: mach_absolute_time()) + date.timeIntervalSinceNow
        let audible = now - latency - offset
        guard audible >= AVAudioTime.seconds(forHostTime: s.firstHost) else { return nil }
        return Double(s.bar) + s.phase + (audible - AVAudioTime.seconds(forHostTime: s.hostTime)) * s.phasePerSecond
    }

    private func push() {
        var p = Self.params(activeLayers, bpm: bpm, accents: accents, subdivision: subdivision)
        p.polymeter = polymeter
        p.countIn = countIn
        if gap.on { p.playBars = max(1, gap.play); p.muteBars = max(1, gap.mute) }
        if trainer.on { p.trainerStep = trainer.step; p.trainerEvery = max(1, trainer.every); p.trainerTarget = trainer.target }
        renderer.update(p)
        #if os(iOS)
        if isPlaying { PlaybackActivity.update(bpm: Int(bpm.rounded()), rhythm: rhythmLabel) }
        #endif
    }

    /// Renderer settings for a pattern (shared with the video export's offline render).
    static func params(_ layers: [Layer], bpm: Double, accents: Bool, subdivision: Int) -> ClickRenderer.Params {
        var p = ClickRenderer.Params(bpm: bpm, accentOn: accents, subdivision: subdivision)
        let active = layers.prefix(maxLayers)
        p.count = active.count
        for (i, layer) in active.enumerated() {
            p.steps[i] = layer.steps
            p.masks[i] = layer.active
            p.accents[i] = layer.accents
            p.sounds[i] = layer.sound.rawValue
        }
        return p
    }

    /// README screenshots: a fixed demo pattern (4:3 metronome, 3-layer builder); the saved one is untouched.
    #if DEBUG
    private static let demo = ScreenshotMode.isOn
    #else
    private static let demo = false
    #endif

    private static func savedLayers() -> [Layer] {
        if demo {
            return [Layer(steps: 4, sound: .wood), Layer(steps: 3, sound: .beep),
                    Layer(steps: 5, sound: .bell, active: 0b10101, accents: 0)]
        }
        if let data = UserDefaults.standard.data(forKey: "builderLayers"),
           let layers = try? JSONDecoder().decode([Layer].self, from: data), !layers.isEmpty {
            return layers
        }
        return [Layer(steps: 4, sound: .wood), Layer(steps: 3, sound: .beep)]
    }

    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, isPlaying else { return }
            do {
                try engine.start()
                latency = engine.outputNode.presentationLatency
            } catch {
                stop()
            }
        })
        #if os(iOS)
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            self?.stop()
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            self?.stop()  // headphones unplugged: don't blast the speaker
        })
        #endif
    }
}

/// Sample-accurate click synth. `render` runs on the audio thread: no allocation and no
/// blocking locks there. The main thread talks to it through `update`, `snapshot` and `reset`.
final class ClickRenderer: @unchecked Sendable {
    struct Params: Sendable {
        var bpm = 100.0
        var count = 1
        var steps = SIMD4(4, 3, 1, 1)
        var masks = SIMD4<UInt32>(repeating: .max)
        var sounds = SIMD4(1, 0, 0, 0)
        var accents = SIMD4<UInt32>(repeating: 1)
        var accentOn = true
        var subdivision = 1
        var countIn = false
        var polymeter = false
        var playBars = 0, muteBars = 0                                  // silent bars; 0 = off
        var trainerStep = 0.0, trainerEvery = 4, trainerTarget = 0.0     // speed trainer; step 0 = off
    }

    struct Snapshot: Sendable {
        var firstHost: UInt64 = 0
        var hostTime: UInt64 = 0
        var phase = 0.0
        var phasePerSecond = 0.0
        var bpm = 0.0
        var bar = 0       // pattern bar; -1 during the count-in
        var muted = false
    }

    private struct Shared: Sendable {
        var params = Params()
        var version = 0
        var snapshot = Snapshot()
    }

    let sampleRate: Double
    let format: AVAudioFormat
    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    /// Each sound twice: normal, then the high (accented) version a fifth up. 2 × sounds × clickLength.
    private let clicks: UnsafeMutablePointer<Float>
    private static let soundCount = ClickSound.allCases.count
    private let clickLength: Int

    // Audio-thread state. Touched by the main thread only in `reset`, while the engine is stopped.
    private var params = Params()
    private var version = -1
    private var phase = 0.0
    private var wrapped = false
    private var firstHost: UInt64 = 0
    private var bar = 0  // bars since start, count-in included
    private var lastBeat = SIMD4(repeating: -1)
    private var lastSub = -1
    private var voicePos: SIMD4<Int>
    private var voiceSound = SIMD4(repeating: 0)
    private var voiceGain = SIMD4<Float>(repeating: 0)
    private var subPos: Int
    private var subSound = 0
    private var subGain: Float = 0

    private var patternBar: Int { bar - (params.countIn ? 1 : 0) }
    private var countingIn: Bool { patternBar < 0 }
    private var muted: Bool {
        params.muteBars > 0 && patternBar >= 0 && patternBar % (params.playBars + params.muteBars) >= params.playBars
    }
    /// The trainer's tempo is a function of the bar number, so it needs no state of its own.
    private var currentBPM: Double {
        guard params.trainerStep > 0, patternBar > 0 else { return params.bpm }
        let raised = params.bpm + params.trainerStep * Double(patternBar / params.trainerEvery)
        return min(raised, max(params.trainerTarget, params.bpm), 300)
    }
    private var phasePerSecond: Double { currentBPM / (60 * Double(params.steps[0])) }

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        clickLength = Int(sampleRate * 0.08)
        clicks = .allocate(capacity: 2 * Self.soundCount * clickLength)
        voicePos = SIMD4(repeating: clickLength)
        subPos = clickLength
        for high in [false, true] {
            for sound in ClickSound.allCases {
                let base = clicks + ((high ? Self.soundCount : 0) + sound.rawValue) * clickLength
                let fadeStart = clickLength * 9 / 10
                for i in 0..<clickLength {
                    let fade = i < fadeStart ? 1 : Double(clickLength - i) / Double(clickLength - fadeStart)
                    let t = Double(i) / sampleRate * (high ? 1.5 : 1)  // high beat: the same sound a fifth up
                    base[i] = Float(Self.sample(sound, at: t) * fade)
                }
            }
        }
    }

    deinit { clicks.deallocate() }

    private static func sample(_ sound: ClickSound, at t: Double) -> Double {
        let w = 2 * Double.pi * t
        switch sound {
        case .beep: return 0.6 * sin(w * 1760) * exp(-t / 0.012)
        case .wood: return 0.5 * (sin(w * 1150) + 0.4 * sin(w * 2830)) * exp(-t / 0.007)
        case .click: return 0.6 * Double.random(in: -1...1) * exp(-t / 0.0025)
        case .bell: return 0.3 * (sin(w * 587) + sin(w * 845)) * exp(-t / 0.03)
        case .rim: return 0.45 * sin(w * 1700) * exp(-t / 0.004) + 0.35 * Double.random(in: -1...1) * exp(-t / 0.002)
        case .clave: return 0.6 * sin(w * 2500) * exp(-t / 0.02)
        case .hihat: return 0.35 * Double.random(in: -1...1) * exp(-t / 0.018)
        case .cowbell: return 0.22 * (sin(w * 540) + sin(w * 800)).clamped(0.9) * exp(-t / 0.06)
        case .kick:  // pitch drops from ~150 Hz to 50 Hz
            let tau = 0.02
            return 0.9 * sin(2 * .pi * (50 * t + 100 * tau * (1 - exp(-t / tau)))) * exp(-t / 0.07)
        }
    }

    func makeNode() -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { [self] isSilence, timestamp, frameCount, bufferList in
            let ts = timestamp.pointee
            let host = ts.mFlags.contains(.hostTimeValid) ? ts.mHostTime : mach_absolute_time()
            guard let data = bufferList.pointee.mBuffers.mData else { return noErr }  // mono: one buffer
            render(frames: Int(frameCount), into: data.assumingMemoryBound(to: Float.self), hostTime: host)
            isSilence.pointee = false
            return noErr
        }
    }

    func update(_ params: Params) {
        shared.withLock {
            $0.params = params
            $0.version &+= 1
        }
    }

    func snapshot() -> Snapshot { shared.withLock { $0.snapshot } }

    /// Rewind to the start of a bar. Call only while the engine is stopped.
    func reset() {
        version = -1
        phase = 0
        wrapped = false
        firstHost = 0
        bar = 0
        lastBeat = SIMD4(repeating: -1)
        lastSub = -1
        voicePos = SIMD4(repeating: clickLength)
        subPos = clickLength
        shared.withLock { $0.snapshot = Snapshot() }
    }

    /// `hostTime` is when the first frame of this buffer goes to the output hardware.
    func render(frames: Int, into out: UnsafeMutablePointer<Float>, hostTime: UInt64) {
        let starting = firstHost == 0
        if starting { firstHost = hostTime }
        // Try-lock: if the main thread holds it, keep the old params for one more buffer.
        shared.withLockIfAvailable { [self] s in
            if s.version != version {
                version = s.version
                params = s.params
                // Mid-run changes must not fire a click on their own: line up with the current beat.
                if !starting {
                    for r in 0..<4 { lastBeat[r] = Int(phase * Double(params.steps[r])) }
                    lastSub = Int(phase * Double(params.steps[0] * max(1, params.subdivision)))
                }
            }
            s.snapshot = Snapshot(firstHost: firstHost, hostTime: hostTime, phase: phase, phasePerSecond: phasePerSecond,
                                  bpm: currentBPM, bar: patternBar, muted: muted)
        }

        var increment = phasePerSecond / sampleRate
        for f in 0..<frames {
            let countIn = countingIn, silent = muted
            // Polymeter: a beat of rhythm 1 is a beat of every layer; each counts its own cycle.
            let pulse = Int(phase * Double(params.steps[0]))
            let newPulse = pulse != lastBeat[0] || wrapped
            for r in 0..<params.count {
                var beat = Int(phase * Double(params.steps[r]))
                if params.polymeter {
                    guard newPulse else { continue }
                    let n = params.steps[r]
                    beat = ((patternBar * params.steps[0] + pulse) % n + n) % n
                } else {
                    guard beat != lastBeat[r] || wrapped else { continue }
                }
                lastBeat[r] = r == 0 ? pulse : beat
                let bit: UInt32 = 1 << UInt32(beat)
                if countIn {  // every beat of rhythm 1, nothing else
                    guard r == 0 else { continue }
                    voicePos[r] = 0
                    voiceSound[r] = ClickSound.click.rawValue + (beat == 0 ? Self.soundCount : 0)
                    voiceGain[r] = beat == 0 ? 1 : 0.6
                    continue
                }
                guard !silent, params.masks[r] & bit != 0 else { continue }
                // High beats play the high version of the sound, a little louder.
                let high = params.accentOn && params.accents[r] & bit != 0
                voicePos[r] = 0
                voiceSound[r] = params.sounds[r] + (high ? Self.soundCount : 0)
                voiceGain[r] = (high ? 1 : params.accentOn ? 0.7 : 0.8) * (r == 0 ? 1 : 0.8)
            }
            if params.subdivision > 1 {  // quiet clicks between the beats of rhythm 1
                let sub = Int(phase * Double(params.steps[0] * params.subdivision))
                if sub != lastSub || wrapped {
                    lastSub = sub
                    if sub % params.subdivision != 0, !silent, !countIn {
                        subPos = 0
                        subSound = params.sounds[0]
                        subGain = 0.3
                    }
                }
            }
            var sample: Float = 0
            for r in 0..<4 where voicePos[r] < clickLength {
                sample += clicks[voiceSound[r] * clickLength + voicePos[r]] * voiceGain[r]
                voicePos[r] += 1
            }
            if subPos < clickLength {
                sample += clicks[subSound * clickLength + subPos] * subGain
                subPos += 1
            }
            out[f] = max(-1, min(1, sample))
            phase += increment
            wrapped = phase >= 1
            if wrapped {
                phase -= 1
                bar += 1
                increment = phasePerSecond / sampleRate  // the trainer may have changed the tempo
            }
        }
    }
}

private extension Double {
    func clamped(_ limit: Double) -> Double { Swift.max(-limit, Swift.min(limit, self)) }
}
