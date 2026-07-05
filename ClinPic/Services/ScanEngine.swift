import Foundation
import CoreGraphics

/// Orchestrates the full scan pipeline (Section 6 flow, steps 2–3):
///
/// 1. Enumerate the library via PhotoKit.
/// 2. Build cheap signatures for every photo (size prefilter → SHA-256 for
///    exact duplicates, dHash for near-duplicates).
/// 3. Group into clusters (exact / burst / near-duplicate).
/// 4. Deep-analyse only clustered photos (faces, tags, quality scores) —
///    the expensive Vision work never runs on unclustered photos, which is
///    what keeps a 10k-photo scan inside the Section 5 performance target.
/// 5. Emit clusters plus the Screenshots and Heavies collections.
///
/// The engine is cancellable and interruptible (checks `Task.isCancelled`
/// between photos) and throttles under thermal pressure (Section 5).
final class ScanEngine: @unchecked Sendable {

    struct Progress: Sendable {
        var phase: Phase
        var completed: Int
        var total: Int

        enum Phase: String, Sendable {
            case enumerating = "Reading library…"
            case fingerprinting = "Fingerprinting photos…"
            case clustering = "Grouping similar photos…"
            case scoring = "Scoring photo quality…"
            case done = "Done"
        }
    }

    struct ScanResult: Sendable {
        var clusters: [PhotoCluster]
        var screenshots: [ScoredPhoto]
        /// Largest assets first (Heavies tab).
        var heavies: [PhotoItem]
        /// Live Photos, for the Lives (convert-to-still) tab.
        var lives: [PhotoItem]
        /// Photos skipped because they had no readable image data.
        var skipped: [String]
    }

    private let library: PhotoLibraryService
    private let analysis: ImageAnalysisService
    private let scorer: QualityScorer
    private let personMatcher: PersonMatcher
    /// SwiftData-backed cache; a nil cache simply recomputes everything.
    private let cache: AnalysisCache?

    /// Assets larger than this land in Heavies (50 MB default).
    private let heavyThresholdBytes: Int64 = 50 * 1024 * 1024

    init(
        library: PhotoLibraryService,
        analysis: ImageAnalysisService,
        scorer: QualityScorer,
        personMatcher: PersonMatcher,
        cache: AnalysisCache? = nil
    ) {
        self.library = library
        self.analysis = analysis
        self.scorer = scorer
        self.personMatcher = personMatcher
        self.cache = cache
    }

