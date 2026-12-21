@testable import BusAPI
import Foundation
import Testing

/// 경기도(GBIS) fills in what TAGO leaves out on Gyeonggi stops, and never
/// takes anything away from TAGO's own answer.
struct GbisSupplementTests {
    // MARK: - Which stops, which requests

    @Test
    func gyeonggiStopsMapToGbisStationIds() {
        #expect(GbisBusSupplement.stationId(cityCode: "31020", nodeId: "GGB206000681") == "206000681")
        #expect(GbisBusSupplement.stationId(cityCode: "31010", nodeId: "WNB203000111") == "203000111")
    }

    @Test
    func otherRegionsAndOddIdsDoNotUseGbis() {
        #expect(GbisBusSupplement.stationId(cityCode: "1000", nodeId: "22009") == nil)
        #expect(GbisBusSupplement.stationId(cityCode: "25", nodeId: "DJB8001793") == nil)
        #expect(GbisBusSupplement.stationId(cityCode: "31020", nodeId: "GGBX") == nil)
        #expect(GbisBusSupplement.stationId(cityCode: "31020", nodeId: "") == nil)
    }

    @Test
    func targetsGoThroughTheRelayWithOnlyTheStationId() {
        let arrivals = GbisBusAPITarget.stopArrivals(stationId: "206000681")
        #expect(arrivals.url.path == "/v1/gbis/busarrivalservice/v2/getBusArrivalListv2")
        #expect(arrivals.url.query == "stationId=206000681")
        let routes = GbisBusAPITarget.stopRoutes(stationId: "206000681")
        #expect(routes.url.path == "/v1/gbis/busstationservice/v2/getBusStationViaRouteListv2")
        #expect(!arrivals.url.absoluteString.lowercased().contains("servicekey"))
    }

    // MARK: - Decoding

