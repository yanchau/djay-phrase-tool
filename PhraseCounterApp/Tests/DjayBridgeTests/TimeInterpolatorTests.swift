import XCTest
@testable import DjayBridge

final class TimeInterpolatorTests: XCTestCase {
    func testRemainingOnly_withKnownDuration_derivesElapsed() {
        var interpolator = TimeInterpolator()

        interpolator.update(
            elapsedTime: nil,
            remainingTime: "-02:23",
            knownDuration: 185,
            isPlaying: false,
            bpmPercent: "0.0%"
        )

        XCTAssertEqual(interpolator.interpolatedElapsed()!, 42, accuracy: 0.001)
    }

    func testMissingElapsedAndDuration_staysUnavailable() {
        var interpolator = TimeInterpolator()

        interpolator.update(
            elapsedTime: nil,
            remainingTime: "-02:23",
            knownDuration: nil,
            isPlaying: false,
            bpmPercent: "0.0%"
        )

        XCTAssertNil(interpolator.interpolatedElapsed())
    }
}
