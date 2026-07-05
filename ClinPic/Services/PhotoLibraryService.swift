import Foundation
import Photos
import UIKit

/// Thin PhotoKit wrapper (Section 8.1). The rest of the app talks to
/// `PhotoItem`, never to `PHAsset` directly, keeping the pipeline testable.
final class PhotoLibraryService: NSObject, @unchecked Sendable {

    enum LibraryError: Error {
        case accessDenied
        case assetNotFound
    }

    private let imageManager = PHCachingImageManager()

    // MARK: Authorization

    /// Requests `.readWrite` access, honouring limited-library mode.
    func requestAccess() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    // MARK: Enumeration

    /// Snapshots the library into `PhotoItem`s.
    func fetchAllItems(includeVideos: Bool) -> [PhotoItem] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        if !includeVideos {
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        }

        let result = PHAsset.fetchAssets(with: options)
        var items: [PhotoItem] = []
        items.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            items.append(Self.makeItem(from: asset))
        }
        return items
    }

    private static func makeItem(from asset: PHAsset) -> PhotoItem {
        let resources = PHAssetResource.assetResources(for: asset)
        let primary = resources.first { $0.type == .photo || $0.type == .video }
            ?? resources.first
        let size = (primary?.value(forKey: "fileSize") as? Int64) ?? 0
        // An adjusted/edited asset carries a full-size render resource.
        let isEdited = resources.contains {
            $0.type == .fullSizePhoto || $0.type == .adjustmentData
        }

        let kind: MediaKind
        if asset.mediaType == .video {
            kind = .video
        } else if asset.mediaSubtypes.contains(.photoLive) {
            kind = .livePhoto
        } else {
            kind = .photo
        }

        return PhotoItem(
            id: asset.localIdentifier,
            creationDate: asset.creationDate,
            location: asset.location?.coordinate,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            fileSizeBytes: size,
            isFavorite: asset.isFavorite,
            isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
            isEdited: isEdited,
            mediaKind: kind
        )
    }

    // MARK: Pixel access

    /// Loads a downsampled `CGImage` for analysis (hashing, Vision requests).
    /// Analysis never needs full resolution; 1024px keeps memory flat across
    /// 10k+ photo scans (Section 5 performance requirement).
    func requestAnalysisImage(
        for itemID: String,
        maxDimension: CGFloat = 1024
    ) async throws -> CGImage {
        guard let asset = PHAsset.fetchAssets(
            withLocalIdentifiers: [itemID], options: nil
        ).firstObject else {
            throw LibraryError.assetNotFound
        }

        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = false // on-device only (Section 5)
        options.isSynchronous = false
        options.resizeMode = .fast

        return try await withCheckedThrowingContinuation { continuation in
            imageManager.requestImage(
                for: asset,
                targetSize: CGSize(width: maxDimension, height: maxDimension),
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                if let cgImage = image?.cgImage {
                    continuation.resume(returning: cgImage)
                } else if (info?[PHImageResultIsDegradedKey] as? Bool) != true {
                    continuation.resume(throwing: LibraryError.assetNotFound)
                }
                // Degraded intermediate callbacks are ignored; the final
                // high-quality callback resolves the continuation.
            }
        }
    }

    /// Streams the original asset bytes for exact-duplicate hashing.
    func requestOriginalData(for itemID: String) async throws -> Data {
        guard let asset = PHAsset.fetchAssets(
            withLocalIdentifiers: [itemID], options: nil
        ).firstObject,
            let resource = PHAssetResource.assetResources(for: asset)
                .first(where: { $0.type == .photo || $0.type == .video })
        else {
            throw LibraryError.assetNotFound
        }

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false

        return try await withCheckedThrowingContinuation { continuation in
            var data = Data()
            PHAssetResourceManager.default().requestData(
                for: resource, options: options
            ) { chunk in
                data.append(chunk)
            } completionHandler: { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: data)
                }
            }
        }
    }

    // MARK: Deletion

    /// Deletes assets via PhotoKit. iOS shows a system confirmation sheet and
    /// routes everything to the "Recently Deleted" album with a 30-day
    /// recovery window — satisfying Section 4.3's recoverable-trash rule.
    func deleteAssets(itemIDs: [String]) async throws {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: itemIDs, options: nil)
        guard assets.count > 0 else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }

    // MARK: Albums

    /// User-created albums, for the protected-albums filter.
    func fetchUserAlbums() -> [(id: String, title: String)] {
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .albumRegular, options: nil
        )
        var albums: [(String, String)] = []
        collections.enumerateObjects { collection, _, _ in
            albums.append((collection.localIdentifier, collection.localizedTitle ?? "Untitled"))
        }
        return albums
    }

    /// Asset IDs contained in the given albums, used to stamp
    /// `PhotoItem.protectedAlbumIDs`.
    func assetIDs(inAlbums albumIDs: [String]) -> [String: Set<String>] {
        var membership: [String: Set<String>] = [:]
        let collections = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: albumIDs, options: nil
        )
        collections.enumerateObjects { collection, _, _ in
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            assets.enumerateObjects { asset, _, _ in
                membership[asset.localIdentifier, default: []].insert(collection.localIdentifier)
            }
        }
        return membership
    }
}
