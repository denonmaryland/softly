import XCTest
@testable import DictationCore

final class GestureControllerTests: XCTestCase {
    // Same cases as the Linux plugin's test-controller.cjs (times in seconds).
    func testHoldRepeatAndRelease() {
        var c = GestureController()
        XCTAssertEqual(c.send(.press, now: 0, state: .idle), [.start])
        XCTAssertEqual(c.send(.press, now: 0.1, state: .recording), [], "repeats ignored")
        XCTAssertEqual(c.send(.release, now: 1, state: .recording), [.stop])
    }

    func testTapLatchesThenTapFinishes() {
        var c = GestureController()
        XCTAssertEqual(c.send(.press, now: 0, state: .idle), [.start])
        XCTAssertEqual(c.send(.release, now: 0.08, state: .recording), [])
        XCTAssertTrue(c.locked)
        XCTAssertEqual(c.send(.press, now: 2, state: .recording), [.stop])
        XCTAssertEqual(c.send(.release, now: 2.1, state: .transcribing), [])
    }

    func testSlowTapStillLatches() {
        var c = GestureController()
        _ = c.send(.press, now: 0, state: .idle)
        XCTAssertEqual(c.send(.release, now: 0.45, state: .recording), [])
        XCTAssertTrue(c.locked)
    }

    func testHoldOnlyFinishesOnAnyRelease() {
        var c = GestureController()
        c.tapToStart = false
        XCTAssertEqual(c.send(.press, now: 0, state: .idle), [.start])
        XCTAssertEqual(c.send(.release, now: 0.08, state: .recording), [.stop])
        XCTAssertFalse(c.locked)
    }

    func testResetWhileHeldIgnoresRelease() {
        var c = GestureController()
        _ = c.send(.press, now: 0, state: .idle)
        _ = c.send(.reset, now: 0.1, state: .transcribing)
        XCTAssertEqual(c.send(.release, now: 1, state: .idle), [], "cap reached while held")
    }

    func testBusy() {
        var c = GestureController()
        XCTAssertEqual(c.send(.press, now: 0, state: .transcribing), [])
        XCTAssertEqual(c.send(.release, now: 0.08, state: .transcribing), [])
    }

    func testExternalRecordingIsStopped() {
        var c = GestureController()
        XCTAssertEqual(c.send(.press, now: 0, state: .recording), [.stop])
        XCTAssertEqual(c.send(.release, now: 0.08, state: .idle), [])
    }

    func testToggle() {
        var c = GestureController()
        XCTAssertEqual(c.send(.toggle, now: 0, state: .idle), [.start])
        XCTAssertTrue(c.locked)
        XCTAssertEqual(c.send(.toggle, now: 1, state: .recording), [.stop])
    }

    func testCancel() {
        var c = GestureController()
        _ = c.send(.press, now: 0, state: .idle)
        _ = c.send(.release, now: 0.08, state: .recording)
        XCTAssertEqual(c.send(.cancel, now: 0.1, state: .recording), [.cancel])
        XCTAssertEqual(c.send(.press, now: 1, state: .idle), [.start], "a fresh start after cancel")
    }
}

final class MotionTests: XCTestCase {
    func testBezierEndpointsAndMonotonic() {
        for curve in [Curve.outCubic, Curve.inCubic, Curve.inOutCubic, Curve.inOutQuad, Curve.morph] {
            XCTAssertEqual(curve(0), 0, accuracy: 1e-9)
            XCTAssertEqual(curve(1), 1, accuracy: 1e-9)
            var last = 0.0
            for i in 1...100 {
                let y = curve(Double(i) / 100)
                XCTAssertGreaterThanOrEqual(y, last - 1e-6)
                last = y
            }
        }
        XCTAssertGreaterThan(Curve.outCubic(0.3), 0.5, "ease-out front-loads")
        XCTAssertLessThan(Curve.inCubic(0.3), 0.1, "ease-in back-loads")
    }

    func testTweenRetargetsFromCurrentValue() {
        var t = Tween(0)
        t.animate(to: 1, duration: 0.2, curve: Curve.outCubic, now: 0)
        let mid = t.value(at: 0.1)
        XCTAssertTrue(mid > 0 && mid < 1)
        t.animate(to: 0, duration: 0.2, curve: Curve.inCubic, now: 0.1)
        XCTAssertEqual(t.value(at: 0.1), mid, accuracy: 1e-9, "no jump on interruption")
        XCTAssertEqual(t.value(at: 0.31), 0, accuracy: 1e-9)
        XCTAssertFalse(t.isAnimating(at: 0.31))
    }

