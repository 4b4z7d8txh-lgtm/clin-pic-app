import Foundation

/// Per-photo analysis artifacts consumed by the grouper. Produced on device
/// by `ImageAnalysisService`; synthesised directly in unit tests.
struct PhotoSignature: Sendable {
    let item: PhotoItem
    /// SHA-256 of the original asset bytes (exact-duplicate signal).
    let fileHash: String?
    /// dHash (near-duplicate signal).
    let perceptualHash: PerceptualHash?
    /// Vision feature-print distance provider — abstracted behind a closure so
    /// tests don't need `VNFeaturePrintObservation`. Returns nil when either
    /// side lacks a feature print.
    let featurePrintDistance: (@Sendable (PhotoSignature) -> Float?)?

    init(
        item: PhotoItem,
        fileHash: String? = nil,
        perceptualHash: PerceptualHash? = nil,
        featurePrintDistance: (@Sendable (PhotoSignature) -> Float?)? = nil
    ) {
        self.item = item
        self.fileHash = fileHash
        self.perceptualHash = perceptualHash
        self.featurePrintDistance = featurePrintDistance
    }
}

/// Merges the three detection signals — exact hash, perceptual similarity and
/// timestamp bursts — into final clusters (Section 4.1). Pure Swift.
enum SimilarityGrouper {

    struct RawCluster: Sendable {
        let reason: ClusterReason
        let members: [PhotoItem]
    }

    /// Groups signatures into clusters.
    ///
    /// Pass 1 — exact duplicates: identical file hashes always group, even
    ///          with no timestamps (covers the "no metadata" edge case).
    /// Pass 2 — burst candidates: photos inside the time window are grouped,
    ///          then *kept* as a cluster if any pair is visually similar, or
    ///          if visual signals are unavailable (hash-less RAW edge case —
    ///          the time window alone is the grouping evidence).
    /// Pass 3 — near-duplicates across time: remaining photos with matching
    ///          perceptual hashes group regardless of timestamps (catches
    ///          resized copies, edited exports, re-saves).
    static func group(
        _ signatures: [PhotoSignature],
        settings: ScanSettings
    ) -> [RawCluster] {
        var clusters: [RawCluster] = []
        var consumed = Set<String>()

        // Pass 1: exact duplicates by file hash.
        let byHash = Dictionary(grouping: signatures.filter { $0.fileHash != nil }) {
            $0.fileHash!
        }
        for (_, group) in byHash where group.count >= 2 {
            clusters.append(RawCluster(reason: .exactDuplicate, members: group.map(\.item)))
            consumed.formUnion(group.map(\.item.id))
        }

        let remaining = signatures.filter { !consumed.contains($0.item.id) }
        let signatureByID = Dictionary(uniqueKeysWithValues: remaining.map { ($0.item.id, $0) })

        // Pass 2: time-window bursts, validated by visual similarity when available.
        let (bursts, _) = TimestampClusterer.cluster(
            remaining.map(\.item),
            windowSeconds: settings.burstWindowSeconds,
            useLocation: settings.useLocationSignal
        )
        for burst in bursts {
            let sigs = burst.compactMap { signatureByID[$0.id] }
            guard sigs.count >= 2 else { continue }
            let hasVisualData = sigs.contains { $0.perceptualHash != nil }
            if !hasVisualData || anyPairSimilar(sigs, sensitivity: settings.sensitivity) {
                clusters.append(RawCluster(reason: .burst, members: burst))
                consumed.formUnion(burst.map(\.id))
            }
        }

        // Pass 3: perceptual near-duplicates among whatever is left.
        let leftovers = remaining.filter { !consumed.contains($0.item.id) && $0.perceptualHash != nil }
        var used = Set<String>()
        for (i, seed) in leftovers.enumerated() where !used.contains(seed.item.id) {
            var group = [seed]
            for other in leftovers[(i + 1)...] where !used.contains(other.item.id) {
                if isSimilar(seed, other, sensitivity: settings.sensitivity) {
                    group.append(other)
                }
            }
            if group.count >= 2 {
                used.formUnion(group.map(\.item.id))
                clusters.append(RawCluster(reason: .nearDuplicate, members: group.map(\.item)))
            }
        }

        return clusters
    }

    private static func anyPairSimilar(
        _ sigs: [PhotoSignature],
        sensitivity: SimilaritySensitivity
    ) -> Bool {
        for i in sigs.indices {
            for j in sigs.indices where j > i {
                if isSimilar(sigs[i], sigs[j], sensitivity: sensitivity) { return true }
            }
        }
        return false
    }

    /// Two photos are similar when either the perceptual hashes are close or
    /// the Vision feature-print distance is under the sensitivity threshold.
    private static func isSimilar(
        _ a: PhotoSignature,
        _ b: PhotoSignature,
        sensitivity: SimilaritySensitivity
    ) -> Bool {
        if let ha = a.perceptualHash, let hb = b.perceptualHash,
           ha.isSimilar(to: hb, sensitivity: sensitivity) {
            return true
        }
        if let distance = a.featurePrintDistance?(b),
           distance <= sensitivity.maxFeaturePrintDistance {
            return true
        }
        return false
    }
}
