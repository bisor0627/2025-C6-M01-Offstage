import Foundation
import Logging

/// 경기도 버스정보(GBIS) as a supplement to TAGO for Gyeonggi stops: it lists the
/// 광역·시외 routes and buses TAGO leaves out. It never replaces TAGO. Whatever
/// TAGO already has wins, and a failing GBIS call only means nothing is added.
public struct GbisBusSupplement: Sendable {
    /// Route ids that only GBIS knows start with this, so the arrival and
    /// location lookups can tell which service to ask.
    public static let routeIdPrefix = "gbis:"

    private let transport: RelayTransport
    private let decoder: JSONDecoder
    private let logger = Logger(label: "BusAPI.GbisBusSupplement")

    public init(transport: RelayTransport = URLSessionTransport(), decoder: JSONDecoder = JSONDecoder()) {
        self.transport = transport
        self.decoder = decoder
    }

    // MARK: - Which stops GBIS can answer for

    /// The GBIS station id for a TAGO Gyeonggi stop (city codes 31xxx): the
    /// digits of the TAGO node id, e.g. `GGB206000681` → `206000681`.
    public static func stationId(cityCode: String, nodeId: String) -> String? {
        guard cityCode.count == 5, cityCode.hasPrefix("31") else { return nil }
        let digits = nodeId.drop { $0.isLetter }
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        return String(digits)
    }

    public static func isGbisRoute(_ routeId: String) -> Bool {
        routeId.hasPrefix(routeIdPrefix)
    }

    // MARK: - Requests

    /// Routes through the stop. Empty on any failure.
    public func routes(stationId: String) async -> [BusRoute] {
        do {
            let response = try await transport.response(for: GbisBusAPITarget.stopRoutes(stationId: stationId))
            let body = try decoder.decode(GbisResponse<GbisRouteDTO>.self, from: response.data)
            return body.items.map { BusRoute(routeId: Self.routeIdPrefix + $0.routeId, routeNumber: $0.routeName) }
        } catch {
            logger.warning("GBIS routes failed for \(stationId): \(error)")
            return []
        }
    }

    /// The next buses of every route at the stop, as arrivals at `nodeId`.
    /// Empty on any failure.
    public func arrivals(stationId: String, nodeId: String) async -> [BusArrival] {
        do {
            let response = try await transport.response(for: GbisBusAPITarget.stopArrivals(stationId: stationId))
            let body = try decoder.decode(GbisResponse<GbisArrivalDTO>.self, from: response.data)
            return body.items.flatMap { dto in
                zip(dto.seconds, dto.remainingStops).compactMap { seconds, stops in
                    guard seconds != nil || stops != nil else { return nil }
                    return BusArrival(
                        routeId: Self.routeIdPrefix + dto.routeId,
                        routeNumber: dto.routeName,
                        nodeId: nodeId,
                        nodeName: dto.stationName ?? "",
                        remainingStopCount: stops,
                        estimatedArrivalTime: seconds
                    )
                }
            }
        } catch {
            logger.warning("GBIS arrivals failed for \(stationId): \(error)")
            return []
        }
    }

    // MARK: - Merging with TAGO

    /// Route numbers compare without spaces and case, so `5100` and ` 5100 ` match.
    static func numberKey(_ routeNumber: String) -> String {
        routeNumber.filter { !$0.isWhitespace }.lowercased()
    }

    /// TAGO's routes, plus GBIS routes whose number TAGO does not list.
    static func mergeRoutes(tago: [BusRoute], gbis: [BusRoute]) -> [BusRoute] {
        var known = Set(tago.map { numberKey($0.routeNumber) })
        var merged = tago
        for route in gbis where known.insert(numberKey(route.routeNumber)).inserted {
            merged.append(route)
        }
        return merged
    }

    /// TAGO's arrivals, plus GBIS arrivals for routes TAGO has no arrival for.
    /// A GBIS arrival of a route TAGO lists is filed under TAGO's route id, so
    /// the screen that matches arrivals to routes by id finds it.
    static func mergeArrivals(tago: [BusArrival], gbis: [BusArrival], tagoRoutes: [BusRoute]) -> [BusArrival] {
        let covered = Set(tago.map { numberKey($0.routeNumber) })
        let tagoIds = Dictionary(
            tagoRoutes.map { (numberKey($0.routeNumber), $0.routeId) },
            uniquingKeysWith: { first, _ in first }
        )
        let added = gbis.compactMap { arrival -> BusArrival? in
            let key = numberKey(arrival.routeNumber)
            guard !covered.contains(key) else { return nil }
            return BusArrival(
                routeId: tagoIds[key] ?? arrival.routeId,
                routeNumber: arrival.routeNumber,
                nodeId: arrival.nodeId,
                nodeName: arrival.nodeName,
                remainingStopCount: arrival.remainingStopCount,
                estimatedArrivalTime: arrival.estimatedArrivalTime
            )
        }
        return tago + added
    }
}
