import Foundation
import Testing
@testable import AssetKit

@Suite("KEYFORMAT")
struct KeyFormatTests {
    @Test("Lists dimension2, deploymentTarget and displayGamut only when a rendition uses them, like actool 27.3")
    func perCatalog() {
        let color = RenditionKey(scale: 1, identifier: 1, element: 85, part: 217)
        let icon = RenditionKey(scale: 2, idiom: 1, dimension2: 4, identifier: 2, element: 85, part: 220)
        let p3 = RenditionKey(scale: 1, displayGamut: 1, identifier: 1, element: 85, part: 217)
        let heif = RenditionKey(scale: 1, deploymentTarget: 2, identifier: 3, element: 85, part: 181)
        let base: [AttributeID] = [.appearance, .localization, .scale, .idiom, .subtype, .identifier, .element, .part]
        #expect(keyFormat(for: [color]) == base)
        #expect(keyFormat(for: [color, icon]) == v1KeyFormat.filter { ![.deploymentTarget, .displayGamut].contains($0) })
        #expect(keyFormat(for: [color, p3]) == v1KeyFormat.filter { ![.dimension2, .deploymentTarget].contains($0) })
        #expect(keyFormat(for: [color, heif]) == v1KeyFormat.filter { ![.dimension2, .displayGamut].contains($0) })
        #expect(keyFormat(for: [icon, p3, heif]) == v1KeyFormat)
    }

    @Test("Keys pack one token per attribute of the catalog's format")
    func encodesFormat() {
        let key = RenditionKey(appearance: 1, scale: 1, identifier: 0x1234, element: 85, part: 217)
        let format = keyFormat(for: [key])
        #expect([UInt8](key.encode(format: format)) == [1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0x34, 0x12, 85, 0, 217, 0])
    }

    @Test("A color's FACETKEYS entry carries element 85 and part 217, like actool")
    func colorFacet() {
        let value = FacetKeys.value(identifier: 7, kind: .color)
        #expect(value.prefix(16).map { String(format: "%02x", $0) }.joined() == "000000000300010055000200d9001100")
    }
}
