import Foundation

/// What the on-device content analysis found inside a photo. These tags feed
/// the post-detection smart filters (Section 4.4).
struct ContentTags: Codable, Sendable {
    /// Number of human faces detected (`VNDetectFaceRectanglesRequest`).
    var faceCount: Int
    /// True when a human body was detected even without a visible face
    /// (`VNDetectHumanRectanglesRequest`).
    var containsHuman: Bool
    /// True when a cat or dog was detected (`VNRecognizeAnimalsRequest`).
    var containsAnimal: Bool
    /// IDs of user-tagged people recognised in this photo, matched via the
    /// bundled on-device face-embedding model.
    var recognizedPersonIDs: Set<String>
    /// Screenshot / receipt / document flag. From `PHAssetMediaSubtype` and,
    /// on iOS 18+, the Vision aesthetics `isUtility` signal.
    var isUtility: Bool

    var containsPerson: Bool { containsHuman || faceCount > 0 }

    /// "Landscape" in the Section 4.4 sense: no people and no animals.
    var isLandscapeOnly: Bool { !containsPerson && !containsAnimal }

    static let empty = ContentTags(
        faceCount: 0,
        containsHuman: false,
        containsAnimal: false,
        recognizedPersonIDs: [],
        isUtility: false
    )
}
