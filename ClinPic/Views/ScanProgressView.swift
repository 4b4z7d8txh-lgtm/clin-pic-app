import SwiftUI

/// Visible, cancellable progress indication (Section 5 performance
/// requirement: resumable/interruptible with progress shown).
struct ScanProgressView: View {
    let progress: ScanEngine.Progress
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            if progress.total > 0 {
                ProgressView(
                    value: Double(progress.completed),
                    total: Double(progress.total)
                ) {
                    Text(progress.phase.rawValue)
                        .font(.headline)
                } currentValueLabel: {
                    Text("\(progress.completed) of \(progress.total)")
                        .monospacedDigit()
                }
                .progressViewStyle(.linear)
                .padding(.horizontal, 40)
            } else {
                ProgressView(progress.phase.rawValue)
                    .font(.headline)
            }
            Text("Analysis runs entirely on this device.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", role: .cancel, action: onCancel)
                .padding(.bottom)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Scanning, \(progress.phase.rawValue), \(progress.completed) of \(progress.total)"
        )
    }
}
