import SwiftUI

/// Screenshots tab (benchmark parity): auto-grouped screenshots for quick
/// bulk deletion.
struct ScreenshotsView: View {
    @EnvironmentObject private var deletion: DeletionService
    let screenshots: [ScoredPhoto]

    @State private var selected: Set<String> = []

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    var body: some View {
        NavigationStack {
            Group {
                if screenshots.isEmpty {
                    ContentUnavailableView(
                        "No screenshots found",
                        systemImage: "camera.viewfinder"
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(screenshots) { shot in
                                cell(shot)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Screenshots")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(selected.count == screenshots.count ? "Deselect All" : "Select All") {
                        if selected.count == screenshots.count {
                            selected.removeAll()
                        } else {
                            selected = Set(screenshots.map(\.id))
                        }
                    }
                    Button("Delete") {
                        deletion.stage(screenshots.filter { selected.contains($0.id) })
                        selected.removeAll()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }

    private func cell(_ shot: ScoredPhoto) -> some View {
        PhotoThumbnailView(itemID: shot.item.id, side: 100)
            .overlay(alignment: .topTrailing) {
                Image(systemName: selected.contains(shot.id)
                      ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(.white, .blue)
                    .padding(6)
            }
            .onTapGesture {
                if selected.contains(shot.id) {
                    selected.remove(shot.id)
                } else {
                    selected.insert(shot.id)
                }
            }
            .accessibilityLabel(
                selected.contains(shot.id) ? "Screenshot, selected" : "Screenshot"
            )
            .accessibilityHint("Double-tap to toggle selection")
    }
}
