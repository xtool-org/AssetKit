import Foundation
import Testing
@testable import AssetKit

@Suite("HEIF source")
struct HEIFSourceTests {
    /// `Fixtures/HEIF/Rotated.heic` is a 60x30 image ImageIO wrote with EXIF
    /// orientation 6. `Fixtures/Reference/Heif.csi-prefix.bin` is the CSI
    /// header and TVL actool 27.3 wrote for it at 2x. actool re-muxes the HEIF
    /// container, so its payload (and the header's length field) differ.
    @Test("Matches actool's CSI header and TVL for a rotated image")
    func matchesReference() throws {
        let source = try Data(contentsOf: fixtures.appendingPathComponent("HEIF/Rotated.heic"))
        let info = try HEIFSource.Info.read(source)
        #expect(info == HEIFSource.Info(width: 60, height: 30, orientation: 6))
        let body = PreservedSourceBody(
            format: .heif(width: info.width, height: info.height, orientation: info.orientation),
            sourceData: source,
            renditionName: "Rotated.heic"
        )
        let encoded = [UInt8](CSIWriter.preservedSource(body: body, scaleFactor: 200, flags: .automatic))
        let reference = [UInt8](try Data(contentsOf: fixtures.appendingPathComponent("Reference/Heif.csi-prefix.bin")))

        let envelope = [UInt8](DWAREnvelope.encode(flags: 0, payload: [UInt8](source)))
        #expect(encoded.count == reference.count + envelope.count)
        #expect(encoded[..<180] == reference[..<180])
        #expect(encoded[180..<184] == [UInt8](withUnsafeBytes(of: UInt32(envelope.count).littleEndian, Array.init))[...])
        #expect(encoded[184..<reference.count] == reference[184...])
        #expect(encoded[reference.count...] == envelope[...])
    }

    @Test(
        "Reads the EXIF orientation from irot and imir, in association order",
        arguments: [
            ([], 1),
            ([.irot(0), .imir(1)], 2),
            ([.irot(2)], 3),
            ([.irot(0), .imir(0)], 4),
            ([.irot(1), .imir(0)], 5),
            ([.irot(3)], 6),
            ([.irot(1), .imir(1)], 7),
            ([.irot(1)], 8),
            ([.imir(1), .irot(1)], 5),
        ] as [([Property], UInt32)]
    )
    func orientation(transforms: [Property], expected: UInt32) throws {
        let info = try HEIFSource.Info.read(heif(primary: [.ispe(60, 30)] + transforms))
        #expect(info == HEIFSource.Info(width: 60, height: 30, orientation: expected))
    }

    @Test("Uses the primary item's properties, not another item's")
    func primaryItem() throws {
        let data = heif(primary: [.ispe(400, 300)], other: [.ispe(10, 10), .irot(1)])
        #expect(try HEIFSource.Info.read(data) == HEIFSource.Info(width: 400, height: 300, orientation: 1))
    }

    @Test("Rejects files that aren't HEIF")
    func malformed() {
        #expect(throws: XCAssetCompilerError.malformedHEIF(reason: "missing ftyp box")) {
            try HEIFSource.Info.read(Data(box("meta", [0, 0, 0, 0])))
        }
        #expect(throws: XCAssetCompilerError.self) {
            try HEIFSource.Info.read(Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]))
        }
    }

    @Test("Compiles a .heic image to one rendition for iOS 11 and later")
    func compiles() async throws {
        let catalog = FileManager.default.temporaryDirectory
            .appendingPathComponent("heif-\(UUID().uuidString).xcassets", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: catalog) }
        let set = catalog.appendingPathComponent("Photo.imageset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        let info = #""info": { "version": 1, "author": "xcode" }"#
        try Data("{ \(info) }".utf8).write(to: catalog.appendingPathComponent("Contents.json"))
        let images = #"[{ "idiom": "universal", "filename": "photo.heic", "scale": "2x" }]"#
        try Data(#"{ "images": \#(images), \#(info) }"#.utf8).write(to: set.appendingPathComponent("Contents.json"))
        let source = try Data(contentsOf: fixtures.appendingPathComponent("HEIF/Rotated.heic"))
        try source.write(to: set.appendingPathComponent("photo.heic"))

        let loaded = try await CatalogLoader().load(catalog: catalog)
        let renditions = try await ImageRenderer.renditions(for: loaded.imageSets[0], svgRasterizer: StubSVGRasterizer())
        #expect(renditions.count == 1)
        let key = try #require(renditions.first.map { RenditionKey(rendition: $0, identifier: 7) })
        #expect(key.deploymentTarget == RenditionKey.DeploymentTarget.release2017.rawValue)
        #expect(key.part == RenditionKey.Part.image.rawValue)
        #expect(key.scale == 2)

        let car = try await XCAssetCompiler(deploymentTarget: "17.0").compile(catalog: catalog).carData
        let envelope = DWAREnvelope.encode(flags: 0, payload: [UInt8](source))
        #expect(car.contains(envelope))
    }

    // MARK: - Helpers

    private var fixtures: URL {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)!
    }

    enum Property {
        case ispe(UInt32, UInt32)
        case irot(UInt8)
        case imir(UInt8)

        var bytes: [UInt8] {
            switch self {
            case .ispe(let width, let height): fullBox("ispe", u32(width) + u32(height))
            case .irot(let quarterTurns): box("irot", [quarterTurns])
            case .imir(let axis): box("imir", [axis])
            }
        }
    }

    /// A HEIF container with no image data: item 1 is primary and has the
    /// `primary` properties; item 2 has the `other` ones, listed first.
    private func heif(primary: [Property], other: [Property] = []) -> Data {
        let ipco = box("ipco", (other + primary).flatMap(\.bytes))
        func entry(item: UInt16, indices: ClosedRange<Int>?) -> [UInt8] {
            let indices = indices.map(Array.init) ?? []
            return u16(item) + [UInt8(indices.count)] + indices.map { UInt8($0) | 0x80 }
        }
        let otherIndices = other.isEmpty ? nil : 1...other.count
        let primaryIndices = primary.isEmpty ? nil : (other.count + 1)...(other.count + primary.count)
        let ipma = fullBox("ipma", u32(2) + entry(item: 2, indices: otherIndices) + entry(item: 1, indices: primaryIndices))
        let meta = fullBox("meta", fullBox("pitm", u16(1)) + box("iprp", ipco + ipma))
        return Data(box("ftyp", Array("heic".utf8) + u32(0) + Array("mif1heic".utf8)) + meta)
    }
}

private func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
    u32(UInt32(8 + payload.count)) + Array(type.utf8) + payload
}

private func fullBox(_ type: String, _ payload: [UInt8]) -> [UInt8] {
    box(type, [0, 0, 0, 0] + payload)
}

private func u32(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.bigEndian, Array.init) }
private func u16(_ value: UInt16) -> [UInt8] { withUnsafeBytes(of: value.bigEndian, Array.init) }
