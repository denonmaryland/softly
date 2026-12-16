import DictationCore
import Foundation
import TranscribeCpp

/// The Instant model: NVIDIA Parakeet Unified (English, 0.6B) through
/// transcribe.cpp on Metal, decoded while you talk, with Silero VAD keeping
/// silence out of the stream. The pipeline T3 Code's dictation runs (see
/// SpeechGate), and the same one as the Linux plugin's softly-speech.
///
/// Every call runs on one serial queue: the library is single-threaded per
/// session. DictationEngine feeds audio as it is captured and asks for the
/// text when the key is released; only the last fraction of a second is left
/// to decode by then.
final class InstantTranscriber: SpeechBackend, @unchecked Sendable {
    static let modelFile = SpeechModel.File(
        name: "parakeet-unified-en-0.6b-Q8_0.gguf",
        sha256: "4b50b6dd862bf6e346929aaf4f5eaacec003bfa3f56462d6c874b41ef2f38795", sizeMB: 698,
        source: URL(string: "https://huggingface.co/handy-computer/parakeet-unified-en-0.6b-gguf/resolve/7e948f21b7bdbac698d3318db9d350f1096f3b6c/parakeet-unified-en-0.6b-Q8_0.gguf"))
    static let vadFile = SpeechModel.File(
        name: "silero-vad-v6.2-F32.gguf",
        sha256: "0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6", sizeMB: 1,
        source: URL(string: "https://huggingface.co/handy-computer/silero-vad-v6.2-gguf/resolve/97bbd75179f535e4708bccdf61e9278b8b60dfc7/silero-vad-v6.2-F32.gguf"))

    private let queue = DispatchQueue(label: "softly.instant", qos: .userInitiated)
    private var model: Model?
    private var vadModel: Model?
    private var vad: VadSession?
    private var threads: Int32 = 4

    // One dictation at a time.
    private var session: Session?
    private var stream: TranscribeCpp.Stream?
    private var gate = SpeechGate()
    private var options = RunOptions()
    private var useVad = false
    private var heard = false
    private var failure: Error?
    /// Bumped by begin and cancel; work queued for an older dictation is dropped.
    private var generation = 0

    /// Backend and device, for `Softly --transcribe` and the log.
    private(set) var backend = ""

    func load(from url: URL, completion: @escaping @Sendable (Transcriber.Status) -> Void) {
        queue.async { [self] in
            let modelURL = SpeechModel.url(of: Self.modelFile)
            guard FileManager.default.fileExists(atPath: modelURL.path) else {
                completion(.missingModel)
                return
            }
            do {
                if model == nil {
                    let loaded = try Model(path: modelURL.path, options: ModelOptions(backend: .auto))
                    let cores = ProcessInfo.processInfo.activeProcessorCount
                    threads = Int32(min(cores, max(2, cores / 2)))
                    // The first pass compiles the Metal pipelines; pay that now, not on the first dictation.
                    let warm = try loaded.session(SessionOptions(nThreads: threads))
                    _ = try warm.run([Float](repeating: 0, count: SpeechGate.rate))
                    model = loaded
                    backend = loaded.backend
                }
                if vad == nil { loadVad() }
                // The cleanup model: downloaded once (~30 MB, checksummed) and warmed in the background.
                if Settings.cleanUpSpeech { T3Cleanup.shared.prepare() }
                completion(.ready)
            } catch {
                NSLog("Softly Instant: model failed to load: \(error)")
                completion(.failed)
            }
        }
    }

