import Foundation

/// One microphone tap's lifetime. Enqueuing a chunk and sealing the recording
/// share a lock so the decoder receives every accepted sample before finish.
public final class CaptureBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var level = 0.0
    private var peak = 0.0
    private var sealed = false
    private let enqueue: (@Sendable ([Float]) -> Void)?

    /// The callback must only enqueue work and never call back into this buffer.
    public init(enqueue: (@Sendable ([Float]) -> Void)? = nil) {
        self.enqueue = enqueue
        samples.reserveCapacity(16_000 * 60)
    }

    public var isFinished: Bool { lock.withLock { sealed } }
    public var currentRMS: Double { lock.withLock { level } }

    public func append(_ chunk: [Float], rms: Double) {
        lock.withLock {
            guard !sealed else { return }
            level = rms
            peak = max(peak, rms)
            samples.append(contentsOf: chunk)
            enqueue?(chunk)
        }
    }

    public func pending(from start: Int) -> [Float] {
        lock.withLock { start < samples.count ? Array(samples[start...]) : [] }
    }

    public func finish() -> (samples: [Float], peak: Double) {
        lock.withLock {
            sealed = true
            defer { samples = []; level = 0; peak = 0 }
            return (samples, peak)
        }
    }
}