    func testDelayHoldsStartValue() {
        var t = Tween(0)
        t.animate(to: 1, duration: 0.18, curve: Curve.outCubic, delay: 0.04, now: 0)
        XCTAssertEqual(t.value(at: 0.03), 0)
        XCTAssertEqual(t.value(at: 0.23), 1)
    }

    func testSnap() {
        var t = Tween(1)
        t.animate(to: 0, duration: 1, curve: Curve.inOutCubic, now: 0)
        t.snap(to: 0.5)
        XCTAssertEqual(t.value(at: 0.1), 0.5)
    }

    func testGlyphMorphsAndSnaps() {
        var g = GlyphMotion()
        g.set(.more, animated: false, now: 0)
        XCTAssertEqual(g.lines(at: 0)[0].x1, 2.5)
        g.set(.check, animated: true, now: 1)
        let end = g.lines(at: 1.5)
        XCTAssertEqual(end[1].x2, 11.5, accuracy: 1e-9)
        XCTAssertEqual(end[2].ink, 0, accuracy: 1e-9)
        XCTAssertEqual(g.stroke(at: 1.5), 1.5, accuracy: 1e-9)
        let mid = g.lines(at: 1.05)
        XCTAssertTrue(mid[1].x2 > 7 && mid[1].x2 < 11.5)
    }
}

final class WaveformAndTranscriptTests: XCTestCase {
    func testWaveformShiftsNewestFirstAndSilencesWhileTranscribing() {
        var w = Waveform()
        w.tick(rms: 0.04, transcribing: false, jitter: 1)
        XCTAssertGreaterThan(w.levels[0], 0)
        w.tick(rms: 0.04, transcribing: true, jitter: 1)
        XCTAssertEqual(w.levels[0], 0)
        XCTAssertGreaterThan(w.levels[1], 0)
        for _ in 0..<60 { w.frame(dt: 1.0 / 60) }
        XCTAssertEqual(w.shown[1], w.levels[1], accuracy: 1e-3)
    }

    func testTranscriptCleanup() {
        XCTAssertNil(Transcript.clean([" [BLANK_AUDIO]", "(silence) "]))
        XCTAssertEqual(Transcript.clean([" Hello there.", " How are you? "]), "Hello there. How are you?")
        XCTAssertEqual(Transcript.clean(["[Music] Okay  then"]), "Okay then")
        XCTAssertNil(Transcript.clean([" Thanks for watching!"]))
        XCTAssertNil(Transcript.clean([" Thank you for watching.", " "]))
        XCTAssertNil(Transcript.clean([" you"]))
        XCTAssertEqual(Transcript.clean([" Thanks for watching the kids tonight."]), "Thanks for watching the kids tonight.")
    }

    func testPadding() {
        XCTAssertEqual(Transcript.padded([0.1, 0.2]).count, 17_600)
        XCTAssertEqual(Transcript.padded([Float](repeating: 0, count: 20_000)).count, 20_000)
    }
}

// Same cases as ReplacementTests in Windows/Softly.Core.Tests.
final class ReplacementTests: XCTestCase {
    private let rules = [
        Replacement(from: "cloud code", to: "Claude Code"),
        Replacement(from: "cloud", to: "Claude"),
        Replacement(from: "get hub", to: "GitHub"),
        Replacement(from: "omarch", to: "Omarchy"),
        Replacement(from: "um", to: ""),
        Replacement(from: "uh", to: ""),
    ]

    private func apply(_ text: String) -> String { Replacements.apply(text, rules) }

    func testPhrasesIgnoreCaseAndPreferTheLongestRule() {
        XCTAssertEqual(apply("Open cloud code and push to Get Hub."), "Open Claude Code and push to GitHub.")
        XCTAssertEqual(apply("Ask cloud."), "Ask Claude.")
        XCTAssertEqual(apply("Cloud-code"), "Claude Code")
        XCTAssertEqual(apply("cloud   code"), "Claude Code")
    }

    func testOnlyWholeWordsMatch() {
        XCTAssertEqual(apply("Omarch runs on omarchy."), "Omarchy runs on omarchy.")
        XCTAssertEqual(apply("Cloudy and humid."), "Cloudy and humid.")
    }

    func testReplacementsAreNotReplacedAgain() {
        XCTAssertEqual(Replacements.apply("a b", [Replacement(from: "a", to: "b"), Replacement(from: "b", to: "a")]), "b a")
    }

