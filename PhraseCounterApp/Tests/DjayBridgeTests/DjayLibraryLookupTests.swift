import XCTest
@testable import DjayBridge

final class DjayLibraryLookupTests: XCTestCase {
    func testDurationSeconds_acceptsIntegerMetadata() {
        XCTAssertEqual(DjayLibraryLookup.durationSeconds(from: ["Duration": 185]), 185)
    }

    func testDurationSeconds_acceptsFloatingPointMetadata() {
        XCTAssertEqual(DjayLibraryLookup.durationSeconds(from: ["Duration": 185.5]), 185.5)
    }

    func testDurationSeconds_rejectsMissingOrInvalidMetadata() {
        XCTAssertNil(DjayLibraryLookup.durationSeconds(from: [:]))
        XCTAssertNil(DjayLibraryLookup.durationSeconds(from: ["Duration": "185"]))
    }

    func testDurationIsOnlyExposedForAnUnambiguousCandidate() {
        XCTAssertTrue(DjayLibraryLookup.shouldExposeDuration(candidateCount: 1, durationHint: nil))
        XCTAssertTrue(DjayLibraryLookup.shouldExposeDuration(candidateCount: 2, durationHint: 185))
        XCTAssertFalse(DjayLibraryLookup.shouldExposeDuration(candidateCount: 2, durationHint: nil))
    }

    func testDataAccessReportsMissingDatabaseAsUnreadable() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let metadata = root.appendingPathComponent("Metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let lookup = DjayLibraryLookup(
            databasePath: root.appendingPathComponent("missing.db").path,
            metadataDir: metadata
        )

        XCTAssertEqual(lookup.checkDataAccess(), .unreadable)
    }
}
