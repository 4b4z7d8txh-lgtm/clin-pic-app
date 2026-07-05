import XCTest
@testable import ClinPic

final class SimilarityGrouperTests: XCTestCase {

    private var settings: ScanSettings {
        var settings = ScanSettings()
        settings.burstWindowSeconds = 5
        settings.sensitivity = .balanced
        return settings
    }

    func testExactDuplicatesGroupEvenWithoutTimestamps() {
        // Section 7 edge case: no metadata at all — byte-identical files must
        // still be caught via the file hash.
        let signatures = [
            PhotoSignature(item: Fixtures.item(id: "a", secondsAfterBase: nil), fileHash: "hash1"),
            PhotoSignature(item: Fixtures.item(id: "b", secondsAfterBase: nil), fileHash: "hash1"),
            PhotoSignature(item: Fixtures.item(id: "c", secondsAfterBase: nil), fileHash: "hash2"),
        ]
        let clusters = SimilarityGrouper.group(signatures, settings: settings)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].reason, .exactDuplicate)
        XCTAssertEqual(Set(clusters[0].members.map(\.id)), ["a", "b"])
    }

    func testBurstConfirmedByPerceptualSimilarity() {
        let hash = PerceptualHash(bits: 0xFFFF_0000_FFFF_0000)
        let similar = PerceptualHash(bits: 0xFFFF_0000_FFFF_0003) // distance 2
        let signatures = [
            PhotoSignature(item: Fixtures.item(id: "a", secondsAfterBase: 0), perceptualHash: hash),
            PhotoSignature(item: Fixtures.item(id: "b", secondsAfterBase: 2), perceptualHash: similar),
        ]
        let clusters = SimilarityGrouper.group(signatures, settings: settings)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].reason, .burst)
    }

    func testBurstOfVisuallyUnrelatedPhotosIsRejected() {
        // Two photos 1s apart but visually opposite (max Hamming distance):
        // e.g. camera spun around — must NOT group.
        let signatures = [
            PhotoSignature(
                item: Fixtures.item(id: "a", secondsAfterBase: 0),
                perceptualHash: PerceptualHash(bits: 0)
            ),
            PhotoSignature(
                item: Fixtures.item(id: "b", secondsAfterBase: 1),
                perceptualHash: PerceptualHash(bits: .max)
            ),
        ]
        let clusters = SimilarityGrouper.group(signatures, settings: settings)
        XCTAssertTrue(clusters.isEmpty)
    }

    func testHashlessBurstFallsBackToTimeWindowAlone() {
        // Section 7 edge case: RAW/undecodable formats where no perceptual
        // hash could be computed — the time window alone is the evidence.
        let signatures = [
            PhotoSignature(item: Fixtures.item(id: "raw1", secondsAfterBase: 0)),
            PhotoSignature(item: Fixtures.item(id: "raw2", secondsAfterBase: 1)),
        ]
        let clusters = SimilarityGrouper.group(signatures, settings: settings)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].reason, .burst)
    }

    func testNearDuplicatesAcrossTimeGroupInPassThree() {
        // Same image re-saved a week apart: outside any burst window but
        // perceptually identical.
        let hash = PerceptualHash(bits: 0xDEAD_BEEF_DEAD_BEEF)
        let signatures = [
            PhotoSignature(item: Fixtures.item(id: "orig", secondsAfterBase: 0), perceptualHash: hash),
            PhotoSignature(
                item: Fixtures.item(id: "resave", secondsAfterBase: 604_800),
                perceptualHash: hash
            ),
        ]
        let clusters = SimilarityGrouper.group(signatures, settings: settings)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].reason, .nearDuplicate)
    }

    func testFeaturePrintDistanceAloneCanConfirmSimilarity() {
        // Perceptual hashes differ wildly, but the (mocked) Vision feature
        // print distance is tiny — pass 2 should accept the burst.
        let signatures = [
            PhotoSignature(
                item: Fixtures.item(id: "a", secondsAfterBase: 0),
                perceptualHash: PerceptualHash(bits: 0),
                featurePrintDistance: { _ in 0.1 }
            ),
            PhotoSignature(
                item: Fixtures.item(id: "b", secondsAfterBase: 1),
                perceptualHash: PerceptualHash(bits: .max),
                featurePrintDistance: { _ in 0.1 }
            ),
        ]
        let clusters = SimilarityGrouper.group(signatures, settings: settings)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].reason, .burst)
    }

    func testExactDuplicatesAreNotDoubleCountedInBurstPass() {
        let hash = PerceptualHash(bits: 42)
        let signatures = [
            PhotoSignature(
                item: Fixtures.item(id: "a", secondsAfterBase: 0),
                fileHash: "same", perceptualHash: hash
            ),
            PhotoSignature(
                item: Fixtures.item(id: "b", secondsAfterBase: 1),
                fileHash: "same", perceptualHash: hash
            ),
        ]
        let clusters = SimilarityGrouper.group(signatures, settings: settings)

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters[0].reason, .exactDuplicate)
    }
}
