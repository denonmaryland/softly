import Foundation
import XCTest
@testable import DictationCore

final class SetupProgressTests: XCTestCase {
    func testQuitAndReopenDuringModelDownload() throws {
        let suite = "SoftlyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let setup = SetupProgress(defaults: defaults)
        XCTAssertTrue(setup.canSkipOnUpgrade)
        XCTAssertTrue(setup.openAtLogin)
        defaults.set("balanced", forKey: "speechModel")
        setup.pendingModel = "instant"
        setup.step = 2

        let reopened = SetupProgress(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertFalse(reopened.canSkipOnUpgrade)
        XCTAssertFalse(reopened.finished)
        XCTAssertEqual(reopened.step, 2)
        XCTAssertEqual(reopened.pendingModel, "instant")
        XCTAssertEqual(defaults.string(forKey: "speechModel"), "balanced")
        reopened.finish()
        XCTAssertNil(reopened.pendingModel)
        XCTAssertEqual(reopened.step, 0)
        XCTAssertTrue(reopened.finished)
    }

    func testRerunResumesAndKeepsLoginPreference() throws {
        let suite = "SoftlyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let setup = SetupProgress(defaults: defaults)
        setup.finish()
        setup.restart(openAtLogin: false)
        XCTAssertFalse(setup.canSkipOnUpgrade)
        setup.step = 2
        setup.pendingModel = "balanced"
        setup.pendingModel = nil // Cancel

        let reopened = SetupProgress(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertNil(reopened.pendingModel)
        XCTAssertFalse(reopened.openAtLogin)
        XCTAssertFalse(reopened.finished)
        XCTAssertEqual(reopened.step, 2)
    }
}
