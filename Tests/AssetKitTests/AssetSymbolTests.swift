import Foundation
import Testing
@testable import AssetKit

@Suite("Asset symbols")
struct AssetSymbolTests {
    // Expected values are actool 27.3's.
    @Test("Swift and Objective-C names for assets", arguments: [
        ("Accent Color", "accent", "AccentColor"),
        ("BrandColor", "brand", "BrandColor"),
        ("Hero Color Image", "hero", "HeroColorImage"),
        ("ColorColor", "color", "ColorColor"),
        ("Color", "color", "Color"),
        ("photo.image", "photo", "PhotoImage"),
        ("my_color", "my", "MyColor"),
        ("BackgroundCOLOR", "background", "BackgroundCOLOR"),
        ("brand-primary", "brandPrimary", "BrandPrimary"),
        ("one__two", "oneTwo", "OneTwo"),
        ("ONE two", "oneTwo", "ONETwo"),
        ("ONE_TWO", "ONE_TWO", "_ONE_TWO"),
        ("RED", "RED", "RED"),
        ("RGBA8", "RGBA_8", "_RGBA_8"),
        ("A1", "A_1", "_A_1"),
        ("ABC123def", "abc123Def", "ABC123Def"),
        ("HTTP2Server", "http2Server", "HTTP2Server"),
        ("HTTPServerURL", "httpServerURL", "HTTPServerURL"),
        ("getHTTPResponseCode", "getHTTPResponseCode", "GetHTTPResponseCode"),
        ("IDs", "iDs", "IDs"),
        ("PDFs", "pdFs", "PDFs"),
        ("iOSColor", "iOS", "IOSColor"),
        ("mixedCASEName", "mixedCASEName", "MixedCASEName"),
        ("myRGBA8", "myRGBA8", "MyRGBA8"),
        ("red2Blue", "red2Blue", "Red2Blue"),
        ("123", "_123", "123"),
        ("1stColor", "_1St", "1StColor"),
        ("2x", "_2X", "2X"),
        ("Emoji😀Color", "emoji", "EmojiColor"),
        ("café", "café", "Caf"),
        ("naïve name", "naïveName", "NaveName"),
        ("Ελληνικά", "ελληνικά", ""),
        ("__private", "`private`", "Private"),
        ("default", "`default`", "Default"),
        ("Self", "`self`", "Self"),
        ("Any", "any", "Any"),
        ("actor", "actor", "Actor"),
        ("+", "", ""),
    ])
    func assetNames(name: String, swift: String, objc: String) {
        #expect(AssetSymbolNaming.swiftSymbol(leaf: name) == swift)
        #expect(AssetSymbolNaming.objcSymbol(name) == objc)
    }

    @Test("Swift names for namespaces", arguments: [
        ("NS", "NS"),
        ("MY NS", "MY_NS"),
        ("lower ns", "LowerNs"),
        ("ns2", "Ns2"),
        ("1ns", "_1Ns"),
        ("ζ", "Ζ"),
        ("BrandColor", "Brand"),
        ("Color", "Color"),
        ("Self", "`Self`"),
        ("Type", "`Type`"),
        ("class", "Class"),
        ("---", ""),
    ])
    func namespaceNames(name: String, swift: String) {
        #expect(AssetSymbolNaming.namespaceSymbol(name) == swift)
    }

    @Test("Objective-C names include namespaces", arguments: [
        ("NS/Brand", "NSBrand"),
        ("NS/ONE_TWO", "_NS_ONE_TWO"),
        ("MY NS/x", "MYNSX"),
        ("---/Lost", "Lost"),
    ])
    func objcNamespaces(name: String, objc: String) {
        #expect(AssetSymbolNaming.objcSymbol(name) == objc)
    }

