import SwiftUI

/// Settings screen (Section 7 deliverable): time-window threshold, similarity
/// sensitivity, quality-score weights and filter presets.
struct SettingsView: View {
    @EnvironmentObject private var store: SettingsStore

    var body: some View {
        Form {
            Section("Burst detection") {
                VStack(alignment: .leading) {
                    Text("Time window: \(Int(store.settings.burstWindowSeconds))s")
                    Slider(
                        value: $store.settings.burstWindowSeconds,
                        in: ScanSettings.burstWindowRange,
                        step: 1
                    ) {
                        Text("Burst time window")
                    } minimumValueLabel: {
                        Text("1s")
                    } maximumValueLabel: {
                        Text("30s")
                    }
                }
                Toggle("Use location to confirm bursts", isOn: $store.settings.useLocationSignal)
            }

            Section("Similarity sensitivity") {
                Picker("Sensitivity", selection: $store.settings.sensitivity) {
                    ForEach(SimilaritySensitivity.allCases, id: \.self) {
                        Text($0.displayName).tag($0)
                    }
                }
                .pickerStyle(.segmented)
                Text("Strict groups only obvious duplicates; Loose also catches edited or recompressed copies.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Quality score weights") {
                weightSlider("Sharpness", value: $store.settings.weights.sharpness)
                weightSlider("Exposure", value: $store.settings.weights.exposure)
                weightSlider("Noise", value: $store.settings.weights.noise)
                weightSlider("Composition", value: $store.settings.weights.composition)
                weightSlider("Face quality", value: $store.settings.weights.faceQuality)
                weightSlider("Resolution", value: $store.settings.weights.resolution)
                Button("Reset to defaults") {
                    store.settings.weights = .default
                }
            }

            Section("Scan scope") {
                Toggle("Include videos & Live Photos", isOn: $store.settings.includeVideos)
            }

            Section("Filter presets") {
                if store.settings.filterPresets.isEmpty {
                    Text("Save active filters as a preset from the Smart Filters panel.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.settings.filterPresets) { preset in
                        Text(preset.name)
                    }
                    .onDelete { offsets in
                        store.settings.filterPresets.remove(atOffsets: offsets)
                    }
                }
            }

            Section("Privacy") {
                Label(
                    "All analysis — hashing, face and animal detection, quality scoring — runs entirely on this device. Nothing is uploaded anywhere.",
                    systemImage: "lock.shield"
                )
                .font(.footnote)
            }
        }
        .navigationTitle("Settings")
    }

    private func weightSlider(_ label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading) {
            Text("\(label): \(value.wrappedValue, format: .percent.precision(.fractionLength(0)))")
                .font(.subheadline)
            Slider(value: value, in: 0...0.5, step: 0.05) {
                Text(label)
            }
        }
    }
}
