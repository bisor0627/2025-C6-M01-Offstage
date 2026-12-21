import Foundation

public extension BusRepository {
    /// Routes through a stop, including those only listed under the stop's
    /// linked entries in other cities. A failing linked entry is skipped; the
    /// stop's own lookup still throws.
    func fetchRoutes(passingThrough stop: BusStop, cityCode: String) async throws -> [BusRoute] {
        async let own = fetchRoutesPassingThroughStop(cityCode: cityCode, nodeId: stop.nodeId)
        let linked = await linkedResults(of: stop) { code, nodeId in
            try await self.fetchRoutesPassingThroughStop(cityCode: code, nodeId: nodeId)
                .map { route in
                    var route = route
                    route.sourceCityCode = Int(code)
                    route.sourceNodeId = nodeId
                    return route
                }
        }

        var routes = try await own
        var seen = Set(routes.map(\.routeId))
        for route in linked.flatMap(\.self) where seen.insert(route.routeId).inserted {
            routes.append(route)
        }
        return routes
    }

    /// Arrivals at a stop and at its linked entries in other cities.
    func fetchArrivals(at stop: BusStop, cityCode: String) async throws -> [BusArrival] {
        async let own = fetchStopArrivals(cityCode: cityCode, nodeId: stop.nodeId)
        let linked = await linkedResults(of: stop) { code, nodeId in
            try await self.fetchStopArrivals(cityCode: code, nodeId: nodeId)
        }
        return try await own + linked.flatMap(\.self)
    }

    private func linkedResults<Item: Sendable>(
        of stop: BusStop,
        _ fetch: @escaping @Sendable (String, String) async throws -> [Item]
    ) async -> [[Item]] {
        await withTaskGroup(of: [Item].self) { group in
            for link in stop.linkedStops {
                guard let code = link.cityCode else { continue }
                group.addTask { await (try? fetch(String(code), link.nodeId)) ?? [] }
            }
            var results: [[Item]] = []
            for await items in group {
                results.append(items)
            }
            return results
        }
    }
}