    /// Compares against actool's output for `Fixtures/Symbols.xcassets`.
    @Test("Matches actool", arguments: [
        ("extensions", ["--minimum-deployment-target", "17.0"]),
        ("no-extensions", [
            "--minimum-deployment-target", "17.0",
            "--generate-swift-asset-symbol-extensions", "NO",
        ]),
        ("backwards", ["--minimum-deployment-target", "16.0"]),
        ("uikit-swiftui-no-warnings", [
            "--minimum-deployment-target", "16.0",
            "--generate-swift-asset-symbol-extensions", "NO",
            "--generate-asset-symbol-framework-support", "UIKit",
            "--generate-asset-symbol-framework-support", "SwiftUI",
            "--generate-asset-symbol-warnings", "NO",
        ]),
    ])
    func matchesActool(mode: String, arguments: [String]) async throws {
        let fixtures = try #require(Bundle.module.resourceURL).appendingPathComponent("Fixtures")
        let reference = fixtures.appendingPathComponent("Reference/Symbols/\(mode)")
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let output = try await runSymbolGeneration(
            catalogs: [fixtures.appendingPathComponent("Symbols.xcassets").path],
            arguments: arguments,
            in: root
        )
        #expect(String(decoding: output, as: UTF8.self) == """
            /* com.apple.actool.compilation-results */
            \(root.path)/sym/GeneratedAssetSymbols-Index.plist
            \(root.path)/sym/GeneratedAssetSymbols.h
            \(root.path)/sym/GeneratedAssetSymbols.swift


            """)

        for name in ["GeneratedAssetSymbols.swift", "GeneratedAssetSymbols.h"] {
            let expected = try String(contentsOf: reference.appendingPathComponent(name), encoding: .utf8)
            let actual = try String(contentsOf: root.appendingPathComponent("sym/\(name)"), encoding: .utf8)
            #expect(actual == expected, "\(name) differs")
        }

        let expectedIndex = try indexEntries(reference.appendingPathComponent("GeneratedAssetSymbols-Index.plist"))
        let actualIndex = try indexEntries(root.appendingPathComponent("sym/GeneratedAssetSymbols-Index.plist"))
        #expect(actualIndex.withoutCatalogPaths == expectedIndex)
    }

    @Test("Explicitly declining backwards deployment below iOS 17 leaves Swift symbols out")
    func declinedBackwardsDeployment() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestCatalog.make(at: root.appendingPathComponent("A.xcassets"), colors: ["Brand"])

        _ = try await runSymbolGeneration(
            catalogs: ["A.xcassets"],
            arguments: [
                "--minimum-deployment-target", "16.0",
                "--generate-asset-symbol-backwards-deployment-support", "NO",
            ],
            in: root
        )
        let sym = root.appendingPathComponent("sym")
        #expect(try Data(contentsOf: sym.appendingPathComponent("GeneratedAssetSymbols.swift")).isEmpty)
        let header = try String(contentsOf: sym.appendingPathComponent("GeneratedAssetSymbols.h"), encoding: .utf8)
        #expect(header.contains("ACColorNameBrand"))
    }

    @Test("Catalogs are merged, and the first of two same-named assets wins")
    func multipleCatalogs() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestCatalog.make(at: root.appendingPathComponent("A.xcassets"), colors: ["Shared", "First"])
        try TestCatalog.make(at: root.appendingPathComponent("B.xcassets"), colors: ["Shared", "Second"])

        _ = try await runSymbolGeneration(
            catalogs: ["A.xcassets", "B.xcassets"],
            arguments: ["--minimum-deployment-target", "17.0", "--generate-swift-asset-symbol-extensions", "NO"],
            in: root
        )
        let sym = root.appendingPathComponent("sym")
        let swift = try String(contentsOf: sym.appendingPathComponent("GeneratedAssetSymbols.swift"), encoding: .utf8)
        #expect(swift.contains("static let first ="))
        #expect(swift.contains("static let second ="))
        #expect(swift.components(separatedBy: "static let shared =").count == 2)
        #expect(!swift.contains("#warning"))

        let index = try indexEntries(sym.appendingPathComponent("GeneratedAssetSymbols-Index.plist"))
        #expect(index.colors.map(\.swiftSymbol) == ["first", "second", "shared"])
        #expect(index.colors.map(\.catalogPath) == ["A", "B", "A"].map { name in
            root.appendingPathComponent("\(name).xcassets").standardizedFileURL.path
        })
    }

    /// Runs actool the way SwiftBuild does to generate asset symbols, writing
    /// to `sym` in `directory`.
    private func runSymbolGeneration(
        catalogs: [String],
        arguments: [String],
        in directory: URL
    ) async throws -> Data {
        let tool = try ACTool(arguments: [
            "--output-format", "human-readable-text",
            "--notices", "--warnings",
            "--compile", "out",
            "--platform", "iphoneos",
            "--target-device", "iphone",
            "--bundle-identifier", "com.example.app",
        ] + arguments + [
            "--generate-swift-asset-symbols", "sym/GeneratedAssetSymbols.swift",
            "--generate-objc-asset-symbols", "sym/GeneratedAssetSymbols.h",
            "--generate-asset-symbol-index", "sym/GeneratedAssetSymbols-Index.plist",
        ] + catalogs)
        let output = try await tool.run(workingDirectory: directory)
        // This invocation doesn't compile the catalog.
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("out").path))
        return output
    }
}

private struct IndexEntry: Equatable, CustomStringConvertible {
    var catalogPath: String
    var relativePath: String
    var swiftSymbol: String
    var objcSymbol: String?

    var description: String {
        "\(relativePath): \(swiftSymbol), \(objcSymbol ?? "-")"
    }
}

private struct Index: Equatable {
    var colors: [IndexEntry]
    var images: [IndexEntry]

    /// The same entries, with the catalog path replaced by "CATALOG" as in
    /// the reference files.
    var withoutCatalogPaths: Index {
        func strip(_ entries: [IndexEntry]) -> [IndexEntry] {
            entries.map { entry in
                var entry = entry
                entry.catalogPath = "CATALOG"
                return entry
            }
        }
        return Index(colors: strip(colors), images: strip(images))
    }
}

private func indexEntries(_ url: URL) throws -> Index {
    let plist = try #require(
        try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
    )
    #expect((plist["symbols"] as? [Any])?.isEmpty == true)
    func entries(_ key: String) throws -> [IndexEntry] {
        let array = try #require(plist[key] as? [[String: String]])
        return try array.map { entry in
            IndexEntry(
                catalogPath: try #require(entry["catalogPath"]),
                relativePath: try #require(entry["relativePath"]),
                swiftSymbol: try #require(entry["swiftSymbol"]),
                objcSymbol: entry["objcSymbol"]
            )
        }
    }
    return Index(colors: try entries("colors"), images: try entries("images"))
}
