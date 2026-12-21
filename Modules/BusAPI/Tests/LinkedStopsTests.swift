@testable import BusAPI
import Foundation
import Testing

/// The same stop listed under several cities becomes one stop, and the routes
/// that only the neighbouring city lists are still found.
struct LinkedStopsTests {
    private func stop(
        _ id: String,
        _ name: String,
        city: Int,
        lat: Double = 34.94549,
        lon: Double = 127.50257
    ) -> BusStop {
        BusStop(nodeId: id, name: name, number: nil, cityCode: city, latitude: lat, longitude: lon)
    }

    @Test
    func sameStopInThreeCitiesBecomesOne() {
        let stops = [
            stop("SCB326010285", "순천역", city: 36030),
            stop("YEB326010285", "순천역", city: 36020),
            stop("KYB326010285", "순천역", city: 36060),
            stop("SCB326012249", "순천역", city: 36030, lat: 34.94498, lon: 127.50294),
            stop("YEB326012249", "순천역", city: 36020, lat: 34.94498, lon: 127.50294),
        ]
        let merged = BusStop.mergingLinkedStops(stops)
        #expect(merged.map(\.nodeId) == ["SCB326010285", "SCB326012249"])
        #expect(merged[0].linkedStops.map(\.nodeId) == ["YEB326010285", "KYB326010285"])
        #expect(merged[0].linkedStops.map(\.cityCode) == [36020, 36060])
        #expect(merged[1].linkedStops.map(\.nodeId) == ["YEB326012249"])
    }

    @Test
    func resultIsShownUnderTheMostCommonCity() {
        let stops = [
            stop("KYB326010299", "순천역", city: 36060, lat: 34.94599, lon: 127.5011),
            stop("SCB326010299", "순천역서측", city: 36030, lat: 34.94599, lon: 127.5011),
            stop("SCB326010285", "순천역", city: 36030),
        ]
        let merged = BusStop.mergingLinkedStops(stops)
        #expect(merged.map(\.nodeId) == ["SCB326010299", "SCB326010285"])
        #expect(merged[0].name == "순천역서측")
        #expect(merged[0].linkedStops.map(\.nodeId) == ["KYB326010299"])
    }

    @Test
    func differentPlacesWithTheSameIdDigitsStayApart() {
        let stops = [
            stop("AAA100", "가", city: 1, lat: 37.0, lon: 127.0),
            stop("BBB100", "나", city: 2, lat: 35.0, lon: 129.0),
        ]
        #expect(BusStop.mergingLinkedStops(stops).count == 2)
    }

    @Test
    func stopsWithoutLinksAreUnchanged() {
        let stops = [
            stop("GGB206000681", "판교역서편", city: 31020),
            stop("GGB206000682", "판교역동편", city: 31020, lat: 37.4, lon: 127.1),
        ]
        let merged = BusStop.mergingLinkedStops(stops)
        #expect(merged.map(\.nodeId) == stops.map(\.nodeId))
        let hasLinks = merged.contains { !$0.linkedStops.isEmpty }
        #expect(!hasLinks)
    }

    // MARK: - Routes and arrivals through linked entries

    @Test
    func routesIncludeThoseOfTheLinkedCity() async throws {
        let repository = ScriptedRepository(
            routes: ["36030/SCB1": ["51", "66"], "36020/YEB1": ["330", "66"]],
            arrivals: ["36030/SCB1": ["66"], "36020/YEB1": ["330"]]
        )
        var home = stop("SCB1", "순천역", city: 36030)
        home.linkedStops = [.init(cityCode: 36020, nodeId: "YEB1")]

        let routes = try await repository.fetchRoutes(passingThrough: home, cityCode: "36030")
        #expect(routes.map(\.routeNumber) == ["51", "66", "330"])
        let extra = routes.first { $0.routeNumber == "330" }
        #expect(extra?.sourceCityCode == 36020)
        #expect(extra?.sourceNodeId == "YEB1")
        #expect(routes.first?.sourceCityCode == nil)

        let arrivals = try await repository.fetchArrivals(at: home, cityCode: "36030")
        #expect(Set(arrivals.map(\.routeNumber)) == ["66", "330"])
    }

    @Test
    func aFailingLinkedCityIsSkippedButTheOwnStopStillThrows() async throws {
        var home = stop("SCB1", "순천역", city: 36030)
        home.linkedStops = [.init(cityCode: 36020, nodeId: "YEB1")]

        let partial = ScriptedRepository(routes: ["36030/SCB1": ["51"]], failing: ["36020/YEB1"])
        let partialRoutes = try await partial.fetchRoutes(passingThrough: home, cityCode: "36030")
        #expect(partialRoutes.map(\.routeNumber) == ["51"])

        let broken = ScriptedRepository(routes: ["36020/YEB1": ["330"]], failing: ["36030/SCB1"])
        await #expect(throws: (any Error).self) {
            _ = try await broken.fetchRoutes(passingThrough: home, cityCode: "36030")
        }
    }
}

/// Answers route and arrival lookups from a table keyed "city/node".
private struct ScriptedRepository: BusRepository {
    struct Failure: Error {}

    var routes: [String: [String]] = [:]
    var arrivals: [String: [String]] = [:]
    var failing: Set<String> = []

    func fetchRoutesPassingThroughStop(cityCode: String, nodeId: String) async throws -> [BusRoute] {
        let key = "\(cityCode)/\(nodeId)"
        if failing.contains(key) {
            throw Failure()
        }
        return (routes[key] ?? []).map { BusRoute(routeId: "R\($0)", routeNumber: $0) }
    }

    func fetchStopArrivals(cityCode: String, nodeId: String) async throws -> [BusArrival] {
        let key = "\(cityCode)/\(nodeId)"
        if failing.contains(key) {
            throw Failure()
        }
        return try (arrivals[key] ?? []).map { try BusArrival.sample(routeNumber: $0) }
    }

    /// The rest of BusRepository is not used by these tests.
    func fetchCities(for _: BusAPIService) async throws -> [BusCity] {
        []
    }

    func fetchRouteLocations(cityCode _: String, routeId _: String, page _: Int?) async throws -> [BusLocation] {
        []
    }

    func searchStops(cityCode _: String?, nodeName _: String?, nodeNumber _: String?) async throws -> [BusStop] {
        []
    }

    func fetchStopsNearby(latitude _: Double, longitude _: Double, cityCode _: String?) async throws -> [BusStop] {
        []
    }

    func fetchRouteInfo(cityCode _: String, routeId _: String) async throws -> BusRoute? {
        nil
    }

    func searchRoutes(cityCode _: String, routeNumber _: String) async throws -> [BusRoute] {
        []
    }

    func fetchRouteStations(cityCode _: String, routeId _: String) async throws -> [BusRouteStation] {
        []
    }

    func fetchRouteArrivals(cityCode _: String, nodeId _: String, routeId _: String) async throws -> [BusArrival] {
        []
    }
}

private extension BusArrival {
    static func sample(routeNumber: String) throws -> BusArrival {
        let json = """
        {"arrprevstationcnt":1,"arrtime":60,"nodeid":"N","nodenm":"정류장","routeid":"R\(routeNumber)","routeno":"\(routeNumber)"}
        """
        return try JSONDecoder().decode(BusArrival.self, from: Data(json.utf8))
    }
}
