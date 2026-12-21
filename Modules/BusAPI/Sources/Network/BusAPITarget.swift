import Foundation

public struct BusAPITarget: RelayRequest {
    public let endpoint: Endpoint

    public init(_ endpoint: Endpoint) {
        self.endpoint = endpoint
    }

    /// TAGO through the relay, which adds the service key.
    public var baseURL: URL {
        BusRelay.baseURL.appendingPathComponent("v1/tago")
    }

    public var path: String {
        endpoint.path
    }

    public var queryItems: [URLQueryItem] {
        makeQueryItems(endpoint.parameters) + [URLQueryItem(name: "_type", value: "json")]
    }
}

public extension BusAPITarget {
    /// TAGO returns 10 rows unless numOfRows is sent, which cut busy stops short
    /// (구미역 has 111 routes). Each size is above the largest list seen.
    enum PageSize {
        static let routeLocations = 100
        static let search = 100
        static let stopRoutes = 300
        static let routeStations = 500
        static let stopArrivals = 100
        /// Nearby stops repeat per city (순천역 comes back three times), so 10 rows hold only a few stops.
        static let nearby = 30
    }

    enum Endpoint: Sendable {
        case cityCodes(service: BusAPIService)
        case routeLocations(cityCode: String, routeId: String, page: Int? = nil, rows: Int? = nil)
        case stopSearch(cityCode: String, nodeName: String?, nodeNumber: String?)
        case stopsNearby(latitude: Double, longitude: Double)
        case stopRoutes(cityCode: String, nodeId: String)
        case routeInfo(cityCode: String, routeId: String)
        case routeSearch(cityCode: String, routeNumber: String)
        case routeStations(cityCode: String, routeId: String)
        case stopArrivals(cityCode: String, nodeId: String)
        case routeArrivals(cityCode: String, nodeId: String, routeId: String)

        var service: BusAPIService {
            switch self {
            case let .cityCodes(service):
                service
            case .routeLocations:
                .location
            case .stopSearch, .stopsNearby, .stopRoutes:
                .stop
            case .routeInfo, .routeSearch, .routeStations:
                .route
            case .stopArrivals, .routeArrivals:
                .arrival
            }
        }

        var path: String {
            switch self {
            case let .cityCodes(service):
                switch service {
                case .location:
                    "/BusLcInfoInqireService/getCtyCodeList"
                case .stop:
                    "/BusSttnInfoInqireService/getCtyCodeList"
                case .route:
                    "/BusRouteInfoInqireService/getCtyCodeList"
                case .arrival:
                    "/ArvlInfoInqireService/getCtyCodeList"
                }
            case .routeLocations:
                "/BusLcInfoInqireService/getRouteAcctoBusLcList"
            case .stopSearch:
                "/BusSttnInfoInqireService/getSttnNoList"
            case .stopsNearby:
                "/BusSttnInfoInqireService/getCrdntPrxmtSttnList"
            case .stopRoutes:
                "/BusSttnInfoInqireService/getSttnThrghRouteList"
            case .routeInfo:
                "/BusRouteInfoInqireService/getRouteInfoIem"
            case .routeSearch:
                "/BusRouteInfoInqireService/getRouteNoList"
            case .routeStations:
                "/BusRouteInfoInqireService/getRouteAcctoThrghSttnList"
            case .stopArrivals:
                "/ArvlInfoInqireService/getSttnAcctoArvlPrearngeInfoList"
            case .routeArrivals:
                "/ArvlInfoInqireService/getSttnAcctoSpcifyRouteBusArvlPrearngeInfoList"
            }
        }

        var parameters: [String: (any Sendable)?] {
            switch self {
            case .cityCodes:
                [:]
            case let .routeLocations(cityCode, routeId, page, rows):
                [
                    "cityCode": cityCode,
                    "routeId": routeId,
                    "pageNo": page,
                    "numOfRows": rows ?? PageSize.routeLocations,
                ]
            case let .stopSearch(cityCode, nodeName, nodeNumber):
                [
                    "cityCode": cityCode,
                    "nodeNm": nodeName,
                    "nodeNo": nodeNumber,
                    "numOfRows": PageSize.search,
                ]
            case let .stopsNearby(latitude, longitude):
                [
                    "gpsLati": latitude,
                    "gpsLong": longitude,
                    "numOfRows": PageSize.nearby,
                ]
            case let .stopRoutes(cityCode, nodeId):
                [
                    "cityCode": cityCode,
                    "nodeid": nodeId,
                    "numOfRows": PageSize.stopRoutes,
                ]
            case let .routeInfo(cityCode, routeId):
                [
                    "cityCode": cityCode,
                    "routeId": routeId,
                ]
            case let .routeSearch(cityCode, routeNumber):
                [
                    "cityCode": cityCode,
                    "routeNo": routeNumber,
                    "numOfRows": PageSize.search,
                ]
            case let .routeStations(cityCode, routeId):
                [
                    "cityCode": cityCode,
                    "routeId": routeId,
                    "numOfRows": PageSize.routeStations,
                ]
            case let .stopArrivals(cityCode, nodeId):
                [
                    "cityCode": cityCode,
                    "nodeId": nodeId,
                    "numOfRows": PageSize.stopArrivals,
                ]
            case let .routeArrivals(cityCode, nodeId, routeId):
                [
                    "cityCode": cityCode,
                    "nodeId": nodeId,
                    "routeId": routeId,
                ]
            }
        }
    }
}
