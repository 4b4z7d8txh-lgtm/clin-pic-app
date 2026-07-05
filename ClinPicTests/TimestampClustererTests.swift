import XCTest
import CoreLocation
@testable import ClinPic

final class TimestampClustererTests: XCTestCase {

    func testGroupsPhotosWithinDefaultFiveSecondWindow() {
        let items = [
            Fixtures.item(id: "a", secondsAfterBase: 0),
            Fixtures.item(id: "b", secondsAfterBase: 3),
            Fixtures.item(id: "c", secondsAfterBase: 4.9),
            Fixtures.item(id: "d", secondsAfterBase: 60),
        ]
        let (clusters, unclustered) = TimestampClusterer.cluster(items, windowSeconds: 5)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].map(\.id), ["a", "b", "c"])
        XCTAssertTrue(unclustered.isEmpty)
    }

    func testWindowSlidesAcrossLongBursts() {
        // 10 shots, 4s apart: every neighbour is inside the 5s window even
        // though first-to-last spans 36s — must form ONE cluster.
        let items = (0..<10).map {
            Fixtures.item(id: "p\($0)", secondsAfterBase: Double($0) * 4)
        }
        let (clusters, _) = TimestampClusterer.cluster(items, windowSeconds: 5)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].count, 10)
    }

    func testPhotosWithoutMetadataAreReportedNotDropped() {
        // Section 7 edge case: no-metadata photos can't burst-cluster but
        // must not silently vanish from the pipeline.
        let items = [
            Fixtures.item(id: "dated1", secondsAfterBase: 0),
            Fixtures.item(id: "dated2", secondsAfterBase: 2),
            Fixtures.item(id: "undated", secondsAfterBase: nil),
        ]
        let (clusters, unclustered) = TimestampClusterer.cluster(items, windowSeconds: 5)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(unclustered.map(\.id), ["undated"])
    }

    func testSinglePhotosNeverFormClusters() {
        let items = [
            Fixtures.item(id: "a", secondsAfterBase: 0),
            Fixtures.item(id: "b", secondsAfterBase: 100),
        ]
        let (clusters, _) = TimestampClusterer.cluster(items, windowSeconds: 5)
        XCTAssertTrue(clusters.isEmpty)
    }

    func testLocationJumpSplitsClusterInsideTimeWindow() {
        let sydney = CLLocationCoordinate2D(latitude: -33.8688, longitude: 151.2093)
        let melbourne = CLLocationCoordinate2D(latitude: -37.8136, longitude: 144.9631)
        let items = [
            Fixtures.item(id: "syd1", secondsAfterBase: 0, location: sydney),
            Fixtures.item(id: "syd2", secondsAfterBase: 1, location: sydney),
            Fixtures.item(id: "mel1", secondsAfterBase: 2, location: melbourne),
            Fixtures.item(id: "mel2", secondsAfterBase: 3, location: melbourne),
        ]
        let (clusters, _) = TimestampClusterer.cluster(items, windowSeconds: 5, useLocation: true)

        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0].map(\.id), ["syd1", "syd2"])
        XCTAssertEqual(clusters[1].map(\.id), ["mel1", "mel2"])
    }

    func testMissingGPSDoesNotSplit() {
        let sydney = CLLocationCoordinate2D(latitude: -33.8688, longitude: 151.2093)
        let items = [
            Fixtures.item(id: "a", secondsAfterBase: 0, location: sydney),
            Fixtures.item(id: "b", secondsAfterBase: 1, location: nil),
            Fixtures.item(id: "c", secondsAfterBase: 2, location: sydney),
        ]
        let (clusters, _) = TimestampClusterer.cluster(items, windowSeconds: 5, useLocation: true)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].count, 3)
    }

    func testWindowBoundaryIsInclusive() {
        let items = [
            Fixtures.item(id: "a", secondsAfterBase: 0),
            Fixtures.item(id: "b", secondsAfterBase: 5.0),
            Fixtures.item(id: "c", secondsAfterBase: 10.1),
        ]
        let (clusters, _) = TimestampClusterer.cluster(items, windowSeconds: 5)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].map(\.id), ["a", "b"])
    }
}
