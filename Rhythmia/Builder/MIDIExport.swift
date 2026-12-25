import SwiftUI
import UniformTypeIdentifiers

/// Standard MIDI file (format 0) of the builder pattern on the GM drum channel.
/// Layer 1's steps are quarter notes, like BPM; other layers split the same bar evenly, or in a
/// polymeter are quarter notes too, each layer cycling through its own beats.
enum MIDIExport {
    static let ppq = 480

    /// GM percussion note per click sound.
    static func note(_ sound: ClickSound) -> UInt8 {
        switch sound {
        case .wood: 76   // hi wood block
        case .click: 37  // side stick
        case .beep: 56   // cowbell
        case .bell: 81   // open triangle
        case .rim: 37    // side stick
        case .clave: 75
        case .hihat: 42  // closed hi-hat
        case .cowbell: 56
        case .kick: 36   // bass drum 1
        }
    }

    static func data(layers: [Layer], bpm: Double, bars: Int = 4, accent: Bool = true, polymeter: Bool = false) -> Data {
        guard let first = layers.first else { return Data() }
        let barTicks = first.steps * ppq
        var events: [(tick: Int, bytes: [UInt8])] = []
        func add(_ layer: Layer, _ i: Int, _ step: Int, at tick: Int) {
            guard layer.plays(step) else { return }
            let velocity: UInt8 = accent && layer.accented(step) ? 120 : (i == 0 ? 100 : 90)
            events.append((tick, [0x99, note(layer.sound), velocity]))
            events.append((tick + ppq / 8, [0x89, note(layer.sound), 0]))
        }
        for (i, layer) in layers.enumerated() {
            if polymeter {
                for beat in 0..<bars * first.steps { add(layer, i, beat % layer.steps, at: beat * ppq) }
            } else {
                for bar in 0..<bars {
                    for step in 0..<layer.steps { add(layer, i, step, at: bar * barTicks + (step * barTicks + layer.steps / 2) / layer.steps) }
                }
            }
        }
        // Note-offs before note-ons at the same tick, so repeated notes aren't cut.
        events.sort { ($0.tick, $0.bytes[0]) < ($1.tick, $1.bytes[0]) }

        let tempo = Int((60_000_000 / bpm).rounded())
        var track: [UInt8] = []
        track += [0, 0xFF, 0x51, 3, UInt8(tempo >> 16 & 0xFF), UInt8(tempo >> 8 & 0xFF), UInt8(tempo & 0xFF)]
        track += [0, 0xFF, 0x58, 4, UInt8(min(first.steps, 255)), 2, 24, 8]  // n/4
        var last = 0
        for e in events {
            track += varLength(e.tick - last) + e.bytes
            last = e.tick
        }
        track += varLength(bars * barTicks - last) + [0xFF, 0x2F, 0]

        var file: [UInt8] = Array("MThd".utf8) + be32(6) + [0, 0, 0, 1] + be16(ppq)
        file += Array("MTrk".utf8) + be32(track.count) + track
        return Data(file)
    }

    private static func varLength(_ value: Int) -> [UInt8] {
        var v = max(0, value), bytes = [UInt8(v & 0x7F)]
        while v > 0x7F {
            v >>= 7
            bytes.insert(UInt8(v & 0x7F) | 0x80, at: 0)
        }
        return bytes
    }

    private static func be32(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(v >> $0 & 0xFF) } }
    private static func be16(_ v: Int) -> [UInt8] { [8, 0].map { UInt8(v >> $0 & 0xFF) } }
}

struct MIDIDocument: FileDocument {
    static let readableContentTypes = [UTType.midi]
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
