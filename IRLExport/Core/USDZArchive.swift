import Foundation

/// One file stored inside a USDZ package.
struct USDZEntry: Equatable, Sendable {
    let name: String
    let compressionMethod: UInt16
    let compressedSize: UInt64
    let uncompressedSize: UInt64
    let localHeaderOffset: UInt64

    var pathExtension: String { (name as NSString).pathExtension.lowercased() }
    var isUSDLayer: Bool { ["usd", "usda", "usdc"].contains(pathExtension) }
    var isTexture: Bool { ["png", "jpg", "jpeg", "exr", "avif", "heic"].contains(pathExtension) }
}

enum USDZArchiveError: LocalizedError, Equatable {
    case unreadable
    case notAZipArchive
    case truncated
    case zip64Unsupported
    case compressedEntry(String)
    case emptyArchive
    case missingRootLayer
    case entryNotFound(String)

    var errorDescription: String? {
        switch self {
        case .unreadable: return "The model file could not be opened."
        case .notAZipArchive: return "The model file is not a valid USDZ package."
        case .truncated: return "The model file is incomplete."
        case .zip64Unsupported: return "The model file is too large to inspect."
        case .compressedEntry(let name): return "The USDZ package contains a compressed entry (\(name)), which the USDZ format does not allow."
        case .emptyArchive: return "The USDZ package is empty."
        case .missingRootLayer: return "The USDZ package does not start with a USD scene layer."
        case .entryNotFound(let name): return "\(name) was not found inside the model package."
        }
    }
}

/// Minimal, streaming reader for USDZ packages.
///
/// A USDZ file is an uncompressed ZIP archive whose first entry is the root USD layer
/// (see Apple/Pixar "USDZ File Format Specification"). Only the central directory is read
/// into memory; entry data is copied in fixed-size chunks, so textures are never decoded.
struct USDZArchive: Sendable {
    let url: URL
    let fileSize: UInt64
    let entries: [USDZEntry]

    private static let endOfCentralDirectorySignature: UInt32 = 0x0605_4B50
    private static let centralDirectorySignature: UInt32 = 0x0201_4B50
    private static let localHeaderSignature: UInt32 = 0x0403_4B50

    init(url: URL) throws {
        self.url = url
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw USDZArchiveError.unreadable }
        defer { try? handle.close() }

        let size = try handle.seekToEnd()
        self.fileSize = size
        guard size >= 22 else { throw USDZArchiveError.notAZipArchive }

        // Check the local header magic at offset 0.
        try handle.seek(toOffset: 0)
        let head = try handle.read(upToCount: 4) ?? Data()
        guard head.count == 4, Self.uint32(head, 0) == Self.localHeaderSignature else {
            throw USDZArchiveError.notAZipArchive
        }

        // Locate the End Of Central Directory record (max comment length 65535).
        let tailLength = min(size, 22 + 65_535)
        try handle.seek(toOffset: size - tailLength)
        let tail = try handle.read(upToCount: Int(tailLength)) ?? Data()
        guard let eocd = Self.findEndOfCentralDirectory(in: tail) else { throw USDZArchiveError.notAZipArchive }

