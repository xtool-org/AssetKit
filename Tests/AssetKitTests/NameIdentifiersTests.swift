import Foundation
import Testing
@testable import AssetKit

@Suite("Name identifiers")
struct NameIdentifiersTests {
    /// Two names with the same truncated CRC-32.
    private let colliding = ["arrowArrowLarge", "searchPhotoLarge"]

    @Test("Names with the same hash get different identifiers, whatever their order")
    func collision() throws {
        let hash = NameIdentifiers.preferredIdentifier(for: colliding[0])
        #expect(NameIdentifiers.preferredIdentifier(for: colliding[1]) == hash)
        for names in [colliding, colliding.reversed()] {
            let identifiers = try NameIdentifiers(names: names + ["Other"])
            #expect(identifiers[colliding[0]] == hash)
            #expect(identifiers[colliding[1]] == hash + 1)
            #expect(identifiers["Other"] == NameIdentifiers.preferredIdentifier(for: "Other"))
        }
    }

    @Test("Identifiers are unique and nonzero, up to the most there can be")
    func full() throws {
        let names = (0..<65535).map { "asset \($0 * 7919)" }
        let identifiers = try NameIdentifiers(names: names)
        let all = Set(names.map { identifiers[$0] })
        #expect(all.count == names.count)
        #expect(!all.contains(0))
        #expect(throws: XCAssetCompilerError.tooManyAssets(count: 65536)) {
            try NameIdentifiers(names: names + ["one more"])
        }
    }

    @Test("A catalog's trees all use the assigned identifiers")
    func catalog() throws {
        let renditions = colliding.map { name in
            Rendition(
                name: name,
                idiom: .universal,
                scale: nil,
                appearance: 0,
                gamut: nil,
                body: .color(ColorBody(components: [0, 0, 0, 1], colorSpaceID: 1))
            )
        }
        let car = try CARWriter(deploymentTarget: "17.0", renditions: renditions).write()
        let identifiers = try NameIdentifiers(names: colliding)
        for rendition in renditions {
            let identifier = identifiers[rendition.name]
            let key = RenditionKey(rendition: rendition, identifier: identifier)
            #expect(car.contains(key.encode(format: keyFormat(for: [key]))))
            #expect(car.contains(FacetKeys.value(identifier: identifier, kind: .color)))
        }
        // BITMAPKEYS has one after the other, each after its value's block ID.
        let first = Data([0, 0] + withUnsafeBytes(of: identifiers[colliding[0]].bigEndian, Array.init))
        let second = Data([0, 0] + withUnsafeBytes(of: identifiers[colliding[1]].bigEndian, Array.init))
        let range = try #require(car.range(of: first))
        #expect(car[(range.upperBound + 4)...].starts(with: second))
    }
}
