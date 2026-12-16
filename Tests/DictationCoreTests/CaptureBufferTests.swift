import XCTest
@testable import DictationCore

final class CaptureBufferTests: XCTestCase {
    func testStreamIncludesLastPartialChunkExactlyOnce() {
        let received = CaptureBuffer()
        let recording = CaptureBuffer { received.append($0, rms: 0) }
        recording.append([1, 2], rms: 0.7)
        recording.append([3], rms: 0.2)
        XCTAssertEqual(recording.pending(from: 2), [3])
        XCTAssertEqual(recording.currentRMS, 0.2)
        let result = recording.finish()
        recording.append([4], rms: 1)
        XCTAssertEqual(result.samples, [1, 2, 3])
        XCTAssertEqual(result.peak, 0.7)
        XCTAssertEqual(received.finish().samples, result.samples)
        XCTAssertEqual(recording.currentRMS, 0)
        XCTAssertTrue(recording.finish().samples.isEmpty)
    }

    func testCancelDuringStartupRejectsLateAudioOnRestart() {
        let received = CaptureBuffer()
        let cancelled = CaptureBuffer { received.append($0, rms: 0) }
        XCTAssertFalse(cancelled.isFinished)
        XCTAssertTrue(cancelled.finish().samples.isEmpty)
        XCTAssertTrue(cancelled.isFinished)
        let next = CaptureBuffer { received.append($0, rms: 0) }
        cancelled.append([1], rms: 1)
        next.append([2], rms: 1)
        XCTAssertEqual(next.finish().samples, [2])
        XCTAssertEqual(received.finish().samples, [2])
    }

    func testStopRacingTapAlwaysMatchesStream() {
        let received = CaptureBuffer()
        let recording = CaptureBuffer { received.append($0, rms: 0) }
        let stopped = CaptureBuffer()
        DispatchQueue.concurrentPerform(iterations: 100) { i in
            if i == 50 { stopped.append(recording.finish().samples, rms: 0) }
            else { recording.append([Float(i)], rms: 1) }
        }
        XCTAssertEqual(received.finish().samples, stopped.finish().samples)
    }
}
