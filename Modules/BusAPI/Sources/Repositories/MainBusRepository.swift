import Foundation

public final class MainBusRepository: BusRepository {
    #if DEBUG_MODE
        private let mockRepository = MockBusRepository()
    #endif
    private let realTagoRepository = TagoBusRepository()
    private let realSeoulRepository = SeoulBusRepository()
    private let gbis = GbisBusSupplement()

    private var tagoRepository: BusRepository {
        #if DEBUG_MODE
            shouldUseMock ? mockRepository : realTagoRepository
        #else
            realTagoRepository
        #endif
    }

    private var seoulRepository: BusRepository {
        #if DEBUG_MODE
            shouldUseMock ? mockRepository : realSeoulRepository
        #else
            realSeoulRepository
        #endif
    }

    public init() {}

    /// The GBIS station for a Gyeonggi stop, or nil where GBIS does not apply
    /// (other regions, and mock data).
    private func gbisStationId(cityCode: String, nodeId: String) -> String? {
        guard !shouldUseMock else { return nil }
        return GbisBusSupplement.stationId(cityCode: cityCode, nodeId: nodeId)
    }

    private func capture<Value: Sendable>(_ work: @Sendable () async throws -> Value) async -> Result<Value, Error> {
        do { return try await .success(work()) } catch { return .failure(error) }
    }

    private var shouldUseMock: Bool {
        #if DEBUG_MODE
            UserDefaults.standard.bool(forKey: "useMockData")
        #else
            false
        #endif
    }

    // MARK: - BusRepository conformance

    public func fetchCities(for service: BusAPIService) async throws -> [BusCity] {
        try await tagoRepository.fetchCities(for: service)
    }

    public func fetchRouteLocations(cityCode: String, routeId: String, page: Int?) async throws -> [BusLocation] {
        // GBIS-only routes have no TAGO route to follow, so no bus positions.
        if GbisBusSupplement.isGbisRoute(routeId) {
            return []
        }
        return try await tagoRepository.fetchRouteLocations(cityCode: cityCode, routeId: routeId, page: page)
    }

    public func searchStops(cityCode: String?, nodeName: String?, nodeNumber: String?) async throws -> [BusStop] {
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        return try await repository.searchStops(cityCode: cityCode, nodeName: nodeName, nodeNumber: nodeNumber)
    }

    public func fetchStopsNearby(latitude: Double, longitude: Double, cityCode: String?) async throws -> [BusStop] {
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        return try await repository.fetchStopsNearby(latitude: latitude, longitude: longitude, cityCode: cityCode)
    }

    public func fetchRoutesPassingThroughStop(cityCode: String, nodeId: String) async throws -> [BusRoute] {
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        guard let stationId = gbisStationId(cityCode: cityCode, nodeId: nodeId) else {
            return try await repository.fetchRoutesPassingThroughStop(cityCode: cityCode, nodeId: nodeId)
        }
        async let extra = gbis.routes(stationId: stationId)
        let tago = await capture {
            try await repository.fetchRoutesPassingThroughStop(cityCode: cityCode, nodeId: nodeId)
        }
        let gbisRoutes = await extra
        // TAGO down but GBIS up still gives an answer; both down is TAGO's error.
        if case let .failure(error) = tago, gbisRoutes.isEmpty {
            throw error
        }
        return GbisBusSupplement.mergeRoutes(tago: (try? tago.get()) ?? [], gbis: gbisRoutes)
    }

    public func fetchRouteInfo(cityCode: String, routeId: String) async throws -> BusRoute? {
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        return try await repository.fetchRouteInfo(cityCode: cityCode, routeId: routeId)
    }

    public func searchRoutes(cityCode: String, routeNumber: String) async throws -> [BusRoute] {
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        return try await repository.searchRoutes(cityCode: cityCode, routeNumber: routeNumber)
    }

    public func fetchRouteStations(cityCode: String, routeId: String) async throws -> [BusRouteStation] {
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        return try await repository.fetchRouteStations(cityCode: cityCode, routeId: routeId)
    }

    public func fetchStopArrivals(cityCode: String, nodeId: String) async throws -> [BusArrival] {
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        guard let stationId = gbisStationId(cityCode: cityCode, nodeId: nodeId) else {
            return try await repository.fetchStopArrivals(cityCode: cityCode, nodeId: nodeId)
        }
        async let extra = gbis.arrivals(stationId: stationId, nodeId: nodeId)
        let tago = await capture { try await repository.fetchStopArrivals(cityCode: cityCode, nodeId: nodeId) }
        let gbisArrivals = await extra
        if case let .failure(error) = tago, gbisArrivals.isEmpty {
            throw error
        }
        guard !gbisArrivals.isEmpty else { return try tago.get() }
        // The route list tells which GBIS routes are TAGO routes under another id.
        // The relay keeps it for a day, so this is not an upstream call per refresh.
        let tagoRoutes = await (try? repository.fetchRoutesPassingThroughStop(cityCode: cityCode, nodeId: nodeId)) ?? []
        return GbisBusSupplement.mergeArrivals(
            tago: (try? tago.get()) ?? [],
            gbis: gbisArrivals,
            tagoRoutes: tagoRoutes
        )
    }

    public func fetchRouteArrivals(cityCode: String, nodeId: String, routeId: String) async throws -> [BusArrival] {
        if GbisBusSupplement.isGbisRoute(routeId),
           gbisStationId(cityCode: cityCode, nodeId: nodeId) == nil
        {
            return []
        }
        // On a Gyeonggi stop the merged stop arrivals carry GBIS's buses too.
        if gbisStationId(cityCode: cityCode, nodeId: nodeId) != nil {
            return try await fetchStopArrivals(cityCode: cityCode, nodeId: nodeId).filter { $0.routeId == routeId }
        }
        let repository = cityCode == "1000" ? seoulRepository : tagoRepository
        return try await repository.fetchRouteArrivals(cityCode: cityCode, nodeId: nodeId, routeId: routeId)
    }
}
