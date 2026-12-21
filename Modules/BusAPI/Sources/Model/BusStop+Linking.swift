import Foundation

extension BusStop {
    /// TAGO answers a nearby search with the same physical stop once per city that
    /// registers it (순천역: 순천 SCB326010285, 여수 YEB326010285, 광양 KYB326010285),
    /// which filled the 10-row page with duplicates. Entries whose id differs only
    /// in the city prefix and that sit at the same place become one stop, shown
    /// under the most common city of the result, with the others in `linkedStops`.
    static func mergingLinkedStops(_ stops: [BusStop]) -> [BusStop] {
        var groups: [[BusStop]] = []
        var indexByKey: [String: [Int]] = [:]
        for stop in stops {
            let key = stop.identityKey
            if let found = indexByKey[key]?.first(where: { groups[$0][0].isNear(stop) }) {
                groups[found].append(stop)
            } else {
                indexByKey[key, default: []].append(groups.count)
                groups.append([stop])
            }
        }

        let counts = stops.compactMap(\.cityCode).reduce(into: [Int: Int]()) { $0[$1, default: 0] += 1 }
        // Ties go to the city that appears first, i.e. nearest.
        let most = counts.values.max()
        let home = stops.compactMap(\.cityCode).first { counts[$0] == most }

        return groups.map { group in
            var primary = group.first { $0.cityCode == home && $0.cityCode != nil } ?? group[0]
            primary.linkedStops = group
                .filter { $0.nodeId != primary.nodeId }
                .map { LinkedStop(cityCode: $0.cityCode, nodeId: $0.nodeId) }
            return primary
        }
    }

    /// The id without its leading city letters: "SCB326010285" → "326010285".
    private var identityKey: String {
        String(nodeId.drop { $0.isLetter })
    }

    private func isNear(_ other: BusStop) -> Bool {
        let meters = hypot(
            (latitude - other.latitude) * 111_000,
            (longitude - other.longitude) * 111_000 * cos(latitude * .pi / 180)
        )
        return meters < 30
    }
}
