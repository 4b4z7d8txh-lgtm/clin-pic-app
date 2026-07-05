import SwiftUI

/// Final confirmation before committing staged deletions (Section 4.3):
/// shows the storage that will be freed, allows per-photo unstaging and
/// batch undo, then routes everything to the system's recoverable trash.
struct DeletionSummaryView: View {
    @EnvironmentObject private var deletion: DeletionService
    @Environment(\.dismiss) private var dismiss

    @State private var committing = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "internaldrive")
                        Text("This will free **\(deletion.stagedBytesFormatted)**")
                        Spacer()
                    }
                    Label(
                        "Deleted photos go to Recently Deleted and can be restored for 30 days.",
                        systemImage: "arrow.uturn.backward.circle"
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Section("\(deletion.stagedPhotos.count) photos to delete") {
                    ForEach(deletion.stagedPhotos) { photo in
                        HStack {
                            PhotoThumbnailView(itemID: photo.item.id, side: 54)
                            VStack(alignment: .leading) {
                                Text(ByteCountFormatter.string(
                                    fromByteCount: photo.item.fileSizeBytes, countStyle: .file
                                ))
                                .font(.caption)
                                if let date = photo.item.creationDate {
                                    Text(date, style: .date)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button {
                                deletion.unstage(photoID: photo.id)
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                            }
                            .accessibilityLabel("Keep this photo")
                        }
                    }
                }
            }
            .navigationTitle("Review deletion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .destructive) {
                        Task { await commit() }
                    } label: {
                        if committing {
                            ProgressView()
                        } else {
                            Text("Delete All")
                        }
                    }
                    .disabled(committing || deletion.stagedPhotos.isEmpty)
                }
            }
            .alert("Couldn't delete", isPresented: .init(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func commit() async {
        committing = true
        defer { committing = false }
        do {
            try await deletion.commit()
            dismiss()
        } catch {
            // User declined the system sheet, or PhotoKit failed.
            errorMessage = error.localizedDescription
        }
    }
}
