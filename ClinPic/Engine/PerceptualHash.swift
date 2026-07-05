import Foundation

/// 64-bit difference hash (dHash) for near-duplicate detection (Section 4.1).
///
/// The hash itself is computed from a 9×8 grayscale downsample of the image:
/// each bit is 1 when a pixel is brighter than its right-hand neighbour.
/// Similar images produce hashes with a small Hamming distance even after
/// resizing, recompression or mild edits.
///
/// The bit/geometry math lives here as pure Swift so it is unit-testable;
/// the `CGImage` downsampling front-end lives in `ImageAnalysisService`.
struct PerceptualHash: Equatable, Codable, Sendable {
    let bits: UInt64

    /// Builds a dHash from a 9×8 row-major grayscale luminance buffer
    /// (72 values, 0...255).
    init?(luminance9x8 pixels: [UInt8]) {
        guard pixels.count == 72 else { return nil }
        var bits: UInt64 = 0
        for row in 0..<8 {
            for col in 0..<8 {
                let left = pixels[row * 9 + col]
                let right = pixels[row * 9 + col + 1]
                bits <<= 1
                if left > right { bits |= 1 }
            }
        }
        self.bits = bits
    }

    init(bits: UInt64) { self.bits = bits }

    /// Number of differing bits between two hashes; 0 = identical structure.
    func hammingDistance(to other: PerceptualHash) -> Int {
        (bits ^ other.bits).nonzeroBitCount
    }

    /// Whether two images are near-duplicates at the given sensitivity.
    func isSimilar(to other: PerceptualHash, sensitivity: SimilaritySensitivity) -> Bool {
        hammingDistance(to: other) <= sensitivity.maxHammingDistance
    }
}
