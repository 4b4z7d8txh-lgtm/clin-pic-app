import Foundation
import CoreLocation

/// Groups photos captured within a sliding time window into candidate burst
/// sets (Section 4.1). Pure Swift, no PhotoKit — fully unit-testable.
enum TimestampClusterer {

    /// Maximum distance (metres) between shots for the optional GPS signal to
    /// keep them in the same burst.
    static let maxBurstDistanceMeters: CLLocationDistance = 100

    /// Groups `items` into candidate burst clusters.
    ///
    /// - Photos with no `creationDate` cannot participate in time clustering
    ///   and are returned in `unclustered` (edge case required by Section 7).
    /// - The window "slides": each photo joins the current cluster if it was
    ///   taken within `windowSeconds` of the *previous* photo, so a burst of
    ///   20 shots over 30 seconds still forms one cluster.
    /// - When `useLocation` is true and both neighbouring shots carry GPS,
    ///   a large jump in location splits the cluster even inside the window.
    static func cluster(
        _ items: [PhotoItem],
        windowSeconds: Double,
        useLocation: Bool = true
    ) -> (clusters: [[PhotoItem]], unclustered: [PhotoItem]) {
        let dated = items.filter { $0.creationDate != nil }
            .sorted { $0.creationDate! < $1.creationDate! }
        let undated = items.filter { $0.creationDate == nil }

        var clusters: [[PhotoItem]] = []
        var current: [PhotoItem] = []

        for item in dated {
            guard let last = current.last, let lastDate = last.creationDate,
                  let date = item.creationDate else {
                current = [item]
                continue
            }

            let withinWindow = date.timeIntervalSince(lastDate) <= windowSeconds
            let nearby = !useLocation || isNearby(last, item)

            if withinWindow && nearby {
                current.append(item)
            } else {
                if current.count >= 2 { clusters.append(current) }
                current = [item]
            }
        }
        if current.count >= 2 { clusters.append(current) }

        return (clusters, undated)
    }

    private static func isNearby(_ a: PhotoItem, _ b: PhotoItem) -> Bool {
        guard let la = a.location, let lb = b.location else {
            // Missing GPS on either side: don't split on location.
            return true
        }
        let locA = CLLocation(latitude: la.latitude, longitude: la.longitude)
        let locB = CLLocation(latitude: lb.latitude, longitude: lb.longitude)
        return locA.distance(from: locB) <= maxBurstDistanceMeters
    }
}
