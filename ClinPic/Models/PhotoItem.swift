import Foundation
import CoreLocation

/// Media kind of a library asset. Videos and Live Photos are carried through
/// the pipeline so they can be surfaced in Heavies/Lives even though the
/// similarity engine only clusters still frames.
enum MediaKind: String, Codable, Sendable {
    case photo
    case video
    case livePhoto
}

/// A platform-independent snapshot of a library asset.
///
/// This is the unit the whole analysis pipeline operates on. It deliberately
/// mirrors the `PHAsset` fields we need (and nothing more) so the detection,
/// scoring and filter engines are pure Swift and fully unit-testable without
/// PhotoKit.
struct PhotoItem: Identifiable, Hashable, Sendable {
    /// `PHAsset.localIdentifier` on device; any unique string in tests.
    let id: String
    let creationDate: Date?
    let location: CLLocationCoordinate2D?
    let pixelWidth: Int
    let pixelHeight: Int
    /// Size in bytes of the primary asset resource (0 when unknown).
    let fileSizeBytes: Int64
    let isFavorite: Bool
    let isScreenshot: Bool
    /// True when the asset has adjustment data / is an edited derivative.
    let isEdited: Bool
    let mediaKind: MediaKind
    /// Identifiers of user-selected albums this asset belongs to (filled in
    /// lazily; only queried for albums the user marked as protected).
    var protectedAlbumIDs: Set<String> = []

    var pixelCount: Int { pixelWidth * pixelHeight }

    // Identity-based equality: two snapshots of the same asset are the same
    // photo even if lazily-filled fields (album membership) differ.
    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
