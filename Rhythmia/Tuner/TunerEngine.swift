import AVFoundation
import Observation
#if os(macOS)
import CoreAudio
#endif

struct InputDevice: Identifiable, Hashable {
    /// Core Audio device UID on macOS, port UID on iOS. Stable across launches.
    let id: String
    let name: String
}

@Observable
final class TunerEngine {
    enum Status: Equatable { case idle, starting, running, denied, unavailable }

    private(set) var status = Status.idle
    /// Median of the last few detections; nil when nothing pitched is heard.
    private(set) var frequency: Double?
    /// Microphones and interfaces the tuner can listen to. On iOS the list fills once the mic has started.
    private(set) var inputs: [InputDevice] = []
    /// nil = system default. Saved between launches; changing it restarts a running tuner.
    var selectedInputID: String? = UserDefaults.standard.string(forKey: "tunerInput") {
        didSet {
            UserDefaults.standard.set(selectedInputID, forKey: "tunerInput")
            if selectedInputID != oldValue, status == .running || status == .starting { restart() }
        }
    }

    /// A fresh engine per start, so a newly chosen device's format is picked up cleanly.
    @ObservationIgnored private var engine = AVAudioEngine()
    @ObservationIgnored private var tapInstalled = false
    @ObservationIgnored private var startID = 0
    @ObservationIgnored private var recent: [Double] = []
    @ObservationIgnored private var lastPitch = Date.distantPast
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    #if os(macOS)
    @ObservationIgnored private var deviceIDs: [String: AudioDeviceID] = [:]
    #endif

    init() {
        let center = NotificationCenter.default
        // Route or device change: the input format may differ, so rebuild the tap.
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            guard let self, note.object as AnyObject? === engine, status == .running else { return }
            restart()
        })
        #if os(iOS)
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshInputs()
        })
        #else
        refreshInputs()
        var address = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.refreshInputs()  // a device was plugged in or removed
        }
        #endif
    }

    func start() async {
        guard status != .starting, status != .running else { return }
        #if DEBUG
        if ScreenshotMode.isOn {  // README shots: a steady A2, 3 cents sharp (in tune), without the mic
            status = .running
            frequency = 110 * pow(2, 3.0 / 1200)
            return
        }
        #endif
        status = .starting
        startID += 1
        let id = startID
        guard await AVAudioApplication.requestRecordPermission() else {
            status = .denied
            return
        }
        guard status == .starting, id == startID else { return }  // stopped or restarted while the prompt was up

        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
            refreshInputs()
            try session.setPreferredInput(session.availableInputs?.first { $0.uid == selectedInputID })
        } catch {
            status = .unavailable
            return
        }
        #endif

        engine = AVAudioEngine()
        let input = engine.inputNode
        #if os(macOS)
        // Point the input unit at the chosen device; an unplugged choice falls back to the default.
        if let uid = selectedInputID, var device = deviceIDs[uid], let unit = input.audioUnit {
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        #endif
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            status = .unavailable
            return
        }
        input.installTap(onBus: 0, bufferSize: 2048, format: format, block: Self.makeTap(sampleRate: format.sampleRate) { [weak self] f in
            self?.receive(f)
        })
        tapInstalled = true
        do {
            try engine.start()
        } catch {
            stop()
            status = .unavailable
        }
    }

    func stop() {
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        engine.stop()
        #if os(iOS)
        if status == .running || status == .starting {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
        status = .idle
        frequency = nil
        recent = []
    }

    private func restart() {
        stop()
        Task { await start() }
    }

    private func refreshInputs() {
        #if os(iOS)
        inputs = (AVAudioSession.sharedInstance().availableInputs ?? []).map { InputDevice(id: $0.uid, name: $0.portName) }
        #else
        let devices = Self.macInputDevices()
        deviceIDs = Dictionary(devices.map { ($0.device.id, $0.id) }, uniquingKeysWith: { a, _ in a })
        inputs = devices.map(\.device)
        #endif
    }

    #if os(macOS)
    /// Every Core Audio device with at least one input channel.
    static func macInputDevices() -> [(device: InputDevice, id: AudioDeviceID)] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard inputChannels(id) > 0,
                  let name = string(id, kAudioObjectPropertyName),
                  let uid = string(id, kAudioDevicePropertyDeviceUID) else { return nil }
            return (InputDevice(id: uid, name: name), id)
        }
    }

    private static func inputChannels(_ id: AudioDeviceID) -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    #endif

    private func receive(_ f: Double?) {
        guard status == .starting || status == .running else { return }  // late buffer after stop
        status = .running
        guard let f else {
            if Date.now.timeIntervalSince(lastPitch) > 0.6 {  // hold the last reading briefly
                frequency = nil
                recent = []
            }
            return
        }
        lastPitch = .now
        recent.append(f)
        if recent.count > 3 { recent.removeFirst() }
        frequency = recent.sorted()[recent.count / 2]
    }

    /// Built in a static context so the block isn't main-actor isolated: taps run on an audio thread.
    private static func makeTap(sampleRate: Double, publish: @escaping (Double?) -> Void) -> AVAudioNodeTapBlock {
        let detector = PitchDetector(sampleRate: sampleRate)
        let window = Window()
        return { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let frames = Int(buffer.frameLength)
            let n = min(frames, window.samples.count)
            window.samples.removeFirst(n)
            window.samples.append(contentsOf: UnsafeBufferPointer(start: channel + (frames - n), count: n))
            let f = detector.pitch(window.samples)
            DispatchQueue.main.async { publish(f) }
        }
    }

    /// Last 4096 input samples (~85 ms at 48 kHz): enough for YIN down to 30 Hz. Touched only by the tap.
    private final class Window: @unchecked Sendable {
        var samples = [Float](repeating: 0, count: 4096)
    }
}
