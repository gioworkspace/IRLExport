import XCTest

final class USDZArchiveTests: XCTestCase {
    private var temp: TemporaryDirectory!

    override func setUpWithError() throws {
        temp = try TemporaryDirectory()
    }

    override func tearDown() {
        temp.remove()
    }

    private func write(_ data: Data, name: String = "model.usdz") throws -> URL {
        let url = temp.url.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testParsesEntriesOfAValidPackage() throws {
        let diffuse = Data(repeating: 0xAB, count: 300)
        let zip = Fixtures.makeStoredZip(entries: [
            ("baked_mesh.usdc", Data(repeating: 1, count: 100)),
            ("0/baked_mesh_tex0.png", diffuse),
            ("0/baked_mesh_norm0.png", Data(repeating: 2, count: 50)),
        ])
        let archive = try USDZArchive(url: try write(zip))
        XCTAssertEqual(archive.entries.map(\.name), ["baked_mesh.usdc", "0/baked_mesh_tex0.png", "0/baked_mesh_norm0.png"])
        XCTAssertEqual(archive.rootLayer?.isUSDLayer, true)
        XCTAssertEqual(archive.textureEntries.count, 2)
        XCTAssertNoThrow(try archive.validateStructure())
    }

    func testExtractsTextureBytesExactly() throws {
        let diffuse = Data((0..<2_000).map { UInt8($0 % 251) })
        let zip = Fixtures.makeStoredZip(entries: [
            ("scene.usdc", Data(repeating: 1, count: 10)),
            ("tex.png", diffuse),
        ])
        let archive = try USDZArchive(url: try write(zip))
        let destination = temp.url.appendingPathComponent("out.png")
        try archive.extract(archive.entries[1], to: destination)
        XCTAssertEqual(try Data(contentsOf: destination), diffuse)
    }

    func testRejectsNonZipFile() throws {
        let url = try write(Data("hello world, this is not a zip archive".utf8))
        XCTAssertThrowsError(try USDZArchive(url: url)) { error in
            XCTAssertEqual(error as? USDZArchiveError, .notAZipArchive)
        }
    }

    func testRejectsEmptyFile() throws {
        let url = try write(Data())
        XCTAssertThrowsError(try USDZArchive(url: url))
    }

    func testRejectsTruncatedPackage() throws {
        let zip = Fixtures.makeStoredZip(entries: [("scene.usdc", Data(repeating: 1, count: 500))])
        let url = try write(zip.prefix(200))
        XCTAssertThrowsError(try USDZArchive(url: url))
    }

    func testRejectsPackageWhoseFirstEntryIsNotUSD() throws {
        let zip = Fixtures.makeStoredZip(entries: [
            ("tex.png", Data(repeating: 1, count: 10)),
            ("scene.usdc", Data(repeating: 1, count: 10)),
        ])
        let archive = try USDZArchive(url: try write(zip))
        XCTAssertThrowsError(try archive.validateStructure()) { error in
            XCTAssertEqual(error as? USDZArchiveError, .missingRootLayer)
        }
    }

    func testCRCHelperMatchesKnownValue() {
        // CRC-32 of "123456789" is 0xCBF43926.
        XCTAssertEqual(Fixtures.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }
}
