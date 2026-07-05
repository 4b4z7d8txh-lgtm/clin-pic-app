import XCTest
@testable import ClinPic

/// Staging/undo behaviour (Section 4.3). Commit itself calls PhotoKit and is
/// exercised on device; staging logic is pure state and tested here.
@MainActor
final class DeletionStagingTests: XCTestCase {

    private func makeService() -> DeletionService {
        DeletionService(library: PhotoLibraryService())
    }

    private func photos(_ ids: [String], bytes: Int64 = 1_000_000) -> [ScoredPhoto] {
        ids.map { Fixtures.scored(Fixtures.item(id: $0, fileSizeBytes: bytes)) }
    }

    func testStagingAccumulatesAcrossBatches() {
        let service = makeService()
        service.stage(photos(["a", "b"]))
        service.stage(photos(["c"]))

        XCTAssertEqual(service.stagedPhotos.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(service.stagedBytes, 3_000_000)
    }

    func testUndoLastBatchRemovesOnlyThatBatch() {
        let service = makeService()
        service.stage(photos(["a", "b"]))
        service.stage(photos(["c", "d"]))

        let undone = service.undoLastBatch()

        XCTAssertEqual(undone?.photos.map(\.id), ["c", "d"])
        XCTAssertEqual(service.stagedPhotos.map(\.id), ["a", "b"])
    }

    func testDuplicateStagingIsIgnored() {
        let service = makeService()
        service.stage(photos(["a"]))
        service.stage(photos(["a", "b"]))

        XCTAssertEqual(service.stagedPhotos.map(\.id), ["a", "b"])
        XCTAssertEqual(service.stagedBatches.count, 2)
    }

    func testUnstageSinglePhotoAndDropEmptyBatches() {
        let service = makeService()
        service.stage(photos(["a"]))
        service.stage(photos(["b", "c"]))

        service.unstage(photoID: "a")

        XCTAssertEqual(service.stagedBatches.count, 1)
        XCTAssertEqual(service.stagedPhotos.map(\.id), ["b", "c"])
    }

    func testEmptyStageIsNoOp() {
        let service = makeService()
        service.stage([])
        XCTAssertTrue(service.stagedBatches.isEmpty)
        XCTAssertNil(service.undoLastBatch())
    }

    func testVideoAndLivePhotoItemsCarryMediaKind() {
        // Section 7 edge case: videos and Live Photos flow through the model
        // layer with their kind intact (they surface in Heavies/Lives).
        let video = Fixtures.item(id: "v", mediaKind: .video, fileSizeBytes: 900_000_000)
        let live = Fixtures.item(id: "l", mediaKind: .livePhoto)
        XCTAssertEqual(video.mediaKind, .video)
        XCTAssertEqual(live.mediaKind, .livePhoto)

        let service = makeService()
        service.stage([Fixtures.scored(video)])
        XCTAssertEqual(service.stagedBytes, 900_000_000)
    }
}
