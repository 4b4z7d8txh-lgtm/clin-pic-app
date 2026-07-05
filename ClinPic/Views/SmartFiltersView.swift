import SwiftUI
import PhotosUI

/// The Smart Filters panel (Section 4.4) — the app's key differentiator.
/// Rules are toggleable, stackable with AND/OR logic, show a live count of
/// photos remaining in the deletion queue, and can be saved as presets.
struct SmartFiltersView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var presetName = ""
    @State private var showSavePreset = false
    @State private var personSamples: [PhotosPickerItem] = []
    @State private var newPersonName = ""
    @State private var showTagPerson = false

    private var albums: [(id: String, title: String)] {
        viewModel.library.fetchUserAlbums()
    }

    var body: some View {
        NavigationStack {
            Form {
                liveCount

                Section("Protect people") {
                    toggle(for: .anyPerson)
                    ForEach(viewModel.personMatcher.taggedPeople) { person in
                        toggle(for: .person(personID: person.id, displayName: person.displayName))
                    }
                    Button {
                        showTagPerson = true
                    } label: {
                        Label("Tag a person to protect…", systemImage: "person.crop.circle.badge.plus")
                    }
                }

                Section("Protect content") {
                    toggle(for: .anyAnimal)
                    toggle(for: .landscapesOnly)
                    toggle(for: .screenshotsAndDocuments)
                    toggle(for: .favorites)
                    ForEach(albums, id: \.id) { album in
                        toggle(for: .protectedAlbum(albumID: album.id, displayName: album.title))
                    }
                }

                Section("Combine rules") {
                    Picker("Logic", selection: $viewModel.ruleCombination) {
                        ForEach(FilterCombination.allCases, id: \.self) {
                            Text($0.displayName).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Presets") {
                    ForEach(viewModel.settingsStore.settings.filterPresets) { preset in
                        Button(preset.name) { viewModel.applyPreset(preset) }
                    }
                    Button("Save current rules as preset…") { showSavePreset = true }
                        .disabled(viewModel.activeRules.isEmpty)
                }
            }
            .navigationTitle("Smart Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Save preset", isPresented: $showSavePreset) {
                TextField("Preset name", text: $presetName)
                Button("Save") {
                    viewModel.saveCurrentAsPreset(named: presetName)
                    presetName = ""
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showTagPerson) {
                tagPersonSheet
            }
        }
    }

    /// Live-updating "photos remaining in deletion queue" (Section 4.4).
    private var liveCount: some View {
        Section {
            HStack {
                VStack(alignment: .leading) {
                    Text("\(viewModel.remainingInDeletionQueue)")
                        .font(.largeTitle.bold())
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("photos in deletion queue")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("\(viewModel.protectedByFilters)")
                        .font(.title2.bold())
                        .monospacedDigit()
                        .foregroundStyle(.green)
                    Text("protected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func toggle(for rule: SmartFilterRule) -> some View {
        Toggle(rule.displayName, isOn: Binding(
            get: { viewModel.activeRules.contains(rule) },
            set: { _ in viewModel.toggleRule(rule) }
        ))
    }

    /// Enroll a person from a few sample photos (Section 4.4: tag one or more
    /// people from sample photos).
    private var tagPersonSheet: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Mum)", text: $newPersonName)
                PhotosPicker(
                    "Choose 1–5 clear photos of them",
                    selection: $personSamples,
                    maxSelectionCount: 5,
                    matching: .images
                )
                Button("Tag & Protect") {
                    Task { await enrollPerson() }
                }
                .disabled(newPersonName.isEmpty || personSamples.isEmpty)
            }
            .navigationTitle("Tag a person")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    private func enrollPerson() async {
        let person = TaggedPerson(id: UUID().uuidString, displayName: newPersonName)
        for sample in personSamples {
            guard let data = try? await sample.loadTransferable(type: Data.self),
                  let image = UIImage(data: data)?.cgImage else { continue }
            try? viewModel.personMatcher.enroll(person: person, sampleImage: image)
        }
        viewModel.toggleRule(.person(personID: person.id, displayName: person.displayName))
        newPersonName = ""
        personSamples = []
        showTagPerson = false
    }
}
