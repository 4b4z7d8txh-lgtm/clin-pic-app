import XCTest
@testable import ClinPic

final class FilterEngineTests: XCTestCase {

    // Cluster: keeper + 3 candidates (one with Mum, one with a dog, one landscape).
    private func makeCluster() -> PhotoCluster {
        let keeper = Fixtures.scored(
            Fixtures.item(id: "keeper"),
            score: Fixtures.score(sharpness: 0.99)
        )
        let withMum = Fixtures.scored(
            Fixtures.item(id: "mum"),
            score: Fixtures.score(sharpness: 0.5),
            tags: ContentTags(
                faceCount: 1, containsHuman: true, containsAnimal: false,
                recognizedPersonIDs: ["person-mum"], isUtility: false
            )
        )
        let withDog = Fixtures.scored(
            Fixtures.item(id: "dog"),
            score: Fixtures.score(sharpness: 0.4),
            tags: ContentTags(
                faceCount: 0, containsHuman: false, containsAnimal: true,
                recognizedPersonIDs: [], isUtility: false
            )
        )
        let landscape = Fixtures.scored(
            Fixtures.item(id: "landscape"),
            score: Fixtures.score(sharpness: 0.3)
        )
        return PhotoCluster(reason: .nearDuplicate, members: [keeper, withMum, withDog, landscape])
    }

    func testNoRulesLeavesQueueUntouched() {
        let result = FilterEngine.apply(rules: [], combination: .any, to: [makeCluster()])
        XCTAssertEqual(result.remainingDeletionCount, 3)
        XCTAssertEqual(result.protectedCount, 0)
    }

    func testSpecificPersonFilterProtectsOnlyThatPerson() {
        let result = FilterEngine.apply(
            rules: [.person(personID: "person-mum", displayName: "Mum")],
            combination: .any,
            to: [makeCluster()]
        )
        XCTAssertEqual(result.remainingDeletionCount, 2)
        XCTAssertEqual(result.protectedCount, 1)
        XCTAssertEqual(result.clusters[0].protected.first?.photo.id, "mum")
    }

    func testAnyPersonFilter() {
        let result = FilterEngine.apply(
            rules: [.anyPerson], combination: .any, to: [makeCluster()]
        )
        XCTAssertEqual(
            Set(result.clusters[0].deletionQueue.map(\.id)),
            ["dog", "landscape"]
        )
    }

    func testAnimalFilter() {
        let result = FilterEngine.apply(
            rules: [.anyAnimal], combination: .any, to: [makeCluster()]
        )
        XCTAssertFalse(result.clusters[0].deletionQueue.contains { $0.id == "dog" })
    }

    func testLandscapesOnlyRestrictsQueueToLandscapes() {
        // Inverted rule: only photos with NO people and NO animals stay deletable.
        let result = FilterEngine.apply(
            rules: [.landscapesOnly], combination: .any, to: [makeCluster()]
        )
        XCTAssertEqual(result.clusters[0].deletionQueue.map(\.id), ["landscape"])
        XCTAssertEqual(result.protectedCount, 2)
    }

    func testStackedRulesWithOrLogic() {
        // Section 4.4 example: "exclude Person A OR any dog OR Favorites".
        let favorite = Fixtures.scored(
            Fixtures.item(id: "fav", isFavorite: true),
            score: Fixtures.score(sharpness: 0.2)
        )
        var members = makeCluster().members
        members.append(favorite)
        let cluster = PhotoCluster(reason: .nearDuplicate, members: members)

        let result = FilterEngine.apply(
            rules: [
                .person(personID: "person-mum", displayName: "Mum"),
                .anyAnimal,
                .favorites,
            ],
            combination: .any,
            to: [cluster]
        )
        XCTAssertEqual(result.clusters[0].deletionQueue.map(\.id), ["landscape"])
        XCTAssertEqual(result.protectedCount, 3)
    }

    func testAndLogicRequiresAllRulesToMatch() {
        // Protect only photos that contain Mum AND are favorites.
        let mumFavorite = Fixtures.scored(
            Fixtures.item(id: "mumFav", isFavorite: true),
            score: Fixtures.score(sharpness: 0.2),
            tags: ContentTags(
                faceCount: 1, containsHuman: true, containsAnimal: false,
                recognizedPersonIDs: ["person-mum"], isUtility: false
            )
        )
        var members = makeCluster().members
        members.append(mumFavorite)
        let cluster = PhotoCluster(reason: .nearDuplicate, members: members)

        let result = FilterEngine.apply(
            rules: [.person(personID: "person-mum", displayName: "Mum"), .favorites],
            combination: .all,
            to: [cluster]
        )
        // Plain "mum" photo is NOT protected (not a favorite); "mumFav" is.
        XCTAssertEqual(result.protectedCount, 1)
        XCTAssertEqual(result.clusters[0].protected.first?.photo.id, "mumFav")
        XCTAssertTrue(result.clusters[0].deletionQueue.contains { $0.id == "mum" })
    }

    func testScreenshotAndFavoriteAndAlbumRules() {
        let screenshot = Fixtures.scored(Fixtures.item(id: "shot", isScreenshot: true))
        let inAlbum = Fixtures.scored(
            Fixtures.item(id: "albumed", protectedAlbumIDs: ["album-1"])
        )
        XCTAssertTrue(SmartFilterRule.screenshotsAndDocuments.protects(screenshot))
        XCTAssertTrue(
            SmartFilterRule.protectedAlbum(albumID: "album-1", displayName: "Trip")
                .protects(inAlbum)
        )
        XCTAssertFalse(
            SmartFilterRule.protectedAlbum(albumID: "album-2", displayName: "Other")
                .protects(inAlbum)
        )
    }

    func testKeeperIsNeverInTheDeletionQueue() {
        let result = FilterEngine.apply(rules: [], combination: .any, to: [makeCluster()])
        XCTAssertFalse(result.clusters[0].deletionQueue.contains { $0.id == "keeper" })
    }

    func testFullyProtectedClusterIsDropped() {
        let cluster = makeCluster()
        let result = FilterEngine.apply(
            rules: [.anyPerson, .anyAnimal, .landscapesOnly],
            combination: .any,
            to: [cluster]
        )
        // Every candidate matches some rule (landscapesOnly protects the
        // person/dog shots; person/animal rules the rest is landscape…
        // landscape is NOT protected by any rule, so cluster survives).
        XCTAssertEqual(result.clusters.count, 1)
        XCTAssertEqual(result.clusters[0].deletionQueue.map(\.id), ["landscape"])

        // Now protect landscapes too via favorites on everything.
        let allFavorites = PhotoCluster(
            reason: .nearDuplicate,
            members: cluster.members.map {
                Fixtures.scored(
                    Fixtures.item(id: $0.id, isFavorite: true),
                    score: $0.score, tags: $0.tags
                )
            }
        )
        let empty = FilterEngine.apply(rules: [.favorites], combination: .any, to: [allFavorites])
        XCTAssertTrue(empty.clusters.isEmpty)
        XCTAssertEqual(empty.remainingDeletionCount, 0)
    }

    func testReclaimableBytesTracksQueue() {
        let cluster = makeCluster() // 3 candidates × 2 MB
        let unfiltered = FilterEngine.apply(rules: [], combination: .any, to: [cluster])
        XCTAssertEqual(unfiltered.reclaimableBytes, 6_000_000)

        let filtered = FilterEngine.apply(rules: [.anyPerson], combination: .any, to: [cluster])
        XCTAssertEqual(filtered.reclaimableBytes, 4_000_000)
    }
}
