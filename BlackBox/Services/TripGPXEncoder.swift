import Foundation

nonisolated enum TripGPXEncoder {
    static func encode(_ route: RecordedRoute) throws -> Data? {
        let dateFormatter = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        var xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" creator="BlackBox">
              <trk>
                <name>Recorded trip</name>

            """
        var pointCount = 0
        var lastTimestamp: Date?
        for section in route.sections.sorted(by: { $0.id < $1.id }) {
            guard section.id >= 0, let last = section.lastFixID,
                  last >= section.id, last < route.fixes.count else { continue }
            var inSegment = false
            for fix in route.fixes[section.id...last] {
                try Task.checkCancellation()
                guard (-90...90).contains(fix.latitude), (-180...180).contains(fix.longitude),
                      fix.timestamp.timeIntervalSince1970.isFinite,
                      lastTimestamp.map({ fix.timestamp.timeIntervalSince($0) >= 0 }) ?? true else {
                    if inSegment {
                        xml += "    </trkseg>\n"
                        inSegment = false
                    }
                    continue
                }
                if !inSegment {
                    xml += "    <trkseg>\n"
                    inSegment = true
                }
                let longitude = decimal(fix.longitude)
                // GPX 1.1 represents the antimeridian at -180, including values rounded to it.
                let gpxLongitude = longitude == "180" ? "-180" : longitude
                xml += """
                          <trkpt lat="\(decimal(fix.latitude))" lon="\(gpxLongitude)"><time>\(dateFormatter.format(fix.timestamp))</time></trkpt>

                    """
                lastTimestamp = fix.timestamp
                pointCount += 1
                if route.coverage == .checkpoints {
                    xml += "    </trkseg>\n"
                    inSegment = false
                }
            }
            if inSegment { xml += "    </trkseg>\n" }
        }
        guard pointCount > 0 else { return nil }
        xml += "  </trk>\n</gpx>\n"
        return Data(xml.utf8)
    }

    private static func decimal(_ coordinate: Double) -> String {
        coordinate.formatted(.number.grouping(.never).precision(.fractionLength(0...9))
            .locale(Locale(identifier: "en_US_POSIX")))
    }
}
