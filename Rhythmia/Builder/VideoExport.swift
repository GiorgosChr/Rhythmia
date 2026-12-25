import AVFoundation
import SwiftUI

/// A short square video of the shape playing, with its clicks: 4 bars, 1080×1080, 30 fps.
/// The audio comes from the same click renderer, run offline, so picture and sound line up exactly.
@MainActor
enum VideoExport {
    static let fps = 30
    static let pixels = 1080

    static func make(layers: [Layer], bpm: Double, subdivision: Int, accents: Bool, concentric: Bool, polymeter: Bool = false, bars: Int = 4) async throws -> URL {
        let barSeconds = Double(layers[0].steps) * 60 / bpm
        let seconds = barSeconds * Double(bars)
        let dir = FileManager.default.temporaryDirectory
        let label = layers.map { "\($0.steps)" }.joined(separator: "-")
        let audioURL = dir.appendingPathComponent("rhythmia-audio.caf")
        let videoURL = dir.appendingPathComponent("rhythmia-video.mov")
        let outURL = dir.appendingPathComponent("Rhythmia \(label) at \(Int(bpm)) BPM.mp4")
        for url in [audioURL, videoURL, outURL] { try? FileManager.default.removeItem(at: url) }

        var params = MetronomeEngine.params(layers, bpm: bpm, accents: accents, subdivision: subdivision)
        params.polymeter = polymeter
        try writeAudio(params, seconds: seconds, to: audioURL)
        try await writeVideo(layers: layers, bpm: bpm, concentric: concentric, polymeter: polymeter, barSeconds: barSeconds, seconds: seconds, to: videoURL)
        try await combine(video: videoURL, audio: audioURL, into: outURL)
        return outURL
    }

    private static func writeAudio(_ params: ClickRenderer.Params, seconds: Double, to url: URL) throws {
        let renderer = ClickRenderer(sampleRate: 48_000)
        renderer.update(params)
        renderer.reset()
        let file = try AVAudioFile(forWriting: url, settings: renderer.format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        var left = Int(seconds * 48_000)
        let buffer = AVAudioPCMBuffer(pcmFormat: renderer.format, frameCapacity: 4800)!
        while left > 0 {
            let n = min(4800, left)
            renderer.render(frames: n, into: buffer.floatChannelData![0], hostTime: 1)
            buffer.frameLength = AVAudioFrameCount(n)
            try file.write(from: buffer)
            left -= n
        }
    }

    private static func writeVideo(layers: [Layer], bpm: Double, concentric: Bool, polymeter: Bool, barSeconds: Double, seconds: Double, to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: pixels, AVVideoHeightKey: pixels,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: pixels, kCVPixelBufferHeightKey as String: pixels,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let title = layers.map { "\($0.steps)" }.joined(separator: ":") + " · \(Int(bpm)) BPM"
        for i in 0..<Int(seconds * Double(fps)) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            let t = Double(i) / Double(fps)
            let frame = VideoFrame(layers: layers, concentric: concentric, polymeter: polymeter, phase: t / barSeconds, barSeconds: barSeconds, title: title)
            let renderer = ImageRenderer(content: frame)
            renderer.scale = CGFloat(pixels) / VideoFrame.side
            guard let image = renderer.cgImage, let pool = adaptor.pixelBufferPool, let buffer = pixelBuffer(image, pool: pool) else { continue }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    private static func pixelBuffer(_ image: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let buffer = out else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: pixels, height: pixels, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return buffer
    }

    private static func combine(video: URL, audio: URL, into out: URL) async throws {
        let videoAsset = AVURLAsset(url: video), audioAsset = AVURLAsset(url: audio)
        guard let v = try await videoAsset.loadTracks(withMediaType: .video).first,
              let a = try await audioAsset.loadTracks(withMediaType: .audio).first else { throw CocoaError(.fileReadCorruptFile) }
        let duration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        let composition = AVMutableComposition()
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: v, at: .zero)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, audioDuration)), of: a, at: .zero)
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        export.outputURL = out
        export.outputFileType = .mp4
        await export.export()
        if let error = export.error { throw error }
    }
}

/// One video frame: the shape at `phase` on the app's dark background, with a small title.
private struct VideoFrame: View {
    static let side: CGFloat = 540
    let layers: [Layer]
    let concentric: Bool
    let polymeter: Bool
    let phase: Double
    let barSeconds: Double
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            Canvas { gc, size in
                RhythmCircle.draw(in: &gc, size: size, layers: layers, concentric: concentric, phase: phase, barSeconds: barSeconds, polymeter: polymeter)
            }
            .frame(width: 460, height: 460)
            HStack(spacing: 8) {
                Text("Rhythmia").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Palette.accent)
                Text(title).font(.system(size: 15, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .background(Color(red: 0x1E / 255, green: 0x1E / 255, blue: 0x1E / 255))
        .environment(\.colorScheme, .dark)
    }
}
