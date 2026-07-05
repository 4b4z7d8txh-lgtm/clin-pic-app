import Foundation

/// One post-detection exclusion rule (Section 4.4). A photo matched by an
/// active rule is *protected*: it is removed from the deletion queue.
enum SmartFilterRule: Codable, Equatable, Hashable, Sendable {
    /// Protect photos containing a specific tagged person.
    case person(personID: String, displayName: String)
    /// Protect any photo containing at least one detected human.
    case anyPerson
    /// Protect photos containing pets/animals.
    case anyAnimal
    /// Restrict deletion candidates to landscape-only photos
    /// (no people AND no animals may be deleted).
    case landscapesOnly
    /// Protect screenshots and text-heavy documents.
    case screenshotsAndDocuments
    /// Protect photos marked as Favorite.
    case favorites
    /// Protect members of a user-selected album.
    case protectedAlbum(albumID: String, displayName: String)

    /// Does this rule protect the given photo from deletion?
    func protects(_ photo: ScoredPhoto) -> Bool {
        switch self {
        case .person(let personID, _):
            return photo.tags.recognizedPersonIDs.contains(personID)
        case .anyPerson:
            return photo.tags.containsPerson
        case .anyAnimal:
            return photo.tags.containsAnimal
        case .landscapesOnly:
            // Inverted semantics: everything that is NOT landscape-only
            // is protected, leaving only scenery/objects deletable.
            return !photo.tags.isLandscapeOnly
        case .screenshotsAndDocuments:
            return photo.item.isScreenshot || photo.tags.isUtility
        case .favorites:
            return photo.item.isFavorite
        case .protectedAlbum(let albumID, _):
            return photo.item.protectedAlbumIDs.contains(albumID)
        }
    }

    var displayName: String {
        switch self {
        case .person(_, let name): return "Protect \(name)"
        case .anyPerson: return "Protect all people"
        case .anyAnimal: return "Protect animals"
        case .landscapesOnly: return "Landscapes only"
        case .screenshotsAndDocuments: return "Protect screenshots & documents"
        case .favorites: return "Protect Favorites"
        case .protectedAlbum(_, let name): return "Protect album “\(name)”"
        }
    }
}

/// How multiple active rules combine (Section 4.4 requires stackable
/// AND/OR logic).
enum FilterCombination: String, Codable, CaseIterable, Sendable {
    /// A photo is protected if ANY active rule matches it.
    case any
    /// A photo is protected only if ALL active rules match it.
    case all

    var displayName: String {
        switch self {
        case .any: return "Match any rule (OR)"
        case .all: return "Match all rules (AND)"
        }
    }
}

/// A named, persistable set of filter rules (Section 4.4: persist the user's
/// preferred presets for future scans).
struct FilterPreset: Codable, Equatable, Identifiable, Sendable {
    var id: UUID = UUID()
    var name: String
    var rules: [SmartFilterRule]
    var combination: FilterCombination = .any
}