        let entryCount = Int(Self.uint16(tail, eocd + 10))
        let directorySize = UInt64(Self.uint32(tail, eocd + 12))
        let directoryOffset = UInt64(Self.uint32(tail, eocd + 16))
        if entryCount == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
            throw USDZArchiveError.zip64Unsupported
        }
        guard entryCount > 0 else { throw USDZArchiveError.emptyArchive }
        guard directoryOffset + directorySize <= size else { throw USDZArchiveError.truncated }

        try handle.seek(toOffset: directoryOffset)
        let directory = try handle.read(upToCount: Int(directorySize)) ?? Data()
        guard UInt64(directory.count) == directorySize else { throw USDZArchiveError.truncated }

        var parsed: [USDZEntry] = []
        parsed.reserveCapacity(entryCount)
        var cursor = 0
        for _ in 0..<entryCount {
            guard cursor + 46 <= directory.count,
                  Self.uint32(directory, cursor) == Self.centralDirectorySignature else {
                throw USDZArchiveError.truncated
            }
            let method = Self.uint16(directory, cursor + 10)
            let compressed = UInt64(Self.uint32(directory, cursor + 20))
            let uncompressed = UInt64(Self.uint32(directory, cursor + 24))
            let nameLength = Int(Self.uint16(directory, cursor + 28))
            let extraLength = Int(Self.uint16(directory, cursor + 30))
            let commentLength = Int(Self.uint16(directory, cursor + 32))
            let localOffset = UInt64(Self.uint32(directory, cursor + 42))
            if compressed == 0xFFFF_FFFF || uncompressed == 0xFFFF_FFFF || localOffset == 0xFFFF_FFFF {
                throw USDZArchiveError.zip64Unsupported
            }
            let nameStart = cursor + 46
            guard nameStart + nameLength <= directory.count else { throw USDZArchiveError.truncated }
            let nameData = directory.subdata(in: (directory.startIndex + nameStart)..<(directory.startIndex + nameStart + nameLength))
            let name = String(decoding: nameData, as: UTF8.self)
            parsed.append(USDZEntry(
                name: name,
                compressionMethod: method,
                compressedSize: compressed,
                uncompressedSize: uncompressed,
                localHeaderOffset: localOffset
            ))
            cursor = nameStart + nameLength + extraLength + commentLength
        }
        self.entries = parsed
    }

    var rootLayer: USDZEntry? { entries.first }
    var textureEntries: [USDZEntry] { entries.filter(\.isTexture) }

    /// Structural validation of a USDZ package: zip magic, uncompressed entries,
    /// a USD root layer first, and entry data inside the file bounds.
    func validateStructure() throws {
        guard let first = entries.first else { throw USDZArchiveError.emptyArchive }
        guard first.isUSDLayer else { throw USDZArchiveError.missingRootLayer }
        for entry in entries {
            guard entry.compressionMethod == 0 else { throw USDZArchiveError.compressedEntry(entry.name) }
            guard entry.localHeaderOffset + 30 + entry.compressedSize <= fileSize else { throw USDZArchiveError.truncated }
        }
    }

    /// Byte offset of an entry's data within the archive.
    func dataOffset(of entry: USDZEntry) throws -> UInt64 {
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw USDZArchiveError.unreadable }
        defer { try? handle.close() }
        try handle.seek(toOffset: entry.localHeaderOffset)
        let header = try handle.read(upToCount: 30) ?? Data()
        guard header.count == 30, Self.uint32(header, 0) == Self.localHeaderSignature else {
            throw USDZArchiveError.truncated
        }
        let nameLength = UInt64(Self.uint16(header, 26))
        let extraLength = UInt64(Self.uint16(header, 28))
        let offset = entry.localHeaderOffset + 30 + nameLength + extraLength
        guard offset + entry.compressedSize <= fileSize else { throw USDZArchiveError.truncated }
        return offset
    }

    /// Copies one stored entry to `destination` in 1 MB chunks.
    func extract(_ entry: USDZEntry, to destination: URL) throws {
        guard entry.compressionMethod == 0 else { throw USDZArchiveError.compressedEntry(entry.name) }
        let offset = try dataOffset(of: entry)
        guard let input = try? FileHandle(forReadingFrom: url) else { throw USDZArchiveError.unreadable }
        defer { try? input.close() }
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
        guard manager.createFile(atPath: destination.path, contents: nil) else { throw USDZArchiveError.unreadable }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        try input.seek(toOffset: offset)
        var remaining = entry.compressedSize
        let chunkSize: UInt64 = 1_048_576
        while remaining > 0 {
            let count = Int(min(chunkSize, remaining))
            guard let chunk = try input.read(upToCount: count), !chunk.isEmpty else { throw USDZArchiveError.truncated }
            try output.write(contentsOf: chunk)
            remaining -= UInt64(chunk.count)
        }
    }

    // MARK: Little-endian helpers

    static func uint16(_ data: Data, _ offset: Int) -> UInt16 {
        let base = data.startIndex + offset
        return UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
    }

    static func uint32(_ data: Data, _ offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        var index = data.count - 22
        while index >= 0 {
            if uint32(data, index) == endOfCentralDirectorySignature { return index }
            index -= 1
        }
        return nil
    }
}
