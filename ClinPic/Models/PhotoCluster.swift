import Foundation

/// Why a group of photos was clustered together. Shown to the user as part of
/// the transparency requirement ("why was this flagged?").
enum ClusterReason: String, Codable, Sendable {
    case exactDuplicate     // identical file hashes
    case nearDuplicate      // perceptual hash / feature print similarity
    case burst              // captured inside the configured time window
    case screenshotGroup    // screenshots grouped for bulk cleanup

    var userDescription: String {
        switch self {
        case .exactDuplicate: return "Identical copies of the same file"
        case .nearDuplicate:  return "Visually similar photos"
        case .burst:          return "Taken within a few seconds of each other"
        case .screenshotGroup: return "Screenshots"
        }
    }
}

/// A group ("stack") of two or more related photos, with one recommended
/// keeper and the rest suggested for deletion.
struct PhotoCluster: Identifiable, Sendable {
    let id: UUID
    let reason: ClusterReason
    var members: [ScoredPhoto]

    init(id: UUID = UUID(), reason: ClusterReason, members: [ScoredPhoto]) {
        self.id = id
        self.reason = reason
        // Highest composite score first; the head of the list is the keeper.
        self.members = members.sorted { $0.score.composite > $1.score.composite }
    }

    /// The photo the engine recommends keeping (highest composite score).
    var recommendedKeeper: ScoredPhoto? { members.first }

    /// Everything except the keeper, i.e. the default deletion candidates.
    var suggestedForDeletion: [ScoredPhoto] { Array(members.dropFirst()) }

    /// Bytes that would be reclaimed by accepting the recommendation.
    var reclaimableBytes: Int64 {
        suggestedForDeletion.reduce(0) { $0 + $1.item.fileSizeBytes }
    }
}

/// A photo plus everything the analysis pipeline learned about it.
struct ScoredPhoto: Identifiable, Sendable {
    let item: PhotoItem
    let score: QualityScore
    let tags: ContentTags

    var id: String { item.id }

    /// Human-readable reasons this photo ranked below the keeper.
    /// e.g. ["Blurrier than the best shot", "Eyes closed"]
    func deletionReasons(comparedTo keeper: ScoredPhoto) -> [String] {
        var reasons: [String] = []
        if score.sharpness + 0.1 < keeper.score.sharpness {
            reasons.append("Blurrier than the best shot")
        }
        if score.exposure + 0.1 < keeper.score.exposure {
            reasons.append("Worse exposure")
        }
        if let face = score.faceQuality, let keeperFace = keeper.score.faceQuality {
            if face.eyesOpenConfidence + 0.15 < keeperFace.eyesOpenConfidence {
                reasons.append("Eyes closed or blinking")
            }
        }
        if item.pixelCount < keeper.item.pixelCount {
            reasons.append("Lower resolution than the kept version")
        }
        if item.isEdited && !keeper.item.isEdited {
            reasons.append("Edited copy of the original")
        }
        if reasons.isEmpty {
            reasons.append("Duplicate of a higher-quality version")
        }
        return reasons
    }
}