    func testEmptyTargetDeletesAndTidies() {
        XCTAssertEqual(apply("So, um, I think it, uh, works."), "So, I think it, works.")
        XCTAssertEqual(apply("Um, I think so."), "I think so.")
        XCTAssertEqual(apply("Yes um."), "Yes.")
        XCTAssertEqual(apply("Um."), "")
        XCTAssertEqual(apply("Push it to get hub. Um, I think it works."), "Push it to GitHub. I think it works.")
        XCTAssertEqual(apply("Done. Uh, so we ship."), "Done. So we ship.")
    }

    func testNoRulesLeavesTextAlone() {
        XCTAssertEqual(Replacements.apply("  Untouched ,  text ", []), "  Untouched ,  text ")
        XCTAssertEqual(Replacements.apply("Fine", [Replacement(from: "  ", to: "x")]), "Fine")
    }
}

// Same cases as SubmitWordTests in Windows/Softly.Core.Tests and Linux/tests.
final class SubmitWordTests: XCTestCase {
    func testTrailingSubmitIsStripped() {
        XCTAssertEqual(SubmitWord.split("Fix the failing test, submit.").text, "Fix the failing test")
        XCTAssertTrue(SubmitWord.split("Fix the failing test, submit.").submit)
        XCTAssertEqual(SubmitWord.split("Run it. Submit!").text, "Run it")
        XCTAssertEqual(SubmitWord.split("Submit.").text, "")
        XCTAssertTrue(SubmitWord.split("Submit.").submit)
    }

    func testOtherSubmitsAreKept() {
        XCTAssertFalse(SubmitWord.split("Please resubmit").submit)
        XCTAssertFalse(SubmitWord.split("Submit the form tomorrow.").submit)
        XCTAssertEqual(SubmitWord.split("Submit the form tomorrow.").text, "Submit the form tomorrow.")
    }
}

// Same cases as Linux/tests/scratch_that_cases.json (the Instant engine and softly-fix).
final class ScratchThatTests: XCTestCase {
    let cases: [(String, String, String)] = [
        ("Send it on Tuesday. Scratch that. Send it on Wednesday.", "Send it on Wednesday.", "Send it on Wednesday."),
        ("Tell him I'm running late. Actually, scratch that, I'll be on time.", "I'll be on time.", "I'll be on time."),
        ("Scratch that. Start over with the summary.", "Start over with the summary.", "Start over with the summary."),
        ("One. Two. Scratch that. Three.", "One. Three.", "One. Three."),
        ("A. Scratch that. B. Scratch that. C.", "C.", "C."),
        ("Scratch that.", "", ""),
        ("The deadline is Friday, scratch that, Monday.", "Monday.", "The deadline is Friday, scratch that, Monday."),
        ("I like the scratch that cat made.", "I like the scratch that cat made.", "I like the scratch that cat made."),
        ("Is it ready? Scratch that! Is it done?", "Is it done?", "Is it done?"),
        ("He said \"go now.\" Scratch that. Wait here.", "Wait here.", "Wait here."),
        ("Nothing to undo here.", "Nothing to undo here.", "Nothing to undo here."),
    ]

    func testCases() {
        for (text, full, beforeModel) in cases {
            XCTAssertEqual(ScratchThat.apply(text), full, text)
            XCTAssertEqual(ScratchThat.apply(text, midSentence: false), beforeModel, text)
        }
    }
}

// Same cases as ChunkingTests in Windows/Softly.Core.Tests.
final class ChunkingTests: XCTestCase {
    /// "Speech" (a loud tone) with silent gaps at the given seconds.
    private func audio(seconds: Double, pauses: [Double]) -> [Float] {
        let rate = Chunking.sampleRate
        return (0..<Int(seconds * Double(rate))).map { i in
            let t = Double(i) / Double(rate)
            let silent = pauses.contains { t >= $0 && t < $0 + 0.5 }
            return silent ? 0 : Float(0.3 * sin(Double(i) * 0.07))
        }
    }

    func testShortAudioIsNeverCut() {
        XCTAssertNil(Chunking.cut(audio(seconds: 14, pauses: [10])))
    }

    func testCutsInTheLatestPause() {
        let cut = Chunking.cut(audio(seconds: 18, pauses: [9, 13]))
        XCTAssertNotNil(cut)
        let seconds = Double(cut!) / Double(Chunking.sampleRate)
        XCTAssertEqual(seconds, 13.25, accuracy: 0.1)
    }

    func testIgnoresAPauseInTheNewestSecond() {
        XCTAssertNil(Chunking.cut(audio(seconds: 16, pauses: [15.3])))
    }

