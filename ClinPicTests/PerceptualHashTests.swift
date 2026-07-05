import XCTest
@testable import ClinPic

final class PerceptualHashTests: XCTestCase {

    func testRejectsWrongBufferSize() {
        XCTAssertNil(PerceptualHash(luminance9x8: [UInt8](repeating: 0, count: 71)))
        XCTAssertNil(PerceptualHash(luminance9x8: []))
    }

    func testGradientDirectionsProduceOppositeHashes() {
        let ascending = PerceptualHash(luminance9x8: Fixtures.gradientPixels())!
        let descending = PerceptualHash(luminance9x8: Fixtures.gradientPixels(reversed: true))!

        // Ascending: left is never brighter than right -> all zero bits.
        XCTAssertEqual(ascending.bits, 0)
        // Descending: left always brighter -> all 64 bits set.
        XCTAssertEqual(descending.bits, UInt64.max)
        XCTAssertEqual(ascending.hammingDistance(to: descending), 64)
    }

    func testIdenticalBuffersHaveZeroDistance() {
        let a = PerceptualHash(luminance9x8: Fixtures.gradientPixels(reversed: true))!
        let b = PerceptualHash(luminance9x8: Fixtures.gradientPixels(reversed: true))!
        XCTAssertEqual(a.hammingDistance(to: b), 0)
        XCTAssertTrue(a.isSimilar(to: b, sensitivity: .strict))
    }

    func testMinorPixelNoiseStaysWithinBalancedThreshold() {
        var noisy = Fixtures.gradientPixels(reversed: true)
        // Flip contrast on three isolated pixel pairs (~3 bits of change).
        noisy[0] = 0
        noisy[20] = 0
        noisy[40] = 0
        let original = PerceptualHash(luminance9x8: Fixtures.gradientPixels(reversed: true))!
        let perturbed = PerceptualHash(luminance9x8: noisy)!

        let distance = original.hammingDistance(to: perturbed)
        XCTAssertGreaterThan(distance, 0)
        XCTAssertLessThanOrEqual(distance, SimilaritySensitivity.balanced.maxHammingDistance)
        XCTAssertTrue(original.isSimilar(to: perturbed, sensitivity: .balanced))
    }

    func testSensitivityThresholdsAreOrdered() {
        XCTAssertLessThan(
            SimilaritySensitivity.strict.maxHammingDistance,
            SimilaritySensitivity.balanced.maxHammingDistance
        )
        XCTAssertLessThan(
            SimilaritySensitivity.balanced.maxHammingDistance,
            SimilaritySensitivity.loose.maxHammingDistance
        )
        XCTAssertLessThan(
            SimilaritySensitivity.strict.maxFeaturePrintDistance,
            SimilaritySensitivity.balanced.maxFeaturePrintDistance
        )
        XCTAssertLessThan(
            SimilaritySensitivity.balanced.maxFeaturePrintDistance,
            SimilaritySensitivity.loose.maxFeaturePrintDistance
        )
    }
}
