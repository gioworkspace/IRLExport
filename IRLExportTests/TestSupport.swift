import Foundation
import XCTest

/// Creates and removes an isolated temporary directory per test.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("IRLExportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

enum Fixtures {
    /// Writes `count` small placeholder files with a `.HEIC` extension (as ObjectCaptureSession names them).
    static func writeImages(count: Int, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for index in 0..<count {
            let url = directory.appendingPathComponent(String(format: "IMG_%04d.HEIC", index))
            try Data(repeating: UInt8(index % 255), count: 64).write(to: url)
        }
    }

    /// Builds an uncompressed ("stored") ZIP archive, which is exactly what a USDZ package is.
    static func makeStoredZip(entries: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var central = Data()
        for entry in entries {
            let offset = UInt32(archive.count)
            let nameData = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            // Local file header
            archive.appendUInt32(0x0403_4B50)
            archive.appendUInt16(20)            // version needed
            archive.appendUInt16(0)             // flags
            archive.appendUInt16(0)             // method: stored
            archive.appendUInt16(0)             // time
            archive.appendUInt16(0)             // date
            archive.appendUInt32(crc)
            archive.appendUInt32(UInt32(entry.data.count))
            archive.appendUInt32(UInt32(entry.data.count))
            archive.appendUInt16(UInt16(nameData.count))
            archive.appendUInt16(0)             // extra length
            archive.append(nameData)
            archive.append(entry.data)
            // Central directory header
            central.appendUInt32(0x0201_4B50)
            central.appendUInt16(20)            // version made by
            central.appendUInt16(20)            // version needed
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt32(crc)
            central.appendUInt32(UInt32(entry.data.count))
            central.appendUInt32(UInt32(entry.data.count))
            central.appendUInt16(UInt16(nameData.count))
            central.appendUInt16(0)             // extra
            central.appendUInt16(0)             // comment
            central.appendUInt16(0)             // disk
            central.appendUInt16(0)             // internal attrs
            central.appendUInt32(0)             // external attrs
            central.appendUInt32(offset)
            central.append(nameData)
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        archive.appendUInt32(0x0605_4B50)
        archive.appendUInt16(0)
        archive.appendUInt16(0)
        archive.appendUInt16(UInt16(entries.count))
        archive.appendUInt16(UInt16(entries.count))
        archive.appendUInt32(UInt32(central.count))
        archive.appendUInt32(centralOffset)
        archive.appendUInt16(0)
        return archive
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return ~crc
    }
}

extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
