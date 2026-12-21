import Foundation
import Testing
@testable import AssetKit

@Suite("CatalogLoader")
struct CatalogLoaderTests {
    @Test("Rejects more than one appiconset")
    func multipleAppIconSets() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("dup-\(UUID().uuidString).xcassets", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let rootContents = """
        { "info": { "version": 1, "author": "xcode" } }
        """
        try Data(rootContents.utf8).write(to: tmp.appendingPathComponent("Contents.json"))

        let appIconJSON = """
        { "images": [], "info": { "version": 1, "author": "xcode" } }
        """

        for name in ["AppIcon.appiconset", "AltIcon.appiconset"] {
            let dir = tmp.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(appIconJSON.utf8).write(to: dir.appendingPathComponent("Contents.json"))
        }

        await #expect(throws: XCAssetCompilerError.multipleAppIconSets(["AltIcon", "AppIcon"])) {
            _ = try await XCAssetCompiler(deploymentTarget: "17.0").compile(catalog: tmp)
        }
    }

    @Test("Loads empty catalog")
    func empty() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("empty-\(UUID().uuidString).xcassets", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let rootContents = """
        { "info": { "version": 1, "author": "xcode" } }
        """
        try Data(rootContents.utf8).write(to: tmp.appendingPathComponent("Contents.json"))

        let loader = CatalogLoader()
        let loaded = try await loader.load(catalog: tmp)
        #expect(loaded.imageSets.isEmpty)
        #expect(loaded.colorSets.isEmpty)
        #expect(loaded.appIcons.isEmpty)
    }

    @Test("Prefixes names inside provides-namespace folders with the folder path")
    func namespaces() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("ns-\(UUID().uuidString).xcassets", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let info = #""info": { "version": 1, "author": "xcode" }"#
        let namespace = "{ \(info), \"properties\": { \"provides-namespace\": true } }"
        let folders = [
            "Icons": namespace,
            "Icons/Small": namespace,
            "Icons/Plain": "{ \(info) }",
            "Loose": "{ \(info) }",
        ]
        try Data("{ \(info) }".utf8).write(to: tmp.appendingPathComponent("Contents.json"))
        for (path, contents) in folders {
            let dir = tmp.appendingPathComponent(path, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: dir.appendingPathComponent("Contents.json"))
        }
        for path in ["Top", "Icons/Star", "Icons/Small/Dot", "Icons/Plain/Square", "Loose/Circle"] {
            let dir = tmp.appendingPathComponent(path + ".colorset", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("{ \"colors\": [\(color(idiom: "universal"))], \(info) }".utf8)
                .write(to: dir.appendingPathComponent("Contents.json"))
        }

        let loaded = try await CatalogLoader().load(catalog: tmp)
        #expect(Set(loaded.colorSets.map(\.name)) == ["Top", "Icons/Star", "Icons/Small/Dot", "Icons/Square", "Circle"])
    }

    @Test("Keeps only entries for iOS idioms, skipping ones it doesn't know")
    func iOSIdioms() async throws {
        let catalog = try makeCatalog()
        defer { try? FileManager.default.removeItem(at: catalog) }
        let images = ["universal", "vision", "iphone", "watch", "ipad", "mac"].map { #"{ "idiom": "\#($0)" }"# }
        try write(catalog, "Image.imageset", #"{ "images": [\#(images.joined(separator: ", "))], \#(info) }"#)
        let colors = [color(idiom: "vision"), color(idiom: "universal")]
        try write(catalog, "Tint.colorset", #"{ "colors": [\#(colors.joined(separator: ", "))], \#(info) }"#)

        let loaded = try await CatalogLoader().load(catalog: catalog)
        #expect(loaded.imageSets.first?.contents.images.map(\.idiom) == [.universal, .iphone, .ipad])
        #expect(loaded.colorSets.first?.contents.colors.map(\.idiom) == [.universal])
    }

    @Test("Drops color entries without a color, and color sets left without any")
    func colorlessEntries() async throws {
        let catalog = try makeCatalog()
        defer { try? FileManager.default.removeItem(at: catalog) }
        // A new project's AccentColor, which follows the system accent.
        try write(catalog, "AccentColor.colorset", #"{ "colors": [{ "idiom": "universal" }], \#(info) }"#)
        let darkWithoutColor = #"{ "idiom": "universal", "appearances": [\#(dark)] }"#
        try write(catalog, "Brand.colorset", #"{ "colors": [\#(color(idiom: "universal")), \#(darkWithoutColor)], \#(info) }"#)

        let loaded = try await CatalogLoader().load(catalog: catalog)
        #expect(loaded.colorSets.map(\.name) == ["Brand"])
        #expect(loaded.colorSets.first?.contents.colors.count == 1)
    }

    @Test("Skips other platforms' asset types, warns about unsupported ones, and walks unknown ones")
    func typedFolders() async throws {
        let catalog = try makeCatalog()
        defer { try? FileManager.default.removeItem(at: catalog) }
        // A visionOS app icon holds image sets of its own.
        let stack = "AppIcon.solidimagestack"
        try write(catalog, stack, #"{ "layers": [{ "filename": "Front.solidimagestacklayer" }], \#(info) }"#)
        try write(catalog, "\(stack)/Front.solidimagestacklayer", "{ \(info) }")
        try write(
            catalog,
            "\(stack)/Front.solidimagestacklayer/Content.imageset",
            #"{ "images": [{ "idiom": "vision", "scale": "2x" }], \#(info) }"#
        )
        try write(catalog, "Rocket.symbolset", #"{ "symbols": [], \#(info) }"#)
        // actool treats a folder whose extension isn't an asset type as a group.
        try write(catalog, "Icons.v2", "{ \(info) }")
        try write(catalog, "Icons.v2/Star.imageset", #"{ "images": [], \#(info) }"#)

        let loaded = try await CatalogLoader().load(catalog: catalog)
        #expect(loaded.imageSets.map(\.name) == ["Star"])
        #expect(loaded.warnings == [AssetWarning(
            location: "\(catalog.path):./Rocket.symbolset",
            message: #"Symbol image sets aren't supported yet, so "Rocket" was skipped."#
        )])
    }

    @Test("Errors are located at the asset they're in")
    func errorLocation() async throws {
        let catalog = try makeCatalog()
        defer { try? FileManager.default.removeItem(at: catalog) }
        try write(catalog, "Group", "{ \(info) }")
        try write(catalog, "Group/Broken.imageset", #"{ "images": [{ "idiom": "universal" "#)

        let error = await #expect(throws: AssetError.self) {
            _ = try await CatalogLoader().load(catalog: catalog)
        }
        #expect(error?.location == "\(catalog.path):./Group/Broken.imageset")
        guard case .malformedContentsJSON = error?.error else {
            Issue.record("Expected malformedContentsJSON, got \(String(describing: error))")
            return
        }
    }

    // MARK: - Helpers

    private let info = #""info": { "version": 1, "author": "xcode" }"#
    private let dark = #"{ "appearance": "luminosity", "value": "dark" }"#

    private func color(idiom: String) -> String {
        let components = #"{ "red": "1.000", "green": "0.000", "blue": "0.000", "alpha": "1.000" }"#
        return #"{ "idiom": "\#(idiom)", "color": { "color-space": "srgb", "components": \#(components) } }"#
    }

    private func makeCatalog() throws -> URL {
        let catalog = FileManager.default.temporaryDirectory
            .appendingPathComponent("catalog-\(UUID().uuidString).xcassets", isDirectory: true)
        try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: true)
        try Data("{ \(info) }".utf8).write(to: catalog.appendingPathComponent("Contents.json"))
        return catalog
    }

    /// Writes `contents` as the Contents.json of the folder at `path` in `catalog`.
    private func write(_ catalog: URL, _ path: String, _ contents: String) throws {
        let dir = catalog.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: dir.appendingPathComponent("Contents.json"))
    }
}
