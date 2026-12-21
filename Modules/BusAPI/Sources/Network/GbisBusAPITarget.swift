import Foundation

/// 경기도 버스정보(GBIS) requests through the relay, which adds the service key.
/// GBIS only fills in what TAGO lacks for Gyeonggi stops, so only the two
/// lookups that matter are here.
public enum GbisBusAPITarget: Sendable {
    /// 정류소 도착정보 목록 (getBusArrivalListv2)
    case stopArrivals(stationId: String)
    /// 정류소 경유 노선 목록 (getBusStationViaRouteListv2)
    case stopRoutes(stationId: String)
}

extension GbisBusAPITarget: RelayRequest {
    public var baseURL: URL {
        BusRelay.baseURL.appendingPathComponent("v1/gbis")
    }

    public var path: String {
        switch self {
        case .stopArrivals: "/busarrivalservice/v2/getBusArrivalListv2"
        case .stopRoutes: "/busstationservice/v2/getBusStationViaRouteListv2"
        }
    }

    public var queryItems: [URLQueryItem] {
        switch self {
        case let .stopArrivals(stationId), let .stopRoutes(stationId):
            makeQueryItems(["stationId": stationId])
        }
    }
}
