import SwiftUI

/// Heavies tab (benchmark parity): largest photos/videos, biggest first.
struct HeaviesView: View {
    @EnvironmentObject private var deletion: DeletionService
    let items: [PhotoItem]

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView(
                        "No oversized files",
                        systemImage: "scalemass",
                        description: Text("Files over 50 MB will show up here.")
                    )
                } else {
                    List(items) { item in
                        HStack {
                            PhotoThumbnailView(itemID: item.id, side: 64)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ByteCountFormatter.string(
                                    fromByteCount: item.fileSizeBytes, countStyle: .file
                                ))
                                .font(.headline)
                                .monospacedDigit()
                                HStack(spacing: 6) {
                                    if item.mediaKind == .video {
                                        Label("Video", systemImage: "video")
                                    } else if item.mediaKind == .livePhoto {
                                        Label("Live Photo", systemImage: "livephoto")
                                    }
                                    if let date = item.creationDate {
                                        Text(date, style: .date)
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                deletion.stage([
                                    ScoredPhoto(
                                        item: item,
                                        score: QualityScore(
                                            sharpness: 0, exposure: 0, noise: 0,
                                            composition: 0, faceQuality: nil, resolution: 0
                                        ),
                                        tags: .empty
                                    )
                                ])
                            } label: {
                                Image(systemName: "trash")
                            }
                            .accessibilityLabel("Delete this file")
                        }
                    }
                }
            }
            .navigationTitle("Heavies")
        }
    }
}
