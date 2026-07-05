import Foundation
import SwiftData

/// SwiftData record caching per-asset analysis so relaunching the app never
/// re-hashes or re-scores unchanged photos (Section 8.5). Keyed by
/// `PHAsset.localIdentifier`.
@Model
final class CachedAnalysis {
    @Attribute(.unique) var assetID: String
    var fileHash: String?
    /// dHash bits, stored raw for cheap round-tripping.
    var perceptualHashBits: UInt64?
    var scoreData: Data?
    var tagsData: Data?
    var analyzedAt: Date

    init(assetID: String) {
        self.assetID = assetID
        self.analyzedAt = .now
    }
}

/// Actor-isolated cache access usable from the background scan pipeline.
@ModelActor
actor AnalysisCache {

    struct Entry: Sendable {
        var fileHash: String?
        var perceptualHash: PerceptualHash?
        var score: QualityScore?
        var tags: ContentTags?
    }

    static func open() throws -> AnalysisCache {
        let container = try ModelContainer(for: CachedAnalysis.self)
        return AnalysisCache(modelContainer: container)
    }

    static func openInMemory() throws -> AnalysisCache {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: CachedAnalysis.self, configurations: config)
        return AnalysisCache(modelContainer: container)
    }

    func entry(for assetID: String) -> Entry? {
        guard let record = fetch(assetID) else { return nil }
        return Entry(
            fileHash: record.fileHash,
            perceptualHash: record.perceptualHashBits.map { PerceptualHash(bits: $0) },
            score: record.scoreData.flatMap { try? JSONDecoder().decode(QualityScore.self, from: $0) },
            tags: record.tagsData.flatMap { try? JSONDecoder().decode(ContentTags.self, from: $0) }
        )
    }

    func storeSignature(assetID: String, fileHash: String?, perceptualHash: PerceptualHash?) {
        let record = fetchOrCreate(assetID)
        if let fileHash { record.fileHash = fileHash }
        if let perceptualHash { record.perceptualHashBits = perceptualHash.bits }
        record.analyzedAt = .now
        try? modelContext.save()
    }

    func storeAnalysis(assetID: String, score: QualityScore, tags: ContentTags) {
        let record = fetchOrCreate(assetID)
        record.scoreData = try? JSONEncoder().encode(score)
        record.tagsData = try? JSONEncoder().encode(tags)
        record.analyzedAt = .now
        try? modelContext.save()
    }

    private func fetch(_ assetID: String) -> CachedAnalysis? {
        let descriptor = FetchDescriptor<CachedAnalysis>(
            predicate: #Predicate { $0.assetID == assetID }
        )
        return try? modelContext.fetch(descriptor).first
    }

    private func fetchOrCreate(_ assetID: String) -> CachedAnalysis {
        if let existing = fetch(assetID) { return existing }
        let fresh = CachedAnalysis(assetID: assetID)
        modelContext.insert(fresh)
        return fresh
    }
}
