import Foundation

/// A GBIS answer: `response.msgBody` holds one list under a key that differs per
/// operation, and the list collapses to a single object when it has one entry.
/// Decoding takes the first value under `msgBody` that reads as `Item`, so a
/// renamed list key does not break it. No `msgBody` (no result) is an empty list.
struct GbisResponse<Item: Decodable>: Decodable {
    let items: [Item]

    private struct AnyKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil
        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue _: Int) {
            nil
        }
    }

    private enum RootKeys: String, CodingKey { case response }
    private enum ResponseKeys: String, CodingKey { case msgBody }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: RootKeys.self)
        let response = try root.nestedContainer(keyedBy: ResponseKeys.self, forKey: .response)
        guard response.contains(.msgBody),
              let body = try? response.nestedContainer(keyedBy: AnyKey.self, forKey: .msgBody)
        else {
            items = []
            return
        }
        for key in body.allKeys {
            if let list = try? body.decode([Item].self, forKey: key) {
                items = list
                return
            }
            if let single = try? body.decode(Item.self, forKey: key) {
                items = [single]
                return
            }
        }
        items = []
    }
}

/// One route of 정류소 경유노선 목록.
struct GbisRouteDTO: Decodable {
    let routeId: String
    let routeName: String

    private enum CodingKeys: String, CodingKey { case routeId, routeName }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        routeId = try container.decodeFlexibleString(forKey: .routeId)
        routeName = try container.decodeFlexibleString(forKey: .routeName)
    }
}

/// One route of 버스도착정보 목록: the next two buses.
struct GbisArrivalDTO: Decodable {
    let routeId: String
    let routeName: String
    let stationName: String?
    /// Seconds until each of the next two buses, stops left before each.
    let seconds: [Int?]
    let remainingStops: [Int?]

    private enum CodingKeys: String, CodingKey {
        case routeId, routeName, stationName
        case predictTimeSec1, predictTimeSec2
        case predictTime1, predictTime2
        case locationNo1, locationNo2
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        routeId = try container.decodeFlexibleString(forKey: .routeId)
        routeName = try container.decodeFlexibleString(forKey: .routeName)
        stationName = container.decodeOptionalFlexibleString(forKey: .stationName)
        // Seconds when given; older answers only have minutes.
        let first = container.decodeOptionalFlexibleInt(forKey: .predictTimeSec1)
            ?? container.decodeOptionalFlexibleInt(forKey: .predictTime1).map { $0 * 60 }
        let second = container.decodeOptionalFlexibleInt(forKey: .predictTimeSec2)
            ?? container.decodeOptionalFlexibleInt(forKey: .predictTime2).map { $0 * 60 }
        seconds = [first, second]
        remainingStops = [
            container.decodeOptionalFlexibleInt(forKey: .locationNo1),
            container.decodeOptionalFlexibleInt(forKey: .locationNo2),
        ]
    }
}
