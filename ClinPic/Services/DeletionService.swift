import Foundation

/// Stages and commits deletions (Section 4.3).
///
/// Staging is fully reversible inside the app ("undo last batch"). Committing
/// calls PhotoKit, which routes assets to the system "Recently Deleted" album
/// — recoverable for ~30 days, comfortably exceeding the required 24-hour
/// undo window. The app never performs immediate permanent deletion.
@MainActor
final class DeletionService: ObservableObject {

    struct Batch: Identifiable {
        let id = UUID()
        let photos: [ScoredPhoto]
        let stagedAt: Date

        var totalBytes: Int64 { photos.reduce(0) { $0 + $1.item.fileSizeBytes } }
    }

    @Published private(set) var stagedBatches: [Batch] = []
    @Published private(set) var lastCommittedBytes: Int64 = 0

    private let library: PhotoLibraryService

    init(library: PhotoLibraryService) {
        self.library = library
    }

    /// Photos currently queued for deletion, across all staged batches.
    var stagedPhotos: [ScoredPhoto] {
        stagedBatches.flatMap(\.photos)
    }

    /// Running storage summary shown before final confirmation (Section 4.3).
    var stagedBytes: Int64 {
        stagedBatches.reduce(0) { $0 + $1.totalBytes }
    }

    var stagedBytesFormatted: String {
        ByteCountFormatter.string(fromByteCount: stagedBytes, countStyle: .file)
    }

    // MARK: Staging

    func stage(_ photos: [ScoredPhoto]) {
        guard !photos.isEmpty else { return }
        let alreadyStaged = Set(stagedPhotos.map(\.id))
        let fresh = photos.filter { !alreadyStaged.contains($0.id) }
        guard !fresh.isEmpty else { return }
        stagedBatches.append(Batch(photos: fresh, stagedAt: .now))
    }

    /// Undo of the last batch action (Section 4.3).
    @discardableResult
    func undoLastBatch() -> Batch? {
        stagedBatches.popLast()
    }

    func unstage(photoID: String) {
        stagedBatches = stagedBatches.compactMap { batch in
            let remaining = batch.photos.filter { $0.id != photoID }
            guard !remaining.isEmpty else { return nil }
            return remaining.count == batch.photos.count
                ? batch
                : Batch(photos: remaining, stagedAt: batch.stagedAt)
        }
    }

    func clearStaged() {
        stagedBatches.removeAll()
    }

    // MARK: Commit

    /// Sends every staged photo to the system's recoverable trash. iOS
    /// presents its own confirmation dialog before anything is removed.
    func commit() async throws {
        let ids = stagedPhotos.map(\.item.id)
        guard !ids.isEmpty else { return }
        try await library.deleteAssets(itemIDs: ids)
        lastCommittedBytes = stagedBytes
        stagedBatches.removeAll()
    }
}
