import Foundation
import AVFoundation

/// Shared: converts arbitrary PCM buffers to 16 kHz mono s16le + RMS level.
final class PCM16Converter {
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true
    )!

    func convert(_ buffer: AVAudioPCMBuffer) -> (data: Data, level: Float)? {
        var level: Float = 0
        if let ch = buffer.floatChannelData?[0] {
            let n = Int(buffer.frameLength)
            if n > 0 {
                var sum: Float = 0
                for i in 0..<n { sum += ch[i] * ch[i] }
                level = min(1.0, sqrtf(sum / Float(n)) * 12)
            }
        }

        if converter == nil || sourceFormat != buffer.format {
            sourceFormat = buffer.format
            converter = AVAudioConverter(from: buffer.format, to: targetFormat)
        }
        guard let converter else { return nil }

        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return nil }

        var fed = false
        var err: NSError?
        let status = converter.convert(to: out, error: &err) { _, outStatus in
            if fed {
                outStatus.pointee = .noDataNow
                return nil
            }
            fed = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, err == nil, out.frameLength > 0,
              let int16Data = out.int16ChannelData?[0] else { return nil }

        let data = Data(bytes: int16Data, count: Int(out.frameLength) * MemoryLayout<Int16>.size)
        return (data, level)
    }
}

/// Хваща микрофона през AVAudioEngine и подава 16 kHz mono PCM s16le chunks.
/// Смята и RMS ниво за визуализацията.
final class AudioCapture {
    private let engine = AVAudioEngine()
    private let converter = PCM16Converter()

    var onChunk: ((Data) -> Void)?
    var onLevel: ((Float) -> Void)?

    private(set) var isRunning = false

    static func requestPermission() async -> Bool {
        await withCheckedContinuation { cont in
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized:
                cont.resume(returning: true)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .audio) { cont.resume(returning: $0) }
            default:
                cont.resume(returning: false)
            }
        }
    }

    func start() throws {
        guard !isRunning else { return }
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0 else {
            throw NSError(domain: "Kazhi", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No audio input format available (microphone?)"])
        }

        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.process(buffer: buffer)
        }
        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
    }

    private func process(buffer: AVAudioPCMBuffer) {
        guard let (data, level) = converter.convert(buffer) else { return }
        onLevel?(level)
        onChunk?(data)
    }
}