    @Test
    func routesDecodeFromAListUnderAnyKey() async {
        let json = #"""
        {"response":{"msgHeader":{"resultCode":0},"msgBody":{"busRouteList":[
          {"routeId":222000001,"routeName":"5100","regionName":"성남"},
          {"routeId":"222000002","routeName":"9401"}]}}}
        """#
        let routes = await GbisBusSupplement(transport: StubTransport(body: json)).routes(stationId: "206000681")
        #expect(routes.map(\.routeId) == ["gbis:222000001", "gbis:222000002"])
        #expect(routes.map(\.routeNumber) == ["5100", "9401"])
    }

    @Test
    func aSingleEntryComesAsAnObject() async {
        let json = #"""
        {"response":{"msgHeader":{"resultCode":0},"msgBody":{"busRouteList":
          {"routeId":222000001,"routeName":"5100"}}}}
        """#
        let routes = await GbisBusSupplement(transport: StubTransport(body: json)).routes(stationId: "1")
        #expect(routes.map(\.routeNumber) == ["5100"])
    }

    @Test
    func noResultIsEmptyNotAnError() async {
        let json = #"{"response":{"msgHeader":{"resultCode":4,"resultMessage":"결과가 존재하지 않습니다."}}}"#
        let supplement = GbisBusSupplement(transport: StubTransport(body: json))
        let routes = await supplement.routes(stationId: "1")
        let arrivals = await supplement.arrivals(stationId: "1", nodeId: "GGB1")
        #expect(routes.isEmpty)
        #expect(arrivals.isEmpty)
    }

    @Test
    func arrivalsGiveTheNextTwoBusesInSeconds() async {
        let json = #"""
        {"response":{"msgHeader":{"resultCode":0},"msgBody":{"busArrivalList":[
          {"routeId":222000001,"routeName":"5100","predictTimeSec1":240,"predictTimeSec2":"900",
           "locationNo1":3,"locationNo2":8},
          {"routeId":222000002,"routeName":"9401","predictTime1":7,"locationNo1":5,"predictTime2":"","locationNo2":""}]}}}
        """#
        let supplement = GbisBusSupplement(transport: StubTransport(body: json))
        let arrivals = await supplement.arrivals(stationId: "206000681", nodeId: "GGB206000681")
        #expect(arrivals.count == 3)
        #expect(arrivals[0].estimatedArrivalTime == 240)
        #expect(arrivals[0].remainingStopCount == 3)
        #expect(arrivals[1].estimatedArrivalTime == 900)
        #expect(arrivals[1].remainingStopCount == 8)
        // Minutes only: 7 minutes is 420 seconds. The empty second bus is left out.
        #expect(arrivals[2].estimatedArrivalTime == 420)
        let nodeIds = Set(arrivals.map(\.nodeId))
        #expect(nodeIds == ["GGB206000681"])
    }

    @Test
    func aFailingRelayAddsNothing() async {
        let supplement = GbisBusSupplement(transport: StubTransport(status: 502, body: "{}"))
        let routes = await supplement.routes(stationId: "1")
        let arrivals = await supplement.arrivals(stationId: "1", nodeId: "N")
        #expect(routes.isEmpty)
        #expect(arrivals.isEmpty)
    }

    @Test
    func garbageAddsNothing() async {
        let supplement = GbisBusSupplement(transport: StubTransport(body: "not json"))
        let routes = await supplement.routes(stationId: "1")
        #expect(routes.isEmpty)
    }

    // MARK: - Merging with TAGO

    private func route(_ id: String, _ number: String) -> BusRoute {
        BusRoute(routeId: id, routeNumber: number)
    }

    private func arrival(_ id: String, _ number: String, seconds: Int) -> BusArrival {
        BusArrival(
            routeId: id,
            routeNumber: number,
            nodeId: "GGB1",
            nodeName: "판교역",
            remainingStopCount: 2,
            estimatedArrivalTime: seconds
        )
    }

    @Test
    func routesOnlyGbisKnowsAreAdded() {
        let merged = GbisBusSupplement.mergeRoutes(
            tago: [route("GGB1", "5100"), route("GGB2", "8")],
            gbis: [route("gbis:1", "5100"), route("gbis:2", "1005"), route("gbis:3", " 8 ")]
        )
        #expect(merged.map(\.routeId) == ["GGB1", "GGB2", "gbis:2"])
    }

    @Test
    func tagoStaysUntouchedWhenGbisHasNothing() {
        let tago = [route("GGB1", "5100")]
        #expect(GbisBusSupplement.mergeRoutes(tago: tago, gbis: []) == tago)
        let arrivals = [arrival("GGB1", "5100", seconds: 60)]
        #expect(GbisBusSupplement.mergeArrivals(tago: arrivals, gbis: [], tagoRoutes: tago) == arrivals)
    }

    @Test
    func tagoArrivalsWinAndGbisFillsTheRoutesTheyLack() {
        let tagoRoutes = [route("GGB1", "5100"), route("GGB2", "8")]
        let merged = GbisBusSupplement.mergeArrivals(
            tago: [arrival("GGB1", "5100", seconds: 60)],
            gbis: [
                arrival("gbis:1", "5100", seconds: 90), // TAGO already has 5100
                arrival("gbis:2", "8", seconds: 300), // route TAGO lists, no TAGO bus right now
                arrival("gbis:3", "1005", seconds: 500), // route TAGO does not list
            ],
            tagoRoutes: tagoRoutes
        )
        #expect(merged.map(\.routeId) == ["GGB1", "GGB2", "gbis:3"])
        #expect(merged.map(\.estimatedArrivalTime) == [60, 300, 500])
    }

    @Test
    func gbisOnlyRoutesAreRecognisedByTheirId() {
        #expect(GbisBusSupplement.isGbisRoute("gbis:222000001"))
        #expect(!GbisBusSupplement.isGbisRoute("GGB222000001"))
    }
}

/// Answers every request with a fixed status and body.
private struct StubTransport: RelayTransport {
    var status = 200
    var body: String

    init(status: Int = 200, body: String) {
        self.status = status
        self.body = body
    }

    func send(_: URL) async throws -> RelayResponse {
        RelayResponse(statusCode: status, data: Data(body.utf8))
    }
}
