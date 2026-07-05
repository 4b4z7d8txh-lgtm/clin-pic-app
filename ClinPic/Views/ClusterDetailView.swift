import SwiftUI

/// One-by-one cluster review (Section 4.3, mode 1): inspect each stack,
/// confirm or override the recommended keeper, and see *why* every photo was
/// flagged (Section 7 transparency deliverable).
struct ClusterDetailView: View {
    @EnvironmentObject private var deletion: DeletionService

    let filtered: FilterEngine.FilteredCluster
    /// User override: which photo to keep instead of the recommendation.
    @State private var keeperID: String?

    private var cluster: PhotoCluster { filtered.cluster }
    private var effectiveKeeperID: String? {
        keeperID ?? cluster.recommendedKeeper?.id
    }

    var body: some View {
        List {
            Section {
                Text(cluster.reason.userDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section("Photos") {
                ForEach(cluster.members) { photo in
                    photoRow(photo)
                }
            }

            if !filtered.protected.isEmpty {
                Section("Protected by your filters") {
                    ForEach(filtered.protected, id: \.photo.id) { entry in
                        HStack {
                            PhotoThumbnailView(itemID: entry.photo.item.id, side: 44)
                            Text(entry.byRule.displayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "shield.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
        }
        .navigationTitle("\(cluster.members.count) similar photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Delete Others") { stageDeletions() }
                    .disabled(deletionCandidates.isEmpty)
            }
        }
    }

    private var deletionCandidates: [ScoredPhoto] {
        filtered.deletionQueue.filter { $0.id != effectiveKeeperID }
            + cluster.members.filter {
                // A previously-recommended keeper becomes deletable when the
                // user overrides the choice — unless a filter protects it.
                $0.id == cluster.recommendedKeeper?.id
                    && $0.id != effectiveKeeperID
                    && !filtered.protected.contains(where: { entry in entry.photo.id == $0.id })
            }
    }

    private func stageDeletions() {
        deletion.stage(deletionCandidates)
    }

    @ViewBuilder
    private func photoRow(_ photo: ScoredPhoto) -> some View {
        let isKeeper = photo.id == effectiveKeeperID
        HStack(alignment: .top, spacing: 12) {
            PhotoThumbnailView(itemID: photo.item.id, side: 88)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if isKeeper {
                        Label("Keep", systemImage: "star.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.yellow)
                    } else {
                        Label("Suggested for deletion", systemImage: "trash")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                Text(String(format: "Quality score: %.2f", photo.score.composite))
                    .font(.caption)
                    .monospacedDigit()

                // Transparency: why this photo lost to the keeper.
                if !isKeeper, let keeper = cluster.recommendedKeeper {
                    ForEach(photo.deletionReasons(comparedTo: keeper), id: \.self) { reason in
                        Text("• \(reason)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture { keeperID = photo.id }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Double-tap to keep this photo instead")
    }
}
