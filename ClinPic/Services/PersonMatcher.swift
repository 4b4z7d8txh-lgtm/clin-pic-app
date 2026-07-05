import Foundation
import Vision
import CoreGraphics

/// A person the user has tagged for the "protect specific person" filter
/// (Section 4.4). Reference photos are enrolled from a few samples.
struct TaggedPerson: Identifiable, Codable, Sendable {
    let id: String
    var displayName: String
}

/// On-device identity matching for tagged people.
///
/// Vision does not expose the Photos app's private person-clustering model
/// (Section 8.6), so identity matching uses face-crop feature prints as
/// embeddings: enroll each tagged person from sample photos, then compare
/// face crops in scanned photos against the enrolled prints. A bundled
/// Core ML face-embedding model (e.g. MobileFaceNet) can be dropped in behind
/// this same interface for higher accuracy.
final class PersonMatcher: @unchecked Sendable {

    /// Feature-print distance below which two face crops are treated as the
    /// same person. Conservative on purpose: a false "not a match" merely
    /// leaves a photo unprotected for manual review, while a false match
    /// silently protects the wrong photos.
    private let matchThreshold: Float = 0.45

    private struct Enrollment {
        let person: TaggedPerson
        var prints: [VNFeaturePrintObservation]
    }

    private var enrollments: [String: Enrollment] = [:]
    private let queue = DispatchQueue(label: "com.clinpic.personmatcher")

    var taggedPeople: [TaggedPerson] {
        queue.sync { enrollments.values.map(\.person) }
    }

    /// Enrolls a person from a sample image known to contain their face.
    func enroll(person: TaggedPerson, sampleImage: CGImage) throws {
        guard let print = try facePrint(in: sampleImage) else { return }
        queue.sync {
            enrollments[person.id, default: Enrollment(person: person, prints: [])]
                .prints.append(print)
        }
    }

    func removePerson(id: String) {
        queue.sync { _ = enrollments.removeValue(forKey: id) }
    }

    /// Returns the IDs of tagged people whose enrolled faces match a face in
    /// `image`.
    func matchTaggedPeople(in image: CGImage) -> Set<String> {
        let current = queue.sync { enrollments }
        guard !current.isEmpty else { return [] }
        guard let probes = try? faceCropPrints(in: image), !probes.isEmpty else {
            return []
        }

        var matched: Set<String> = []
        for (personID, enrollment) in current {
            outer: for reference in enrollment.prints {
                for probe in probes {
                    var distance = Float(0)
                    if (try? probe.computeDistance(&distance, to: reference)) != nil,
                       distance <= matchThreshold {
                        matched.insert(personID)
                        break outer
                    }
                }
            }
        }
        return matched
    }

    // MARK: - Face crop feature prints

    private func facePrint(in image: CGImage) throws -> VNFeaturePrintObservation? {
        try faceCropPrints(in: image).first
    }

    private func faceCropPrints(in image: CGImage) throws -> [VNFeaturePrintObservation] {
        let faceRequest = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([faceRequest])

        var prints: [VNFeaturePrintObservation] = []
        for face in faceRequest.results ?? [] {
            guard let crop = crop(image, normalizedRect: face.boundingBox) else { continue }
            let printRequest = VNGenerateImageFeaturePrintRequest()
            let cropHandler = VNImageRequestHandler(cgImage: crop, options: [:])
            try cropHandler.perform([printRequest])
            if let observation = printRequest.results?.first as? VNFeaturePrintObservation {
                prints.append(observation)
            }
        }
        return prints
    }

    /// Converts a Vision normalized bounding box (origin bottom-left) into a
    /// pixel-space crop.
    private func crop(_ image: CGImage, normalizedRect rect: CGRect) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let pixelRect = CGRect(
            x: rect.origin.x * width,
            y: (1 - rect.origin.y - rect.height) * height,
            width: rect.width * width,
            height: rect.height * height
        ).integral
        return image.cropping(to: pixelRect)
    }
}
