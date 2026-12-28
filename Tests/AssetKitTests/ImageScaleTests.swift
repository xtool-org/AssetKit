import Foundation
import Testing
@testable import AssetKit

@Suite("Image scales")
struct ImageScaleTests {
    @Test("Images without a scale are for 1x", arguments: [
        "Test.xcassets/AppIcon.appiconset/icon@2x.png",
        "Test.xcassets/Jpg.imageset/Jpg@2x.jpg",
        "HEIF/Rotated.heic",
    ])
    func unscaled(file: String) async throws {
        let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let url = fixtures.appendingPathComponent(file)
        let json = """
        {
          "images": [{ "idiom": "universal", "filename": "\(url.lastPathComponent)" }],
          "info": { "version": 1, "author": "xcode" }
        }
        """
        let contents = try JSONDecoder().decode(ImageSetContents.self, from: Data(json.utf8))
        let set = LoadedImageSet(name: "Icon", directory: url.deletingLastPathComponent(), contents: contents)
        let renditions = try await ImageRenderer.renditions(for: set, svgRasterizer: StubSVGRasterizer())
        #expect(renditions.map { RenditionKey(rendition: $0, identifier: 7).scale } == [1])
    }
}