    func scan(
        settings: ScanSettings,
        protectedAlbumIDs: [String],
        onProgress: @escaping @Sendable (Progress) -> Void
    ) async throws -> ScanResult {
        onProgress(Progress(phase: .enumerating, completed: 0, total: 0))
        var items = library.fetchAllItems(includeVideos: settings.includeVideos)

        // Stamp protected-album membership for the album filter.
        if !protectedAlbumIDs.isEmpty {
            let membership = library.assetIDs(inAlbums: protectedAlbumIDs)
            items = items.map { item in
                var copy = item
                copy.protectedAlbumIDs = membership[item.id] ?? []
                return copy
            }
        }

        // ---- Phase: fingerprinting -----------------------------------
        let stills = items.filter { $0.mediaKind != .video }
        var signatures: [PhotoSignature] = []
        var analysisImages: [String: CGImage] = [:]
        var skipped: [String] = []

        // Exact-duplicate prefilter: only hash originals whose byte size
        // collides with another asset — hashing everything would read the
        // full library off disk.
        let sizeCollisions = Set(
            Dictionary(grouping: stills.filter { $0.fileSizeBytes > 0 }, by: \.fileSizeBytes)
                .filter { $0.value.count > 1 }
                .flatMap { $0.value.map(\.id) }
        )

        for (index, item) in stills.enumerated() {
            try Task.checkCancellation()
            await throttleIfNeeded()
            onProgress(Progress(phase: .fingerprinting, completed: index, total: stills.count))

            guard let image = try? await library.requestAnalysisImage(for: item.id) else {
                skipped.append(item.id)
                continue
            }
            analysisImages[item.id] = image

            let cached = await cache?.entry(for: item.id)

            var fileHash = cached?.fileHash
            if fileHash == nil,
               sizeCollisions.contains(item.id),
               let data = try? await library.requestOriginalData(for: item.id) {
                fileHash = analysis.sha256Hex(of: data)
            }

            let perceptualHash = cached?.perceptualHash ?? analysis.perceptualHash(of: image)
            if cached?.perceptualHash == nil || cached?.fileHash == nil {
                await cache?.storeSignature(
                    assetID: item.id, fileHash: fileHash, perceptualHash: perceptualHash
                )
            }

            signatures.append(PhotoSignature(
                item: item,
                fileHash: fileHash,
                perceptualHash: perceptualHash
            ))
        }

        // ---- Phase: clustering ---------------------------------------
        onProgress(Progress(phase: .clustering, completed: 0, total: 0))
        let rawClusters = SimilarityGrouper.group(signatures, settings: settings)

        // ---- Phase: scoring (clustered photos + screenshots only) -----
        let clusteredIDs = Set(rawClusters.flatMap { $0.members.map(\.id) })
        let screenshotItems = stills.filter { $0.isScreenshot && !clusteredIDs.contains($0.id) }
        let toScore = rawClusters.flatMap(\.members) + screenshotItems

        var scored: [String: ScoredPhoto] = [:]
        let maxPixelsByCluster: [String: Int] = {
            var map: [String: Int] = [:]
            for cluster in rawClusters {
                let maxPixels = cluster.members.map(\.pixelCount).max() ?? 0
                for member in cluster.members { map[member.id] = maxPixels }
            }
            return map
        }()

        for (index, item) in toScore.enumerated() {
            try Task.checkCancellation()
            await throttleIfNeeded()
            onProgress(Progress(phase: .scoring, completed: index, total: toScore.count))

            // Reuse cached deep analysis when present (avoids re-running
            // Vision on every launch — Section 8.5 persistence goal).
            if let cached = await cache?.entry(for: item.id),
               let score = cached.score, let tags = cached.tags {
                scored[item.id] = ScoredPhoto(item: item, score: score, tags: tags)
                continue
            }

            guard let image = analysisImages[item.id] else {
                skipped.append(item.id)
                continue
            }
            let faces = (try? analysis.analyzeFaces(in: image)) ?? []
            let (score, isUtility) = await scorer.score(
                image: image,
                item: item,
                faces: faces,
                maxPixelCountInCluster: maxPixelsByCluster[item.id] ?? item.pixelCount,
                weights: settings.weights
            )
            var tags = (try? analysis.contentTags(
                in: image, item: item, faceCount: faces.count, personMatcher: personMatcher
            )) ?? .empty
            tags.isUtility = tags.isUtility || isUtility
            scored[item.id] = ScoredPhoto(item: item, score: score, tags: tags)
            await cache?.storeAnalysis(assetID: item.id, score: score, tags: tags)
        }

        let clusters = rawClusters.map { raw in
            PhotoCluster(
                reason: raw.reason,
                members: raw.members.compactMap { scored[$0.id] }
            )
        }.filter { $0.members.count >= 2 }

        onProgress(Progress(phase: .done, completed: 1, total: 1))

        return ScanResult(
            clusters: clusters,
            screenshots: screenshotItems.compactMap { scored[$0.id] },
            heavies: items
                .filter { $0.fileSizeBytes >= heavyThresholdBytes }
                .sorted { $0.fileSizeBytes > $1.fileSizeBytes },
            lives: items.filter { $0.mediaKind == .livePhoto },
            skipped: skipped
        )
    }

    /// Battery/thermal awareness (Section 5): back off when the device runs
    /// hot instead of pinning the Neural Engine.
    private func throttleIfNeeded() async {
        switch ProcessInfo.processInfo.thermalState {
        case .serious:
            try? await Task.sleep(for: .milliseconds(150))
        case .critical:
            try? await Task.sleep(for: .seconds(1))
        default:
            break
        }
    }
}