    private func loadVad() {
        let url = SpeechModel.url(of: Self.vadFile)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let loaded = try Model(path: url.path, options: ModelOptions(backend: .cpu))
            let info = try loaded.vadInfo
            guard info.sampleRate == 16_000, info.frameSamples == 512 else { return }
            vad = try loaded.vadSession(threads: 1)
            vadModel = loaded
        } catch {
            NSLog("Softly Instant: Silero unavailable, keeping silence: \(error)")
        }
    }

    func unload() {
        queue.async { [self] in
            closeStream()
            vad = nil
            vadModel = nil
            model = nil
        }
    }

    /// The command-line check exits immediately. Release Metal resources
    /// before the library tears down its global device at process exit.
    func unloadAndWait() async {
        unload()
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    // MARK: Streaming, used by DictationEngine

    func begin(vocabulary: [String]) {
        queue.async { [self] in
            generation += 1
            closeStream()
            guard let model else { return }
            options = model.supports(.vocabulary) && !vocabulary.isEmpty ? RunOptions(vocabulary: vocabulary) : RunOptions()
            useVad = vad != nil
            gate = SpeechGate(filterSilence: useVad)
            heard = false
            failure = nil
            if useVad { vad?.streamReset() }
            do {
                let session = try model.session(SessionOptions(nThreads: threads))
                self.session = session
                stream = try session.stream(options)
            } catch {
                failure = error
            }
        }
    }

    func feed(_ pcm: [Float]) {
        guard !pcm.isEmpty else { return }
        let samples = pcm.map { $0.isFinite ? max(-1, min(1, $0)) : 0 }
        queue.async { [self] in
            guard failure == nil else { gate.append(samples); return }
            push(samples, final: false)
        }
    }

    /// The text for everything fed since begin; nil when nothing was said.
    func finish(cleanUp: Bool = Settings.cleanUpSpeech, completion: @escaping @Sendable (String?) -> Void) {
        queue.async { [self] in
            let token = generation
            var text: String?
            if failure == nil {
                push([], final: true)
                do {
                    if let stream, heard {
                        try stream.finalize()
                        text = stream.text.full
                    } else if heard == false {
                        text = ""
                    }
                } catch {
                    failure = error
                }
            }
            if failure != nil {
                // Last resort: the whole recording, offline, no VAD.
                NSLog("Softly Instant: stream failed (\(failure!)); transcribing the recording offline")
                text = offline(gate.audio)
            }
            closeStream()
            guard token == generation else { return }
            let heard = Self.finished(text)
            guard let heard, cleanUp else { completion(heard); return }
            Task {
                let cleaned = await Self.cleanedUp(heard)
                completion(cleaned)
            }
        }
    }

    /// T3 Code's pass after transcription: the cleanup model's text when it
    /// answers within its budget (350 ms, more for long text), what Parakeet
    /// heard otherwise. Vocabulary words are protected from deletion.
    static func cleanedUp(_ heard: String) async -> String {
        // A "scratch that" after a full stop is settled before the model reads the
        // text; one mid-sentence is left to the model and backstopped when pasting.
        let heard = Settings.scratchThat ? ScratchThat.apply(heard, midSentence: false) : heard
        guard let cleaned = await T3Cleanup.shared.clean(heard, terms: Settings.vocabulary) else { return heard }
        return finished(cleaned) ?? heard
    }

    /// Cleaned like every engine's text; streaming leaves the last sentence open, so it is closed.
    static func finished(_ text: String?) -> String? {
        guard var text = Transcript.clean([text ?? ""]) else { return nil }
        if let last = text.unicodeScalars.last, CharacterSet.alphanumerics.contains(last) { text += "." }
        return text
    }

    func cancel() {
        queue.async { [self] in
            generation += 1
            closeStream()
        }
    }

    private func push(_ pcm: [Float], final: Bool) {
        gate.append(pcm)
        do {
            if useVad, let vad {
                do {
                    if !pcm.isEmpty {
                        let result = try vad.streamFeed(pcm)
                        try gate.score(firstFrame: Int(result.firstFrame), result.probs)
                    }
                    if final {
                        let result = try vad.streamFlush()
                        try gate.score(firstFrame: Int(result.firstFrame), result.probs)
                    }
                } catch {
                    try replayWithoutVad(error)
                }
            }
            if !useVad { gate.scoreAll(final: final) }
            let voiced = gate.take(final: final)
            guard !voiced.isEmpty else { return }
            heard = true
            if let stream { _ = try stream.feed(voiced) }
        } catch {
            failure = error
        }
    }

    /// Silero failed mid-recording: everything captured, including what it had
    /// held back, goes to a fresh stream without it.
    private func replayWithoutVad(_ error: Error) throws {
        NSLog("Softly Instant: Silero failed mid-recording (\(error)); replaying without it")
        let raw = gate.audio
        useVad = false
        closeStream()
        heard = false
        gate = SpeechGate(filterSilence: false)
        gate.append(raw)
        if let model {
            let session = try model.session(SessionOptions(nThreads: threads))
            self.session = session
            stream = try session.stream(options)
        }
    }

    private func offline(_ pcm: [Float]) -> String? {
        guard let model, !pcm.isEmpty else { return nil }
        do {
            let session = try model.session(SessionOptions(nThreads: threads))
            return try session.run(pcm, options: options).text
        } catch {
            NSLog("Softly Instant: offline pass failed: \(error)")
            return nil
        }
    }

    private func closeStream() {
        _ = stream?.reset()
        stream = nil
        session = nil
    }

    // MARK: SpeechBackend (one clip, offline): `Softly --transcribe` and tests

    func transcribe(_ samples: [Float], context: String, completion: @escaping @Sendable (String?) -> Void) {
        queue.async { [self] in
            completion(Self.finished(offline(samples)))
        }
    }

    /// Feeds a recording the way the microphone would (40 ms pieces) and
    /// reports the text and how long the work left after "stop" took.
    func streamTimed(_ samples: [Float], vocabulary: [String]) async -> (text: String?, afterStop: Double) {
        begin(vocabulary: vocabulary)
        let piece = 640
        var at = 0
        while at < samples.count {
            feed(Array(samples[at..<min(samples.count, at + piece)]))
            at += piece
        }
        // Let the queue drain, as it would while the speaker is still talking.
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in queue.async { done.resume() } }
        let start = Date()
        let text: String? = await withCheckedContinuation { done in finish(cleanUp: false) { done.resume(returning: $0) } }
        return (text, Date().timeIntervalSince(start))
    }
}
