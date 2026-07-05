import XCTest
@testable import ClinPic

final class QualityScoreTests: XCTestCase {

    func testFaceWeightRedistributedWhenNoFacePresent() {
        // A perfect landscape (no faces) must score 1.0, not lose the 25%
        // face weight.
        let score = QualityScore(
            sharpness: 1, exposure: 1, noise: 1, composition: 1,
            faceQuality: nil, resolution: 1
        )
        XCTAssertEqual(score.composite, 1.0, accuracy: 0.0001)
    }

    func testBlinkingFaceLowersComposite() {
        let openEyes = QualityScore(
            sharpness: 0.8, exposure: 0.8, noise: 1, composition: 0.5,
            faceQuality: FaceQualityScore(
                eyesOpenConfidence: 1.0, faceSharpness: 0.8, faceProminence: 0.5
            ),
            resolution: 1
        )
        let blinking = QualityScore(
            sharpness: 0.8, exposure: 0.8, noise: 1, composition: 0.5,
            faceQuality: FaceQualityScore(
                eyesOpenConfidence: 0.0, faceSharpness: 0.8, faceProminence: 0.5
            ),
            resolution: 1
        )
        XCTAssertGreaterThan(openEyes.composite, blinking.composite)
    }

    func testAestheticsBlendsAtFiftyPercent() {
        let manualOnly = QualityScore(
            sharpness: 1, exposure: 1, noise: 1, composition: 1,
            faceQuality: nil, resolution: 1, aesthetics: nil
        )
        let withAesthetics = QualityScore(
            sharpness: 1, exposure: 1, noise: 1, composition: 1,
            faceQuality: nil, resolution: 1, aesthetics: 0.0
        )
        XCTAssertEqual(manualOnly.composite, 1.0, accuracy: 0.0001)
        XCTAssertEqual(withAesthetics.composite, 0.5, accuracy: 0.0001)
    }

    func testCustomWeightsChangeRanking() {
        let sharpButDark = { (weights: QualityWeights) in
            QualityScore(
                sharpness: 1.0, exposure: 0.1, noise: 1, composition: 0.5,
                faceQuality: nil, resolution: 1, weights: weights
            )
        }
        let softButBright = { (weights: QualityWeights) in
            QualityScore(
                sharpness: 0.4, exposure: 1.0, noise: 1, composition: 0.5,
                faceQuality: nil, resolution: 1, weights: weights
            )
        }

        var exposureHeavy = QualityWeights.default
        exposureHeavy.exposure = 0.6
        exposureHeavy.sharpness = 0.05

        // Default weights favour the sharper shot…
        XCTAssertGreaterThan(
            sharpButDark(.default).composite,
            softButBright(.default).composite
        )
        // …exposure-heavy weights flip the ranking.
        XCTAssertLessThan(
            sharpButDark(exposureHeavy).composite,
            softButBright(exposureHeavy).composite
        )
    }

    func testClusterOrdersMembersByCompositeAndPicksKeeper() {
        let best = Fixtures.scored(Fixtures.item(id: "best"), score: Fixtures.score(sharpness: 0.95))
        let mid = Fixtures.scored(Fixtures.item(id: "mid"), score: Fixtures.score(sharpness: 0.6))
        let worst = Fixtures.scored(Fixtures.item(id: "worst"), score: Fixtures.score(sharpness: 0.2))

        let cluster = PhotoCluster(reason: .burst, members: [mid, worst, best])

        XCTAssertEqual(cluster.recommendedKeeper?.id, "best")
        XCTAssertEqual(cluster.suggestedForDeletion.map(\.id), ["mid", "worst"])
        XCTAssertEqual(cluster.reclaimableBytes, 4_000_000)
    }

    func testDeletionReasonsExplainTheGap() {
        let keeper = Fixtures.scored(
            Fixtures.item(id: "keeper", pixelWidth: 4000, pixelHeight: 3000),
            score: Fixtures.score(
                sharpness: 0.9,
                faceQuality: FaceQualityScore(
                    eyesOpenConfidence: 0.9, faceSharpness: 0.9, faceProminence: 0.5
                )
            )
        )
        let loser = Fixtures.scored(
            Fixtures.item(id: "loser", pixelWidth: 1000, pixelHeight: 750, isEdited: true),
            score: Fixtures.score(
                sharpness: 0.3,
                faceQuality: FaceQualityScore(
                    eyesOpenConfidence: 0.1, faceSharpness: 0.3, faceProminence: 0.5
                )
            )
        )

        let reasons = loser.deletionReasons(comparedTo: keeper)
        XCTAssertTrue(reasons.contains("Blurrier than the best shot"))
        XCTAssertTrue(reasons.contains("Eyes closed or blinking"))
        XCTAssertTrue(reasons.contains("Lower resolution than the kept version"))
        XCTAssertTrue(reasons.contains("Edited copy of the original"))
    }

    func testEquivalentPhotosGetGenericReason() {
        let a = Fixtures.scored(Fixtures.item(id: "a"))
        let b = Fixtures.scored(Fixtures.item(id: "b"))
        XCTAssertEqual(
            a.deletionReasons(comparedTo: b),
            ["Duplicate of a higher-quality version"]
        )
    }
}
