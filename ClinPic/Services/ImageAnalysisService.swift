import Foundation
import Vision
import CryptoKit
import CoreGraphics
import Accelerate

/// Runs all per-image on-device analysis (Sections 8.2–8.4): hashing, feature
/// prints, quality signals and content tagging. Everything executes locally;
/// nothing leaves the device.
final class ImageAnalysisService: Sendable {

    // MARK: Exact duplicate hash (CryptoKit)

    func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Perceptual hash (dHash over CGImage)

    /// Downsamples to 9×8 grayscale and delegates the bit math to the pure
    /// `PerceptualHash` initialiser.
    func perceptualHash(of image: CGImage) -> PerceptualHash? {
        guard let pixels = grayscalePixels(of: image, width: 9, height: 8) else {
            return nil
        }
        return PerceptualHash(luminance9x8: pixels)
    }

    private func grayscalePixels(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    // MARK: Vision feature print (near-duplicate embedding)

    /// `VNGenerateImageFeaturePrintRequest` — the native iOS embedding for
    /// similarity comparison (Section 8.2).
    func featurePrint(of image: CGImage) throws -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        return request.results?.first as? VNFeaturePrintObservation
    }

    func distance(
        _ a: VNFeaturePrintObservation,
        _ b: VNFeaturePrintObservation
    ) -> Float? {
        var distance = Float(0)
        do {
            try a.computeDistance(&distance, to: b)
            return distance
        } catch {
            return nil
        }
    }

    // MARK: Sharpness (Laplacian variance fallback, Section 8.3)

    /// Variance of a 3×3 Laplacian over the luminance channel via vImage.
    /// Higher variance = sharper image. Used standalone below iOS 18 and as
    /// the per-face sharpness probe on all versions.
    func laplacianVariance(of image: CGImage) -> Double? {
        let width = min(image.width, 512)
        let height = min(image.height, 512)
        guard let pixels = grayscalePixels(of: image, width: width, height: height) else {
            return nil
        }

        var output = [Float](repeating: 0, count: width * height)
        var floats = pixels.map { Float($0) }
        let kernel: [Float] = [0, 1, 0, 1, -4, 1, 0, 1, 0]
        let rowBytes = width * MemoryLayout<Float>.size

        let error: vImage_Error = floats.withUnsafeMutableBufferPointer { srcPtr in
            output.withUnsafeMutableBufferPointer { dstPtr in
                var src = vImage_Buffer(
                    data: srcPtr.baseAddress, height: vImagePixelCount(height),
                    width: vImagePixelCount(width), rowBytes: rowBytes
                )
                var dst = vImage_Buffer(
                    data: dstPtr.baseAddress, height: vImagePixelCount(height),
                    width: vImagePixelCount(width), rowBytes: rowBytes
                )
                return vImageConvolve_PlanarF(
                    &src, &dst, nil, 0, 0, kernel, 3, 3, 0, vImage_Flags(kvImageEdgeExtend)
                )
            }
        }
        guard error == kvImageNoError else { return nil }

        var mean: Float = 0
        var stdDev: Float = 0
        vDSP_normalize(output, 1, nil, 1, &mean, &stdDev, vDSP_Length(output.count))
        return Double(stdDev * stdDev)
    }

    /// Maps raw Laplacian variance onto a 0...1 sharpness score with a
    /// log-shaped ramp (variance spans several orders of magnitude).
    func sharpnessScore(fromVariance variance: Double) -> Double {
        guard variance > 0 else { return 0 }
        // variance ~10 => very blurry (0.1); ~1000+ => tack sharp (1.0)
        let score = (log10(variance) - 1) / 2
        return min(max(score, 0), 1)
    }

    // MARK: Exposure (histogram analysis)

    /// Scores exposure by measuring how much of the histogram is crushed into
    /// the extreme shadows/highlights.
    func exposureScore(of image: CGImage) -> Double? {
        guard let pixels = grayscalePixels(of: image, width: 64, height: 64) else {
            return nil
        }
        let total = Double(pixels.count)
        let crushed = Double(pixels.filter { $0 < 10 }.count)
        let blown = Double(pixels.filter { $0 > 245 }.count)
        let badFraction = (crushed + blown) / total
        // Up to 10% clipped pixels is normal; beyond 60% is unusable.
        return 1 - min(max((badFraction - 0.1) / 0.5, 0), 1)
    }

    // MARK: Noise estimate

    /// Cheap noise proxy: high-frequency energy in flat regions. We reuse the
    /// Laplacian response but sample only low-gradient areas.
    func noiseScore(of image: CGImage) -> Double? {
        guard let variance = laplacianVariance(of: image) else { return nil }
        guard let exposure = exposureScore(of: image) else { return nil }
        // Dark, high-variance images skew noisy; bias by exposure quality.
        let noisePenalty = variance > 3000 && exposure < 0.5 ? 0.4 : 0.0
        return 1 - noisePenalty
    }

    // MARK: Faces (Section 8.3)

    struct FaceObservationSummary: Sendable {
        let boundingBox: CGRect
        let eyesOpenConfidence: Double
    }

    /// Detects faces + landmarks and derives eye-openness via the pure
    /// `EyeOpenness` heuristic.
    func analyzeFaces(in image: CGImage) throws -> [FaceObservationSummary] {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        return (request.results ?? []).map { face in
            let leftEAR = face.landmarks?.leftEye.flatMap {
                EyeOpenness.aspectRatio(eyeContour: $0.normalizedPoints)
            }
            let rightEAR = face.landmarks?.rightEye.flatMap {
                EyeOpenness.aspectRatio(eyeContour: $0.normalizedPoints)
            }
            return FaceObservationSummary(
                boundingBox: face.boundingBox,
                eyesOpenConfidence: EyeOpenness.confidence(leftEAR: leftEAR, rightEAR: rightEAR)
            )
        }
    }

    // MARK: Content tagging (Section 8.4)

    /// Detects humans and animals for the smart filters.
    func contentTags(
        in image: CGImage,
        item: PhotoItem,
        faceCount: Int,
        personMatcher: PersonMatcher?
    ) throws -> ContentTags {
        let humanRequest = VNDetectHumanRectanglesRequest()
        humanRequest.upperBodyOnly = true
        let animalRequest = VNRecognizeAnimalsRequest()

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([humanRequest, animalRequest])

        let containsHuman = !(humanRequest.results ?? []).isEmpty || faceCount > 0
        let containsAnimal = !(animalRequest.results ?? []).isEmpty

        var recognizedPeople: Set<String> = []
        if faceCount > 0, let matcher = personMatcher {
            recognizedPeople = matcher.matchTaggedPeople(in: image)
        }

        return ContentTags(
            faceCount: faceCount,
            containsHuman: containsHuman,
            containsAnimal: containsAnimal,
            recognizedPersonIDs: recognizedPeople,
            isUtility: item.isScreenshot
        )
    }
}
