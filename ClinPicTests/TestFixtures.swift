import Foundation
import CoreLocation
@testable import ClinPic

/// Shared factories for building pipeline inputs in tests.
enum Fixtures {

    static let baseDate = Date(timeIntervalSince1970: 1_750_000_000)

    static func item(
        id: String,
        secondsAfterBase: Double? = 0,
        location: CLLocationCoordinate2D? = nil,
        pixelWidth: Int = 4000,
        pixelHeight: Int = 3000,
        fileSizeBytes: Int64 = 2_000_000,
        isFavorite: Bool = false,
        isScreenshot: Bool = false,
        isEdited: Bool = false,
        mediaKind: MediaKind = .photo,
        protectedAlbumIDs: Set<String> = []
    ) -> PhotoItem {
        var item = PhotoItem(
            id: id,
            creationDate: secondsAfterBase.map { baseDate.addingTimeInterval($0) },
            location: location,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            fileSizeBytes: fileSizeBytes,
            isFavorite: isFavorite,
            isScreenshot: isScreenshot,
            isEdited: isEdited,
            mediaKind: mediaKind
        )
        item.protectedAlbumIDs = protectedAlbumIDs
        return item
    }

    static func score(
        sharpness: Double = 0.8,
        exposure: Double = 0.8,
        noise: Double = 1.0,
        composition: Double = 0.5,
        faceQuality: FaceQualityScore? = nil,
        resolution: Double = 1.0,
        aesthetics: Double? = nil
    ) -> QualityScore {
        QualityScore(
            sharpness: sharpness, exposure: exposure, noise: noise,
            composition: composition, faceQuality: faceQuality,
            resolution: resolution, aesthetics: aesthetics
        )
    }

    static func scored(
        _ item: PhotoItem,
        score: QualityScore? = nil,
        tags: ContentTags = .empty
    ) -> ScoredPhoto {
        ScoredPhoto(item: item, score: score ?? Fixtures.score(), tags: tags)
    }

    /// A 9×8 luminance buffer with a horizontal brightness gradient — every
    /// dHash bit becomes 1 ("left brighter than right" is false everywhere,
    /// so actually 0) unless flipped.
    static func gradientPixels(reversed: Bool = false) -> [UInt8] {
        var pixels: [UInt8] = []
        for _ in 0..<8 {
            for col in 0..<9 {
                let value = UInt8(col * 25)
                pixels.append(reversed ? 225 - value : value)
            }
        }
        return pixels
    }
}
