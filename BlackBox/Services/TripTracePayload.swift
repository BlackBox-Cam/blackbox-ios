import Foundation

/// Versioned plaintext inside an authenticated trace envelope.
nonisolated enum TripTracePayload {
    enum FormatError: Error {
        case invalidPayload
        case unsupportedVersion
    }

    private static let version: UInt8 = 1
    private static let speedFlag: UInt8 = 1 << 4

    static func encode(_ fixes: [TripTraceFix]) throws -> Data {
        guard (1...TripTraceBatch.maximumFixCount).contains(fixes.count) else {
            throw FormatError.invalidPayload
        }
        var data = Data([version, UInt8(fixes.count)])
        data.reserveCapacity(2 + fixes.count * 41)

        for fix in fixes {
            try validate(fix)
            let boundary: UInt8 = switch fix.precedingBoundary {
            case nil: 0
            case .pause: 1
            case .gpsGap: 2
            }
            let stationary: UInt8 = switch fix.isStationary {
            case nil: 0
            case false: 1
            case true: 2
            }
            let flags = boundary | (stationary << 2) | (fix.speedMetresPerSecond == nil ? 0 : speedFlag)
            data.append(flags)
            append(fix.timestamp.timeIntervalSinceReferenceDate, to: &data)
            append(fix.latitude, to: &data)
            append(fix.longitude, to: &data)
            append(fix.accuracyMetres, to: &data)
            if let speed = fix.speedMetresPerSecond { append(speed, to: &data) }
        }
        return data
    }

    static func decode(_ data: Data) throws -> [TripTraceFix] {
        // The previous payload used JSONEncoder on an array and always starts with '['.
        if data.first == 0x5B {
            return try JSONDecoder().decode([TripTraceFix].self, from: data)
        }
        return try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard bytes.count >= 2 else { throw FormatError.invalidPayload }
            guard bytes[0] == version else { throw FormatError.unsupportedVersion }
            let count = Int(bytes[1])
            guard (1...TripTraceBatch.maximumFixCount).contains(count) else {
                throw FormatError.invalidPayload
            }

            var offset = 2
            var fixes: [TripTraceFix] = []
            fixes.reserveCapacity(count)
            for _ in 0..<count {
                guard offset < bytes.count else { throw FormatError.invalidPayload }
                let flags = bytes[offset]
                offset += 1
                guard flags & 0xE0 == 0 else { throw FormatError.invalidPayload }
                let boundary: TripTraceFix.Boundary?
                switch flags & 0x03 {
                case 0: boundary = nil
                case 1: boundary = .pause
                case 2: boundary = .gpsGap
                default: throw FormatError.invalidPayload
                }
                let stationary: Bool?
                switch (flags >> 2) & 0x03 {
                case 0: stationary = nil
                case 1: stationary = false
                case 2: stationary = true
                default: throw FormatError.invalidPayload
                }

                let time = try read(bytes, offset: &offset)
                let latitude = try read(bytes, offset: &offset)
                let longitude = try read(bytes, offset: &offset)
                let accuracy = try read(bytes, offset: &offset)
                let speed = flags & speedFlag == 0 ? nil : try read(bytes, offset: &offset)
                let fix = TripTraceFix(
                    timestamp: Date(timeIntervalSinceReferenceDate: time),
                    latitude: latitude, longitude: longitude, accuracyMetres: accuracy,
                    speedMetresPerSecond: speed, precedingBoundary: boundary, isStationary: stationary
                )
                try validate(fix)
                fixes.append(fix)
            }
            guard offset == bytes.count else { throw FormatError.invalidPayload }
            return fixes
        }
    }

    private static func validate(_ fix: TripTraceFix) throws {
        guard fix.timestamp.timeIntervalSinceReferenceDate.isFinite,
              (-90...90).contains(fix.latitude), (-180...180).contains(fix.longitude),
              fix.accuracyMetres.isFinite, fix.accuracyMetres >= 0,
              fix.speedMetresPerSecond.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw FormatError.invalidPayload
        }
    }

    private static func append(_ value: Double, to data: inout Data) {
        var bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }

    private static func read(_ bytes: UnsafeRawBufferPointer, offset: inout Int) throws -> Double {
        let size = MemoryLayout<UInt64>.size
        guard bytes.count - offset >= size else { throw FormatError.invalidPayload }
        let bits = bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
        offset += size
        return Double(bitPattern: UInt64(littleEndian: bits))
    }
}
