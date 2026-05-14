import AVFoundation
import Foundation

protocol AudioCaptureEngineDelegate: AnyObject {
    func audioCaptureEngine(_ engine: AudioCaptureEngine, didCapturePCM16 data: Data)
    func audioCaptureEngine(_ engine: AudioCaptureEngine, didFail error: Error)
}

final class AudioCaptureEngine {
    weak var delegate: AudioCaptureEngineDelegate?

    private let engine = AVAudioEngine()
    private var settings: AppSettings
    private var silenceDeadline = Date.distantPast
    private let outputSampleRate: Double = 16_000

    init(settings: AppSettings) {
        self.settings = settings
    }

    func update(settings: AppSettings) {
        self.settings = settings
    }

    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    func start() throws {
        if engine.isRunning { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, time in
            guard let self else { return }
            do {
                if let data = try self.convertToPCM16(buffer: buffer, inputFormat: format, time: time) {
                    self.delegate?.audioCaptureEngine(self, didCapturePCM16: data)
                }
            } catch {
                self.delegate?.audioCaptureEngine(self, didFail: error)
            }
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func convertToPCM16(buffer: AVAudioPCMBuffer, inputFormat: AVAudioFormat, time: AVAudioTime) throws -> Data? {
        guard let channel = buffer.floatChannelData?[0] else { return nil }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return nil }

        var mono = [Float](repeating: 0, count: frameCount)
        let channelCount = max(1, Int(inputFormat.channelCount))
        for channelIndex in 0..<channelCount {
            guard let source = buffer.floatChannelData?[channelIndex] else { continue }
            for frame in 0..<frameCount {
                mono[frame] += source[frame] / Float(channelCount)
            }
        }

        let rms = sqrt(mono.reduce(Float(0)) { $0 + ($1 * $1) } / Float(frameCount))
        let now = Date()
        if rms >= settings.vadThreshold {
            silenceDeadline = now.addingTimeInterval(Double(settings.vadHangoverMilliseconds) / 1000.0)
        } else if now > silenceDeadline {
            return nil
        }

        let inputRate = inputFormat.sampleRate
        let outputFrames = max(1, Int(Double(frameCount) * outputSampleRate / inputRate))
        var data = Data(capacity: outputFrames * MemoryLayout<Int16>.size)
        for outputFrame in 0..<outputFrames {
            let sourcePosition = Double(outputFrame) * inputRate / outputSampleRate
            let lower = min(frameCount - 1, Int(sourcePosition))
            let upper = min(frameCount - 1, lower + 1)
            let fraction = Float(sourcePosition - Double(lower))
            let sample = mono[lower] + (mono[upper] - mono[lower]) * fraction
            let scaled = sample * Float(Int16.max)
            let bounded = max(Float(Int16.min), min(Float(Int16.max), scaled))
            var clamped = Int16(bounded)
            data.append(Data(bytes: &clamped, count: MemoryLayout<Int16>.size))
        }
        _ = channel
        return data
    }
}
