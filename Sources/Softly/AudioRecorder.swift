import AVFoundation
import DictationCore

enum RecorderError: Error {
    case noInputDevice
    case converterUnavailable
}

/// Captures the default input, converts to 16 kHz mono Float32 for Whisper,
/// and publishes a live RMS level for the waveform. Audio stays in memory only.
@MainActor
final class AudioRecorder {
    var onInterrupted: () -> Void = {}
    private let queue = DispatchQueue(label: "softly.microphone", qos: .userInteractive)
    private let device = MicrophoneEngine()
    private var capture: CaptureBuffer?

    /// Resolve the default input while the model loads. No tap is installed
    /// and the engine stays stopped until the user actually dictates.
    func warmUp() {
        guard capture == nil, Settings.microphone.isEmpty else { return }
        queue.async { [device] in device.prime() }
    }

    var currentRMS: Double { capture?.currentRMS ?? 0 }

    func pending(from start: Int) -> [Float] {
        capture?.pending(from: start) ?? []
    }

    func start(enqueue: (@Sendable ([Float]) -> Void)? = nil,
               ready: @escaping @MainActor @Sendable (Bool) -> Void) {
        let capture = CaptureBuffer(enqueue: enqueue)
        self.capture = capture
        let uid = Settings.microphone
        queue.async { [weak self, device] in
            guard !capture.isFinished else { return }
            let success: Bool
            do {
                try device.start(uid: uid, capture: capture) { [weak self] in
                    guard let self, self.capture === capture else { return }
                    self.onInterrupted()
                }
                success = true
            } catch {
                device.reset()
                success = false
            }
            DispatchQueue.main.async { [weak self] in
                guard self?.capture === capture else { return }
                ready(success)
            }
        }
    }

    /// Seal immediately, even if the device is still opening. A later press
    /// always queues its start behind this stop and owns a separate buffer.
    @discardableResult
    func stop(onCaptured: ((Int, Double) -> Void)? = nil) -> (samples: [Float], peak: Double) {
        let result = capture?.finish() ?? (samples: [Float](), peak: 0.0)
        capture = nil
        queue.async { [device] in device.stop() }
        onCaptured?(result.samples.count, result.peak)
        return result
    }
}

/// Only the recorder's serial queue touches the engine and observer.
/// The audio tap owns its converter and writes to a locked per-press buffer.
private final class MicrophoneEngine: @unchecked Sendable {
    private var engine = AVAudioEngine()
    private var configObserver: NSObjectProtocol?
    private let whisperFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false
    )!

    private var cachedInput: AudioDeviceID?

    private func defaultInput() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout.size(ofValue: id))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                         0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    func prime() {
        guard cachedInput == nil, let id = defaultInput() else { return }
        let format = engine.inputNode.outputFormat(forBus: 0)
        if format.sampleRate > 0, format.channelCount > 0 { cachedInput = id }
        else { reset() }
    }

    func reset() {
        stop()
        cachedInput = nil
        engine = AVAudioEngine()
    }

    func start(uid: String, capture: CaptureBuffer,
               interrupted: @escaping @MainActor @Sendable () -> Void) throws {
        // A selected microphone may have disappeared or been replaced.
        // Only reuse an idle engine for the same system default.
        let current = uid.isEmpty ? defaultInput() : nil
        if cachedInput != current || current == nil { engine = AVAudioEngine() }
        cachedInput = current
        let input = engine.inputNode
        // A microphone picked in the window; otherwise the system default.
        if let device = Microphones.device(uid: uid), let unit = input.audioUnit {
            var id = device.id
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noInputDevice }
        guard let converter = AVAudioConverter(from: format, to: whisperFormat) else {
            throw RecorderError.converterUnavailable
        }
        guard !capture.isFinished else { return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.process(buffer, converter: converter, capture: capture)
        }
        do {
            guard !capture.isFinished else {
                input.removeTap(onBus: 0)
                return
            }
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { _ in DispatchQueue.main.async { interrupted() } }
    }

    func stop() {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    private func process(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter, capture: CaptureBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        let rms = rootMeanSquare(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
        let ratio = whisperFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: whisperFormat, frameCapacity: capacity) else { return }
        let feed = OneShotInput(buffer)
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in feed.next(status) }
        guard error == nil, let data = out.floatChannelData else { return }
        let chunk = UnsafeBufferPointer(start: data[0], count: Int(out.frameLength))
        capture.append(Array(chunk), rms: rms)
    }
}

/// Supplies one buffer to AVAudioConverter, then reports "no data for now"
/// so the converter keeps its resampler state for the next buffer.
private final class OneShotInput: @unchecked Sendable {
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }

    func next(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        guard let buffer else {
            status.pointee = .noDataNow
            return nil
        }
        self.buffer = nil
        status.pointee = .haveData
        return buffer
    }
}
