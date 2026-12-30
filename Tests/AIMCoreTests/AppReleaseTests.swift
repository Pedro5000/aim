import XCTest
import AIMCore

final class AppReleaseTests: XCTestCase {
    func testVersion() throws {
        let current = try XCTUnwrap(AppRelease("3.9.9"))
        XCTAssertGreaterThan(try XCTUnwrap(AppRelease("3.10.0")), current)
        XCTAssertFalse(current > current)
        XCTAssertLessThan(try XCTUnwrap(AppRelease("2.10.0")), current)
        for invalid in ["", "3.1", "4..1", "3.1.2-beta", "4.1.-1", "4.01.0", "4.1.0/.."] {
            XCTAssertNil(AppRelease(invalid))
        }
    }

    func testSwapAndRollback() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let old = root.appendingPathComponent("Installed.app")
        let new = root.appendingPathComponent("New.app")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        let marker = old.appendingPathComponent("marker")
        try Data().write(to: marker)
        XCTAssertThrowsError(try AppRelease.exchange(old, new))
        XCTAssertTrue(fm.fileExists(atPath: marker.path))
        try fm.createDirectory(at: new, withIntermediateDirectories: false)
        try AppRelease.exchange(old, new)
        XCTAssertFalse(fm.fileExists(atPath: marker.path))
        try AppRelease.exchange(old, new)
        XCTAssertTrue(fm.fileExists(atPath: marker.path))
    }
}
