import Foundation

nonisolated struct OSRMRouteClient: Sendable {
    enum RouteError: Error { case unavailable, invalidResponse }

    private struct Response: Decodable {
        struct Route: Decodable {
            struct Geometry: Decodable {
                let type: String
                let coordinates: [[Double]]
            }
            let geometry: Geometry
            let distance: Double
            let duration: Double?
        }
        let code: String
        let routes: [Route]?
        let data_version: String?
    }

    let baseURL: URL?
    var isConfigured: Bool { baseURL?.scheme == "https" && baseURL?.host != nil }

    static func configured() -> Self {
        let value = Bundle.main.object(forInfoDictionaryKey: "BlackBoxOSRMBaseURL") as? String
        return Self(baseURL: value.flatMap { URL(string: $0) })
    }

    func route(waypoints: [PlannedTrip.Endpoint]) async throws -> PlannedRoute {
        guard isConfigured, let baseURL else { throw RouteError.unavailable }
        let url = try Self.requestURL(baseURL: baseURL, waypoints: waypoints)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 12
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(for: URLRequest(url: url, timeoutInterval: 10))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == baseURL.host, http.url?.scheme == "https" else { throw RouteError.unavailable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_000_000 else { throw RouteError.invalidResponse }
            data.append(byte)
        }
        return try Self.decode(data)
    }

    static func requestURL(baseURL: URL, waypoints: [PlannedTrip.Endpoint]) throws -> URL {
        guard (2...(PlannedTrip.maximumStops + 2)).contains(waypoints.count),
              waypoints.allSatisfy(\.isValid) else { throw RouteError.invalidResponse }
        let coordinates = waypoints.map { "\($0.longitude),\($0.latitude)" }.joined(separator: ";")
        let path = baseURL.appending(path: "route/v1/driving").appending(path: coordinates)
        return path.appending(queryItems: [
            URLQueryItem(name: "geometries", value: "geojson"),
            URLQueryItem(name: "overview", value: "simplified"),
            URLQueryItem(name: "steps", value: "false"),
            URLQueryItem(name: "generate_hints", value: "false")
        ])
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    static func decode(_ data: Data) throws -> PlannedRoute {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == "Ok", let route = response.routes?.first,
              route.distance.isFinite, route.distance >= 0,
              route.geometry.type == "LineString", (2...20_000).contains(route.geometry.coordinates.count)
        else { throw RouteError.invalidResponse }

        let points = try route.geometry.coordinates.map { coordinate in
            guard coordinate.count == 2, (-180...180).contains(coordinate[0]), (-90...90).contains(coordinate[1])
            else { throw RouteError.invalidResponse }
            return PlannedRoute.Point(latitude: coordinate[1], longitude: coordinate[0])
        }
        let duration = route.duration.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        return PlannedRoute(points: points, distanceMetres: route.distance, graphVersion: response.data_version, durationSeconds: duration)
    }
}
