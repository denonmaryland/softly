import Foundation

/// Which captured audio reaches a streaming speech model, decided from Silero
/// VAD frame probabilities: silence is held back, speech goes through with a
/// little lead-in and a long tail so words are never clipped.
///
/// The streaming path of T3 Code's createSpeechAudio (apps/server/src/speech/
/// audio.ts, MIT, Copyright (c) 2026 T3 Tools Inc.), with the same constants,
/// as the Linux plugin's speech/speechAudio.mjs runs it.
public struct SpeechGate: Sendable {
    public static let rate = 16_000
    /// Silero v6 scores one probability per 512-sample frame (32 ms).
    public let frame: Int
    /// Frames kept before speech is confirmed (450 ms), so a soft first syllable stays.
    let prefill: Int
    /// Voiced frames in a row that confirm speech (60 ms).
    let onset: Int
    /// Frames kept after the last voiced one (1650 ms): pauses inside a sentence pass.
    let tail: Int
    /// When false every frame passes (Silero unavailable); the stream still decodes as you talk.
    public let filterSilence: Bool

    private var samples: [Float] = []
    private var probs: [Float] = []
    private var keep: [Bool] = []
    private var streamAt = 0
    private var inSpeech = false
    private var onsetCount = 0
    private var hangover = 0

    public init(frame: Int = 512, filterSilence: Bool = true) {
        self.frame = frame
        self.filterSilence = filterSilence
        let perFrame = Double(Self.rate) / 1000 / Double(frame)
        prefill = Int((450 * perFrame).rounded(.up))
        onset = Int((60 * perFrame).rounded(.up))
        tail = Int((1650 * perFrame).rounded(.up))
    }

    /// Every sample appended so far, kept or not (for an offline fallback).
    public var audio: [Float] { samples }
    public var count: Int { samples.count }
    /// Frames scored so far; the next `score` call must start here.
    public var scoredFrames: Int { probs.count }

    public mutating func append(_ pcm: [Float]) {
        samples.append(contentsOf: pcm)
    }

    public enum GateError: Error, Equatable { case frameOrder, badProbability }

    /// Adds Silero's probabilities for frames `firstFrame...`, in order.
    public mutating func score(firstFrame: Int, _ scores: [Float]) throws {
        guard firstFrame == probs.count else { throw GateError.frameOrder }
        guard scores.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }) else { throw GateError.badProbability }
        for probability in scores {
            let i = probs.count
            probs.append(probability)
            keep.append(false)
            let voiced = probability > 0.3
            if !inSpeech && voiced {
                onsetCount += 1
                if onsetCount >= onset {
                    inSpeech = true
                    hangover = tail
                    onsetCount = 0
                    for j in max(0, i - prefill)...i { keep[j] = true }
                }
            } else if inSpeech && voiced {
                hangover = tail
                keep[i] = true
            } else if inSpeech && hangover > 0 {
                hangover -= 1
                keep[i] = true
            } else {
                inSpeech = false
                onsetCount = 0
            }
        }
    }

    /// Without Silero: every whole frame (or, at the end, the partial one too) counts as speech.
    public mutating func scoreAll(final: Bool) {
        let frames = final ? (samples.count + frame - 1) / frame : samples.count / frame
        guard frames > probs.count else { return }
        try? score(firstFrame: probs.count, Array(repeating: 1, count: frames - probs.count))
    }

    /// The audio to feed the model now: kept frames since the last call. The
    /// last `prefill` frames are revisited next time, since speech confirmed
    /// later can still claim them as lead-in.
    public mutating func take(final: Bool = false) -> [Float] {
        let scored = min(samples.count, probs.count * frame)
        // A very short word stopped before onset confirmed is kept, not lost.
        if final && onsetCount > 0 {
            for i in max(0, probs.count - 1 - prefill)..<probs.count { keep[i] = true }
        }
        let output = read(from: streamAt, to: scored)
        var lastKept = streamAt
        var i = streamAt / frame
        while i < probs.count {
            if !filterSilence || keep[i] { lastKept = min(scored, (i + 1) * frame) }
            i += 1
        }
        streamAt = max(lastKept, max(0, scored - prefill * frame))
        return output
    }

    private func read(from: Int, to: Int) -> [Float] {
        guard from < to else { return [] }
        guard filterSilence else { return Array(samples[from..<to]) }
        var out: [Float] = []
        out.reserveCapacity(to - from)
        var at = from
        while at < to {
            let index = at / frame
            let end = min(to, (index + 1) * frame)
            if keep[index] { out.append(contentsOf: samples[at..<end]) }
            at = end
        }
        return out
    }
}
