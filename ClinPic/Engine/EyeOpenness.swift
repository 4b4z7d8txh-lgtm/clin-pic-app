import Foundation
import CoreGraphics

/// Eye-openness estimation from Vision eye-contour landmark points.
///
/// Vision exposes no direct "blink" boolean (Section 8.3), so we use the
/// classic eye-aspect-ratio (EAR) heuristic: the ratio of the eye contour's
/// vertical extent to its horizontal extent. Open eyes sit around 0.25–0.35;
/// closed eyes fall well under 0.15. Pure geometry — unit-testable.
enum EyeOpenness {

    /// EAR for one eye given its normalised contour points
    /// (`VNFaceLandmarkRegion2D.normalizedPoints`). Nil when the contour is
    /// degenerate (fewer than 4 points or zero width).
    static func aspectRatio(eyeContour points: [CGPoint]) -> Double? {
        guard points.count >= 4 else { return nil }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return nil }
        let width = maxX - minX
        guard width > 0 else { return nil }
        return Double((maxY - minY) / width)
    }

    /// Maps EAR values from both eyes to a 0...1 "eyes open" confidence.
    /// Missing contours fall back to a neutral 0.5 so a profile shot is not
    /// punished as "blinking".
    static func confidence(leftEAR: Double?, rightEAR: Double?) -> Double {
        let ears = [leftEAR, rightEAR].compactMap { $0 }
        guard !ears.isEmpty else { return 0.5 }
        let mean = ears.reduce(0, +) / Double(ears.count)
        // Linear ramp: EAR 0.12 (closed) -> 0.0, EAR 0.28 (open) -> 1.0
        let normalized = (mean - 0.12) / (0.28 - 0.12)
        return min(max(normalized, 0), 1)
    }
}
