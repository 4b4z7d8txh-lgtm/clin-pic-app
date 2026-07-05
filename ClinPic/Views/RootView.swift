import SwiftUI

/// Main navigation: Similars, Bursts, Screenshots, Heavies tabs plus the
/// Smart Filters panel and Settings (Section 6, step 3).
struct RootView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @EnvironmentObject private var deletion: DeletionService
    @State private var showFilters = false
    @State private var showDeletionSummary = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("ClinPic")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        NavigationLink {
                            SettingsView()
                        } label: {
                            Label("Settings", systemImage: "gearshape")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showFilters = true
                        } label: {
                            Label("Smart Filters", systemImage: "line.3.horizontal.decrease.circle")
                                .symbolVariant(viewModel.activeRules.isEmpty ? .none : .fill)
                        }
                        .accessibilityLabel("Smart Filters, \(viewModel.activeRules.count) active")
                    }
                }
                .sheet(isPresented: $showFilters) {
                    SmartFiltersView()
                }
                .sheet(isPresented: $showDeletionSummary) {
                    DeletionSummaryView()
                }
                .safeAreaInset(edge: .bottom) {
                    if !deletion.stagedBatches.isEmpty {
                        stagedBar
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.scanState {
        case .idle:
            startPrompt
        case .needsPermission:
            permissionPrompt
        case .scanning(let progress):
            ScanProgressView(progress: progress) {
                viewModel.cancelScan()
            }
        case .failed(let message):
            ContentUnavailableView(
                "Scan failed", systemImage: "exclamationmark.triangle",
                description: Text(message)
            )
        case .finished:
            resultTabs
        }
    }

    private var startPrompt: some View {
        ContentUnavailableView {
            Label("Find duplicate photos", systemImage: "photo.stack")
        } description: {
            Text("ClinPic scans your library on-device to find duplicates, bursts and screenshots. Nothing ever leaves your phone.")
        } actions: {
            Button("Start Scan") { viewModel.startScan() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var permissionPrompt: some View {
        ContentUnavailableView {
            Label("Photo access needed", systemImage: "lock.shield")
        } description: {
            Text("Allow photo library access in Settings to scan for duplicates. All analysis stays on this device.")
        } actions: {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        }
    }

    private var resultTabs: some View {
        TabView {
            ClusterGridView(
                title: "Similars",
                clusters: viewModel.similarClusters
            )
            .tabItem { Label("Similars", systemImage: "square.on.square") }

            ClusterGridView(
                title: "Bursts",
                clusters: viewModel.burstClusters
            )
            .tabItem { Label("Bursts", systemImage: "timer") }

            ScreenshotsView(screenshots: viewModel.screenshots)
                .tabItem { Label("Screenshots", systemImage: "camera.viewfinder") }

            HeaviesView(items: viewModel.heavies)
                .tabItem { Label("Heavies", systemImage: "scalemass") }

            SwipeReviewView()
                .tabItem { Label("Swipe", systemImage: "hand.draw") }
        }
    }

    /// Running storage summary before confirmation (Section 4.3).
    private var stagedBar: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("\(deletion.stagedPhotos.count) photos staged")
                    .font(.headline)
                Text("Frees \(deletion.stagedBytesFormatted)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Undo") { deletion.undoLastBatch() }
                .buttonStyle(.bordered)
            Button("Review & Delete") { showDeletionSummary = true }
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(.bar)
        .accessibilityElement(children: .combine)
    }
}
