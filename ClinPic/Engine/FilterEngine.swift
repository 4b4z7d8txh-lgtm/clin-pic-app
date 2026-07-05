import Foundation

/// Applies the post-detection smart filters (Section 4.4) to the deletion
/// queue. Pure Swift, fully unit-testable.
///
/// Filters are *protective*: they never add photos to the queue, they only
/// remove (protect) photos that the detection engine had suggested deleting.
enum FilterEngine {

    struct Result: Sendable {
        /// Clusters with their deletion candidates trimmed by the filters.
        /// Clusters whose every candidate was protected are dropped.
        var clusters: [FilteredCluster]

        var remainingDeletionCount: Int {
            clusters.reduce(0) { $0 + $1.deletionQueue.count }
        }
        var protectedCount: Int {
            clusters.reduce(0) { $0 + $1.protected.count }
        }
        var reclaimableBytes: Int64 {
            clusters.reduce(0) { total, cluster in
                total + cluster.deletionQueue.reduce(0) { $0 + $1.item.fileSizeBytes }
            }
        }
    }

    struct FilteredCluster: Identifiable, Sendable {
        let cluster: PhotoCluster
        /// Deletion candidates that survived filtering.
        var deletionQueue: [ScoredPhoto]
        /// Candidates excluded by an active rule, with the rule that saved them.
        var protected: [(photo: ScoredPhoto, byRule: SmartFilterRule)]

        var id: UUID { cluster.id }
    }

    /// Applies `rules` (combined per `combination`) to every cluster's
    /// suggested-deletion list. The recommended keeper is never in the queue.
    static func apply(
        rules: [SmartFilterRule],
        combination: FilterCombination,
        to clusters: [PhotoCluster]
    ) -> Result {
        let filtered = clusters.map { cluster -> FilteredCluster in
            var queue: [ScoredPhoto] = []
            var saved: [(ScoredPhoto, SmartFilterRule)] = []

            for photo in cluster.suggestedForDeletion {
                if let matchedRule = protectingRule(
                    for: photo, rules: rules, combination: combination
                ) {
                    saved.append((photo, matchedRule))
                } else {
                    queue.append(photo)
                }
            }
            return FilteredCluster(cluster: cluster, deletionQueue: queue, protected: saved)
        }
        // Keep clusters that still have something reviewable.
        return Result(clusters: filtered.filter { !$0.deletionQueue.isEmpty })
    }

    /// Returns the rule protecting `photo`, or nil when the photo stays in the
    /// deletion queue. With `.all`, every rule must match — the first rule is
    /// returned as the representative reason.
    static func protectingRule(
        for photo: ScoredPhoto,
        rules: [SmartFilterRule],
        combination: FilterCombination
    ) -> SmartFilterRule? {
        guard !rules.isEmpty else { return nil }
        switch combination {
        case .any:
            return rules.first { $0.protects(photo) }
        case .all:
            return rules.allSatisfy { $0.protects(photo) } ? rules.first : nil
        }
    }
}
