import Foundation

/// How aggressively near-duplicates are grouped (Section 4.1).
enum SimilaritySensitivity: String, Codable, CaseIterable, Sendable {
    case strict
    case balanced
    case loose

    /// Maximum Hamming distance between 64-bit perceptual hashes for two
    /// photos to be considered near-duplicates.
    var maxHammingDistance: Int {
        switch self {
        case .strict: return 5
        case .balanced: return 10
        case .loose: return 16
        }
    }

    /// Maximum `VNFeaturePrintObservation.computeDistance` value for two
    /// photos to be considered similar (lower distance = more similar).
    var maxFeaturePrintDistance: Float {
        switch self {
        case .strict: return 0.35
        case .balanced: return 0.55
        case .loose: return 0.80
        }
    }

    var displayName: String { rawValue.capitalized }
}

/// All user-tunable knobs (Section 7 deliverable: settings screen for
/// time-window threshold, sensitivity, score weights, filter presets).
struct ScanSettings: Codable, Equatable, Sendable {
    /// Burst clustering window in seconds. Default 5, range 1...30 (Section 4.1).
    var burstWindowSeconds: Double = 5
    var sensitivity: SimilaritySensitivity = .balanced
    var weights: QualityWeights = .default
    /// Use GPS proximity as a secondary grouping confidence signal.
    var useLocationSignal: Bool = true
    /// Include videos and Live Photos in the scan (surfaced in Heavies/Lives).
    var includeVideos: Bool = false
    var filterPresets: [FilterPreset] = []
    /// Rules that were active at the end of the last session, restored on launch.
    var lastActiveRules: [SmartFilterRule] = []
    var lastCombination: FilterCombination = .any

    static let burstWindowRange: ClosedRange<Double> = 1...30

    mutating func clamp() {
        burstWindowSeconds = min(
            max(burstWindowSeconds, Self.burstWindowRange.lowerBound),
            Self.burstWindowRange.upperBound
        )
    }
}

/// UserDefaults-backed persistence for settings.
@MainActor
final class SettingsStore: ObservableObject {
    private static let key = "com.clinpic.settings"

    @Published var settings: ScanSettings {
        didSet { persist() }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           var stored = try? JSONDecoder().decode(ScanSettings.self, from: data) {
            stored.clamp()
            settings = stored
        } else {
            settings = ScanSettings()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
