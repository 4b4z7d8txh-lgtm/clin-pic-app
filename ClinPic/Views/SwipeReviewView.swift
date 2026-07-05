import SwiftUI

/// Swipe review mode (benchmark "Swipe" tab): left to delete, right to keep,
/// cluster by cluster through the filtered deletion queue.
struct SwipeReviewView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @EnvironmentObject private var deletion: DeletionService

    @State private var queue: [ScoredPhoto] = []
    @State private var offset: CGSize = .zero
    @State private var reviewedCount = 0

    var body: some View {
        NavigationStack {
            Group {
                if let current = queue.first {
                    card(for: current)
                } else {
                    ContentUnavailableView(
                        "All reviewed",
                        systemImage: "checkmark.seal",
                        description: Text(reviewedCount > 0
                            ? "You reviewed \(reviewedCount) photos this session."
                            : "Photos suggested for deletion will appear here.")
                    )
                }
            }
            .navigationTitle("Swipe Review")
            .onAppear { reload() }
            .onChange(of: viewModel.remainingInDeletionQueue) { reload() }
        }
    }

    private func reload() {
        let staged = Set(deletion.stagedPhotos.map(\.id))
        let reviewed = Set(queue.map(\.id))
        queue = viewModel.filteredResult.clusters
            .flatMap(\.deletionQueue)
            .filter { !staged.contains($0.id) }
            .filter { reviewed.isEmpty || reviewed.contains($0.id) }
    }

    private func card(for photo: ScoredPhoto) -> some View {
        VStack(spacing: 16) {
            Text("\(queue.count) photos left to review")
                .font(.footnote)
                .foregroundStyle(.secondary)

            PhotoThumbnailView(itemID: photo.item.id, side: 320)
                .offset(offset)
                .rotationEffect(.degrees(Double(offset.width / 20)))
                .overlay(alignment: .topLeading) {
                    if offset.width < -40 { badge("Delete", color: .red) }
                }
                .overlay(alignment: .topTrailing) {
                    if offset.width > 40 { badge("Keep", color: .green) }
                }
                .gesture(
                    DragGesture()
                        .onChanged { offset = $0.translation }
                        .onEnded { value in
                            if value.translation.width < -100 {
                                swipe(photo, delete: true)
                            } else if value.translation.width > 100 {
                                swipe(photo, delete: false)
                            }
                            withAnimation(.spring) { offset = .zero }
                        }
                )

            if let keeper = keeper(for: photo) {
                VStack(spacing: 2) {
                    ForEach(photo.deletionReasons(comparedTo: keeper), id: \.self) {
                        Text($0).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 40) {
                Button {
                    swipe(photo, delete: true)
                } label: {
                    Image(systemName: "trash.circle.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(.red)
                }
                .accessibilityLabel("Delete this photo")

                Button {
                    swipe(photo, delete: false)
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(.green)
                }
                .accessibilityLabel("Keep this photo")
            }
        }
        .padding()
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.title2.bold())
            .padding(8)
            .background(color.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
            .padding()
    }

    private func keeper(for photo: ScoredPhoto) -> ScoredPhoto? {
        viewModel.filteredResult.clusters
            .first { $0.deletionQueue.contains(where: { $0.id == photo.id }) }?
            .cluster.recommendedKeeper
    }

    private func swipe(_ photo: ScoredPhoto, delete: Bool) {
        if delete { deletion.stage([photo]) }
        reviewedCount += 1
        queue.removeAll { $0.id == photo.id }
    }
}
