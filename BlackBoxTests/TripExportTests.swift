import Foundation
import ImageIO
import MapKit
import Security
import Testing
@testable import BlackBox

@MainActor
struct TripExportTests {
    @Test func launchCleanupRemovesAbandonedSharesWithoutTouchingOtherFiles() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let shares = TemporaryShareFiles.directory(in: root)
        try FileManager.default.createDirectory(at: shares, withIntermediateDirectories: true)
        let source = root.appending(path: "source.mp4")
        let abandoned = shares.appending(path: "Trip-Route.gpx")
        try Data([1]).write(to: source)
        try Data([2]).write(to: abandoned)

        try await TemporaryShareFiles.recover(in: root)
        try await TemporaryShareFiles.recover(in: root)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(!FileManager.default.fileExists(atPath: abandoned.path))
    }

    @Test func encodesAntimeridianUsingTheGPXLongitudeRange() throws {
        let longitudes = [179.99999, 179.9999999999, 180.0, -180.0]
        let fixes = longitudes.enumerated().map { index, longitude in
            RecordedRoute.Fix(id: index, timestamp: Date(timeIntervalSince1970: Double(index)),
                              latitude: 0, longitude: longitude, speedKmh: nil)
        }
        let route = RecordedRoute(
            fixes: fixes, sections: [.init(id: 0, coordinates: fixes.map(\.coordinate), lastFixID: fixes.count - 1)],
            coverage: .recorded, region: MKCoordinateRegion()
        )
        let encoded = try TripGPXEncoder.encode(route)
        let data = try #require(encoded)
        let parser = XMLParser(data: data)
        let reader = GPXReader()
        parser.delegate = reader
        #expect(parser.parse())
        #expect(reader.longitudes == [[179.99999, -180, -180, -180]])
    }

    @Test func exportsOriginalFixesInSeparateSegmentsAndCreatesPNGWithoutGPSMetadata() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = "blackbox-export-test.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: directory)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }

        let database = try DatabaseManager(
            databaseURL: directory.appending(path: "export.sqlite"),
            locationKeyStore: LocationEncryptionKeyStore(service: service)
        )
        let start = Date(timeIntervalSince1970: 1_770_000_000)
        let session = Session(startTime: start, endTime: start.addingTimeInterval(60), status: "completed", recordingMode: .noMedia)
        try await database.saveSession(session)
        let routeFixes: [TripTraceFix] = [
            fix(0, longitude: -0.21),
            fix(2, longitude: -0.209),
            fix(24, longitude: -0.205, boundary: .pause),
            fix(26, longitude: -0.204),
            fix(52, longitude: -0.201, boundary: .gpsGap)
        ]
        try await database.saveTraceBatch(TripTraceBatch(sessionID: session.id, sequence: 0, fixes: routeFixes))
        let metrics = TripExportRequest.Metrics(duration: "00:01:00", distance: "300 m",
                                                averageSpeed: "20 km/h", topSpeed: "30 km/h", hasSpeed: true)
        let exporter = TripExportService(database: database)
        let gpxRequest = TripExportRequest(sessionID: session.id, format: .gpx, metrics: metrics)
        let gpx = try await exporter.file(for: gpxRequest)
        defer { try? FileManager.default.removeItem(at: gpx) }
        let parser = try #require(XMLParser(contentsOf: gpx))
        let reader = GPXReader()
        parser.delegate = reader
        #expect(parser.parse())
        #expect(reader.longitudes == [[-0.21, -0.209], [-0.205, -0.204], [-0.201]])
        #expect(reader.times == routeFixes.map {
            $0.timestamp.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        })

        let imageRequest = TripExportRequest(sessionID: session.id, format: .summaryImage, metrics: metrics)
        let png = try await exporter.file(for: imageRequest)
        defer { try? FileManager.default.removeItem(at: png) }
        let image = try #require(CGImageSourceCreateWithURL(png as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any])
        #expect(png.pathExtension == "png")
        #expect(properties[kCGImagePropertyGPSDictionary as String] == nil)
        #expect((properties[kCGImagePropertyPixelWidth as String] as? Int) == 1080)
        #expect((properties[kCGImagePropertyPixelHeight as String] as? Int) == 1350)
        #expect(try await database.fetchTraceBatches(sessionID: session.id).first?.fixes == routeFixes)

        try await database.deleteSession(id: session.id)
        await #expect(throws: TripExportService.ExportError.tripUnavailable) {
            try await exporter.file(for: gpxRequest)
        }

        func fix(_ seconds: TimeInterval, longitude: Double, boundary: TripTraceFix.Boundary? = nil) -> TripTraceFix {
            TripTraceFix(timestamp: start.addingTimeInterval(seconds), latitude: 5.6, longitude: longitude,
                         accuracyMetres: 5, speedMetresPerSecond: 6, precedingBoundary: boundary)
        }
    }
}

private final class GPXReader: NSObject, XMLParserDelegate {
    var longitudes: [[Double]] = []
    var times: [String] = []
    private var currentTime: String?

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        switch elementName {
        case "trkseg": longitudes.append([])
        case "trkpt":
            if let value = attributes["lon"].flatMap(Double.init), !longitudes.isEmpty {
                longitudes[longitudes.count - 1].append(value)
            }
        case "time": currentTime = ""
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentTime?.append(string)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if elementName == "time", let currentTime {
            times.append(currentTime)
            self.currentTime = nil
        }
    }
}
