import SwiftUI

@main
struct ClinPicApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(viewModel)
                .environmentObject(viewModel.deletionService)
                .environmentObject(viewModel.settingsStore)
        }
    }
}
