import SwiftUI

/// Grouped stack view (Section 4.3, mode 3): all clusters as a scrollable
/// grid; tap any stack to expand and adjust individually.
struct ClusterGridView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @EnvironmentObject private var deletion: DeletionService

    let title: String
    let clusters: [FilterEngine.FilteredCluster]

    var body: some View {
        NavigationStack {
            Group {
                if clusters.isEmpty {
                    ContentUnavailableView(
                        "Nothing to clean here",
                        systemImage: "checkmark.circle",
                        description: Text("No \(title.lowercased()) matched the current filters.")
                    )
                } else {
                    list
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // One-tap bulk accept ("Smart Cleanup", Section 4.3 mode 2).
                    Button("Smart Cleanup") {
                        deletion.stage(clusters.flatMap(\.deletionQueue))
                    }
                    .disabled(clusters.allSatisfy(\.deletionQueue.isEmpty))
                }
            }
        }
    }

    private var list: some View {
        List {
            if !viewModel.activeRules.isEmpty {
                filterSummary
            }
            ForEach(clusters) { filtered in
                NavigationLink {
                    ClusterDetailView(filtered: filtered)
                } label: {
                    row(for: filtered)
                }
            }
        }
        .listStyle(.plain)
    }

    /// Live-updating queue count as filters are applied (Section 4.4).
    private var filterSummary: some View {
        HStack {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
            Text("\(viewModel.remainingInDeletionQueue) in deletion queue · \(viewModel.protectedByFilters) protected by filters")
                .font(.footnote)
        }
        .foregroundStyle(.secondary)
        .listRowSeparator(.hidden)
    }

    private func row(for filtered: FilterEngine.FilteredCluster) -> some View {
        let cluster = filtered.cluster
        return HStack(spacing: 12) {
            if let keeper = cluster.recommendedKeeper {
                PhotoThumbnailView(itemID: keeper.item.id, side: 64)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "star.circle.fill")
                            .foregroundStyle(.yellow, .white)
                            .accessibilityLabel("Recommended keeper")
                    }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(cluster.members.count) photos · \(cluster.reason.userDescription)")
                    .font(.subheadline)
                Text("Frees \(ByteCountFormatter.string(fromByteCount: filtered.deletionQueue.reduce(0) { $0 + $1.item.fileSizeBytes }, countStyle: .file)) · \(filtered.deletionQueue.count) to delete"
                     + (filtered.protected.isEmpty ? "" : " · \(filtered.protected.count) protected"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
