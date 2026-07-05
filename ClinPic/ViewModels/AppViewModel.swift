import Foundation
import Photos
import SwiftUI

/// Central observable state: owns the services, runs scans, and applies the
/// smart filters to produce the live deletion queue.
@MainActor
final class AppViewModel: ObservableObject {

    enum ScanState {
        case idle
        case needsPermission
        case scanning(ScanEngine.Progress)
        case finished(ScanEngine.ScanResult)
        case failed(String)
    }

    @Published var scanState: ScanState = .idle

    /// Active smart-filter rules for this review session (Section 4.4:
    /// toggleable per session, stackable).
    @Published var activeRules: [SmartFilterRule] = [] {
        didSet { refilter() }
    }
    @Published var ruleCombination: FilterCombination = .any {
        didSet { refilter() }
    }

    /// Clusters after filtering — what every review mode displays.
    @Published private(set) var filteredResult: FilterEngine.Result = .init(clusters: [])

    let settingsStore: SettingsStore
    let deletionService: DeletionService
    let personMatcher = PersonMatcher()
    let library = PhotoLibraryService()

    private var scanTask: Task<Void, Never>?

    init(settingsStore: SettingsStore? = nil) {
        let store = settingsStore ?? SettingsStore()
        self.settingsStore = store
        self.deletionService = DeletionService(library: library)
        // Restore the persisted filter preset state (Section 4.4).
        self.activeRules = store.settings.lastActiveRules
        self.ruleCombination = store.settings.lastCombination
    }

    var settings: ScanSettings { settingsStore.settings }

    /// Live-updating count required by Section 4.4.
    var remainingInDeletionQueue: Int { filteredResult.remainingDeletionCount }
    var protectedByFilters: Int { filteredResult.protectedCount }
    var reclaimableFormatted: String {
        ByteCountFormatter.string(
            fromByteCount: filteredResult.reclaimableBytes, countStyle: .file
        )
    }

    // MARK: Scanning

    func startScan() {
        scanTask?.cancel()
        scanTask = Task {
            let status = await library.requestAccess()
            guard status == .authorized || status == .limited else {
                scanState = .needsPermission
                return
            }

            let analysis = ImageAnalysisService()
            let engine = ScanEngine(
                library: library,
                analysis: analysis,
                scorer: QualityScorer(analysis: analysis),
                personMatcher: personMatcher,
                cache: try? AnalysisCache.open()
            )

            let protectedAlbums = activeRules.compactMap { rule -> String? in
                if case .protectedAlbum(let id, _) = rule { return id }
                return nil
            }

            do {
                let result = try await engine.scan(
                    settings: settings,
                    protectedAlbumIDs: protectedAlbums
                ) { [weak self] progress in
                    Task { @MainActor in
                        self?.scanState = .scanning(progress)
                    }
                }
                scanState = .finished(result)
                refilter()
            } catch is CancellationError {
                scanState = .idle
            } catch {
                scanState = .failed(error.localizedDescription)
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    // MARK: Filtering

    private func refilter() {
        guard case .finished(let result) = scanState else {
            filteredResult = .init(clusters: [])
            return
        }
        filteredResult = FilterEngine.apply(
            rules: activeRules,
            combination: ruleCombination,
            to: result.clusters
        )
        persistFilterState()
    }

    private func persistFilterState() {
        settingsStore.settings.lastActiveRules = activeRules
        settingsStore.settings.lastCombination = ruleCombination
    }

    func toggleRule(_ rule: SmartFilterRule) {
        if let index = activeRules.firstIndex(of: rule) {
            activeRules.remove(at: index)
        } else {
            activeRules.append(rule)
        }
    }

    func applyPreset(_ preset: FilterPreset) {
        activeRules = preset.rules
        ruleCombination = preset.combination
    }

    func saveCurrentAsPreset(named name: String) {
        settingsStore.settings.filterPresets.append(
            FilterPreset(name: name, rules: activeRules, combination: ruleCombination)
        )
    }

    // MARK: Bulk action ("Smart Cleanup", Section 4.3)

    /// Accepts the recommendation for every filtered cluster in one tap.
    func smartCleanup() {
        let all = filteredResult.clusters.flatMap(\.deletionQueue)
        deletionService.stage(all)
    }

    /// Convenience buckets for the tab bar.
    var similarClusters: [FilterEngine.FilteredCluster] {
        filteredResult.clusters.filter {
            $0.cluster.reason == .nearDuplicate || $0.cluster.reason == .exactDuplicate
        }
    }
    var burstClusters: [FilterEngine.FilteredCluster] {
        filteredResult.clusters.filter { $0.cluster.reason == .burst }
    }
    var screenshots: [ScoredPhoto] {
        guard case .finished(let result) = scanState else { return [] }
        return result.screenshots
    }
    var heavies: [PhotoItem] {
        guard case .finished(let result) = scanState else { return [] }
        return result.heavies
    }
}