    func testForcesACutWhenNobodyPauses() {
        XCTAssertNil(Chunking.cut(audio(seconds: 20, pauses: [])))
        let cut = Chunking.cut(audio(seconds: 26, pauses: []))
        XCTAssertNotNil(cut)
        XCTAssertLessThan(cut!, 25 * Chunking.sampleRate)
    }

    func testJoin() {
        XCTAssertEqual(Chunking.join(["One.", nil, "", "Two."]), "One. Two.")
        XCTAssertNil(Chunking.join([nil, ""]))
    }
}

final class SpeechGateTests: XCTestCase {
    // Frames of 512 samples; each frame's samples equal its index, so the
    // output shows exactly which frames passed.
    private func frames(_ range: Range<Int>) -> [Float] {
        range.flatMap { Array(repeating: Float($0), count: 512) }
    }
    private func kept(_ pcm: [Float]) -> [Int] {
        stride(from: 0, to: pcm.count, by: 512).map { Int(pcm[$0]) }
    }

    func testSilenceAloneFeedsNothing() throws {
        var gate = SpeechGate()
        gate.append(frames(0..<60))
        try gate.score(firstFrame: 0, Array(repeating: 0.05, count: 60))
        XCTAssertEqual(gate.take(), [])
        XCTAssertEqual(gate.take(final: true), [])
    }

    func testSpeechPassesWithLeadInAndTail() throws {
        var gate = SpeechGate()
        // 30 silent frames, 10 voiced, then 100 silent.
        let probs = Array(repeating: Float(0.05), count: 30) + Array(repeating: 0.9, count: 10) + Array(repeating: 0.05, count: 100)
        gate.append(frames(0..<140))
        try gate.score(firstFrame: 0, probs)
        let out = kept(gate.take(final: true))
        // Onset confirms on the 2nd voiced frame (31): 15 frames of lead-in before it.
        XCTAssertEqual(out.first, 16)
        // 52 frames of tail after the last voiced frame (39), then silence is held back.
        XCTAssertEqual(out.last, 39 + 52)
        XCTAssertEqual(out, Array(16...91))
    }

    func testFramesAreFedOnceAcrossCalls() throws {
        var gate = SpeechGate()
        var fed: [Int] = []
        for chunk in 0..<14 {
            let range = (chunk * 10)..<(chunk * 10 + 10)
            gate.append(frames(range))
            try gate.score(firstFrame: range.lowerBound, range.map { (20..<60).contains($0) ? 0.9 : 0.05 })
            fed += kept(gate.take(final: chunk == 13))
        }
        XCTAssertEqual(fed, Array(Set(fed)).sorted(), "no frame twice, in order")
        XCTAssertEqual(fed.first, 6)
        XCTAssertEqual(fed.last, 59 + 52)
    }

    func testAShortWordBeforeOnsetIsKeptAtTheEnd() throws {
        var gate = SpeechGate()
        gate.append(frames(0..<20))
        try gate.score(firstFrame: 0, Array(repeating: 0.05, count: 19) + [0.9])
        XCTAssertEqual(kept(gate.take()), [])
        XCTAssertFalse(gate.take(final: true).isEmpty)
    }

    func testWithoutSileroEverythingPasses() {
        var gate = SpeechGate(filterSilence: false)
        gate.append(frames(0..<5) + [1, 2, 3])
        gate.scoreAll(final: false)
        XCTAssertEqual(gate.take().count, 5 * 512)
        gate.scoreAll(final: true)
        XCTAssertEqual(gate.take(final: true), [1, 2, 3])
    }

    func testOutOfOrderScoresAreRefused() {
        var gate = SpeechGate()
        gate.append(frames(0..<4))
        XCTAssertThrowsError(try gate.score(firstFrame: 2, [0.5]))
        XCTAssertThrowsError(try gate.score(firstFrame: 0, [.nan]))
    }
}

final class WhisperContextTests: XCTestCase {
    func testShortClipsRoundUpAndLongClipsUseTheFullWindow() {
        XCTAssertEqual(Transcript.whisperContext(paddedSamples: Transcript.padded([0]).count), 119)
        XCTAssertEqual(Transcript.whisperContext(paddedSamples: 48_000), 214)
        XCTAssertEqual(Transcript.whisperContext(paddedSamples: 48_001), 215)
        XCTAssertEqual(Transcript.whisperContext(paddedSamples: 1435 * 320), 1499)
        XCTAssertEqual(Transcript.whisperContext(paddedSamples: 1435 * 320 + 1), 0)
        XCTAssertEqual(Transcript.whisperContext(paddedSamples: 31 * 16_000), 0)
    }
}
