import Foundation

/// Face-specific quality sub-signals (Section 4.2), derived from Vision face
/// landmarks. All values are normalised to 0...1 (higher is better).
struct FaceQualityScore: Codable, Sendable {
    /// Confidence that eyes are open, from the eye-aspect-ratio heuristic.
    var eyesOpenConfidence: Double
    /// How sharp the face region is relative to the frame.
    var faceSharpness: Double
    /// How large/centred the face is (framing signal).
    var faceProminence: Double

    var combined: Double {
        (eyesOpenConfidence * 0.5) + (faceSharpness * 0.3) + (faceProminence * 0.2)
    }
}

/// User-tunable weights for the composite quality score (Section 4.2 requires
/// configurable weighting with sensible defaults).
struct QualityWeights: Codable, Equatable, Sendable {
    var sharpness: Double
    var exposure: Double
    var noise: Double
    var composition: Double
    var faceQuality: Double
    var resolution: Double

    static let `default` = QualityWeights(
        sharpness: 0.30,
        exposure: 0.15,
        noise: 0.10,
        composition: 0.05,
        faceQuality: 0.25,
        resolution: 0.15
    )

    var total: Double {
        sharpness + exposure + noise + composition + faceQuality + resolution
    }
}

/// Composite photographic quality score for one photo. Every sub-score is
/// normalised to 0...1 (higher is better) so weighting is straightforward.
struct QualityScore: Codable, Sendable {
    var sharpness: Double
    var exposure: Double
    var noise: Double
    var composition: Double
    var faceQuality: FaceQualityScore?
    var resolution: Double
    /// Vision `CalculateImageAestheticsScoresRequest.overallScore` mapped from
    /// its native -1...1 range to 0...1; nil on devices below iOS 18.
    var aesthetics: Double?

    var composite: Double

    init(
        sharpness: Double,
        exposure: Double,
        noise: Double,
        composition: Double,
        faceQuality: FaceQualityScore?,
        resolution: Double,
        aesthetics: Double? = nil,
        weights: QualityWeights = .default
    ) {
        self.sharpness = sharpness
        self.exposure = exposure
        self.noise = noise
        self.composition = composition
        self.faceQuality = faceQuality
        self.resolution = resolution
        self.aesthetics = aesthetics
        self.composite = Self.composite(
            sharpness: sharpness, exposure: exposure, noise: noise,
            composition: composition, faceQuality: faceQuality,
            resolution: resolution, aesthetics: aesthetics, weights: weights
        )
    }

    /// Pure scoring function so weighting behaviour is unit-testable.
    ///
    /// When a photo has no detected faces the face weight is redistributed
    /// proportionally across the remaining signals rather than counting as a
    /// zero — a landscape must not be penalised for containing no face.
    /// When the iOS 18 aesthetics score is available it is blended in at 50%,
    /// since it already folds in blur/exposure/composition holistically.
    static func composite(
        sharpness: Double,
        exposure: Double,
        noise: Double,
        composition: Double,
        faceQuality: FaceQualityScore?,
        resolution: Double,
        aesthetics: Double?,
        weights: QualityWeights
    ) -> Double {
        var weighted =
            sharpness * weights.sharpness +
            exposure * weights.exposure +
            noise * weights.noise +
            composition * weights.composition +
            resolution * weights.resolution
        var usedWeight = weights.total - weights.faceQuality

        if let face = faceQuality {
            weighted += face.combined * weights.faceQuality
            usedWeight += weights.faceQuality
        }

        let manual = usedWeight > 0 ? weighted / usedWeight : 0

        if let aesthetics {
            return (manual + aesthetics) / 2
        }
        return manual
    }
}
