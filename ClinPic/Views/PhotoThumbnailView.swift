import SwiftUI
import Photos

/// Async thumbnail for a `PhotoItem`, loaded through `PHCachingImageManager`.
struct PhotoThumbnailView: View {
    let itemID: String
    var side: CGFloat = 110

    @State private var image: UIImage?

    private static let manager = PHCachingImageManager()

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay(ProgressView())
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .task(id: itemID) { await load() }
    }

    private func load() async {
        guard let asset = PHAsset.fetchAssets(
            withLocalIdentifiers: [itemID], options: nil
        ).firstObject else { return }

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast

        let scale = await UIScreen.main.scale
        let target = CGSize(width: side * scale, height: side * scale)

        Self.manager.requestImage(
            for: asset, targetSize: target, contentMode: .aspectFill, options: options
        ) { result, _ in
            if let result {
                Task { @MainActor in image = result }
            }
        }
    }
}
