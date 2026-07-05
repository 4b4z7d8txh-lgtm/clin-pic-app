import Foundation
import Vision
import CoreGraphics

/// Computes the composite quality score for a photo (Section 4.2), combining
/// the iOS 18 Vision aesthetics request (when available) with the manual
/// signal stack, per the capability-gating strategy in Section 8.6.
final class QualityScorer: Sendable {

    private let analysis: ImageAnalysisService

    init(analysis: ImageAnalysisService) {
        self.analysis = analysis
    }

    struct AestheticsResult: Sendable {
        /// `overallScore` mapped from -1...1 to 0...1.
        let score: Double
        /// Screenshot/receipt/document flag from the same observation.
        let isUtility: Bool
    }

    /// iOS 18+ `CalculateImageAestheticsScoresRequest`. Returns nil on older
    /// systems or the Simulator (Neural-Engine-backed requests don't run
    /// there — Section 8.5); callers fall back to manual signals.
    func aesthetics(of image: CGImage) async -> AestheticsResult? {
        guard #available(iOS 18.0, *) else { return nil }
        do {
            let request = CalculateImageAestheticsScoresRequest()
            let observation = try await request.perform(on: image)
            let normalized = (Double(observation.overallScore) + 1) / 2
            return AestheticsResult(
                score: min(max(normalized, 0), 1),
                isUtility: observation.isUtility
            )
        } catch {
            return nil
        }
    }

    /// Full quality score for one photo.
    ///
    /// - `image` is the downsampled analysis image.
    /// - `maxPixelCountInCluster` normalises the resolution sub-score against
    ///   the largest sibling, so "lower resolution than the kept version" is
    ///   meaningful within a cluster.
    func score(
        image: CGImage,
        item: PhotoItem,
        faces: [ImageAnalysisService.FaceObservationSummary],
        maxPixelCountInCluster: Int,
        weights: QualityWeights
    ) async -> (score: QualityScore, isUtility: Bool) {
        let variance = analysis.laplacianVariance(of: image) ?? 0
        let sharpness = analysis.sharpnessScore(fromVariance: variance)
        let exposure = analysis.exposureScore(of: image) ?? 0.5
        let noise = analysis.noiseScore(of: image) ?? 1.0

        // Resolution: relative to the best sibling; edited derivatives get a
        // small penalty so originals win ties (Section 4.2).
        var resolution = maxPixelCountInCluster > 0
            ? Double(item.pixelCount) / Double(maxPixelCountInCluster)
            : 1.0
        if item.isEdited { resolution *= 0.9 }
        resolution = min(max(resolution, 0), 1)

        // Composition: light rule-of-thirds heuristic using the dominant face
        // position when present, neutral otherwise (optional, low weight).
        let composition = compositionScore(faces: faces)

        var faceQuality: FaceQualityScore?
        if let dominant = faces.max(by: { area($0.boundingBox) < area($1.boundingBox) }) {
            faceQuality = FaceQualityScore(
                eyesOpenConfidence: dominant.eyesOpenConfidence,
                faceSharpness: sharpness, // frame sharpness as proxy for face crop
                faceProminence: min(area(dominant.boundingBox) * 4, 1)
            )
        }

        let aesthetics = await aesthetics(of: image)

        let score = QualityScore(
            sharpness: sharpness,
            exposure: exposure,
            noise: noise,
            composition: composition,
            faceQuality: faceQuality,
            resolution: resolution,
            aesthetics: aesthetics?.score,
            weights: weights
        )
        return (score, aesthetics?.isUtility ?? false)
    }

    private func compositionScore(
        faces: [ImageAnalysisService.FaceObservationSummary]
    ) -> Double {
        guard let dominant = faces.max(by: { area($0.boundingBox) < area($1.boundingBox) }) else {
            return 0.5 // neutral when there is no clear subject
        }
        let center = CGPoint(x: dominant.boundingBox.midX, y: dominant.boundingBox.midY)
        // Distance to the nearest rule-of-thirds power point.
        let thirds: [CGFloat] = [1.0 / 3.0, 2.0 / 3.0]
        let best = thirds.flatMap { x in thirds.map { y in CGPoint(x: x, y: y) } }
            .map { hypot($0.x - center.x, $0.y - center.y) }
            .min() ?? 1
        // 0 distance -> 1.0; half-frame away -> 0.0
        return Double(min(max(1 - best * 2, 0), 1))
    }

    private func area(_ rect: CGRect) -> Double {
        Double(rect.width * rect.height)
    }
}
