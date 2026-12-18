import Foundation
import Testing
@testable import AssetKit

@Suite("Multiple catalogs")
struct MultipleCatalogTests {
    @Test("Assets from every catalog end up in one CAR")
    func merges() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("A.xcassets")
        let b = root.appendingPathComponent("B.xcassets")
        try TestCatalog.make(at: a, colors: ["FirstColor"], appIcons: ["AppIcon"])
        try TestCatalog.make(at: b, colors: ["SecondColor"])

        let result = try await XCAssetCompiler(deploymentTarget: "17.0").compile(catalogs: [a, b], appIcon: nil)

        #expect(result.carData.range(of: Data("FirstColor".utf8)) != nil)
        #expect(result.carData.range(of: Data("SecondColor".utf8)) != nil)
        // App icons are only compiled when asked for by name.
        #expect(result.appIconBundle == nil)
        #expect(result.carData.range(of: Data("AppIcon".utf8)) == nil)
    }

    @Test("The named app icon is picked from any catalog")
    func selectsAppIcon() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("A.xcassets")
        let b = root.appendingPathComponent("B.xcassets")
        // Several app icon sets are fine when one is chosen by name.
        try TestCatalog.make(at: a, colors: [], appIcons: ["AppIcon", "Beta"])
        try TestCatalog.make(at: b, colors: [], appIcons: ["Holiday"])

        let result = try await XCAssetCompiler(deploymentTarget: "17.0").compile(catalogs: [a, b], appIcon: "Holiday")

        let bundle = try #require(result.appIconBundle)
        #expect(bundle.primaryIconName == "Holiday")
        #expect(bundle.looseFiles.map(\.name) == ["Holiday60x60@2x.png"])
        #expect(result.carData.range(of: Data("Holiday".utf8)) != nil)
        #expect(result.carData.range(of: Data("Beta".utf8)) == nil)
    }

    @Test("A missing app icon is an error")
    func missingAppIcon() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("A.xcassets")
        try TestCatalog.make(at: a, colors: ["FirstColor"], appIcons: ["AppIcon"])

        await #expect(throws: XCAssetCompilerError.appIconNotFound("Missing")) {
            _ = try await XCAssetCompiler(deploymentTarget: "17.0").compile(catalogs: [a], appIcon: "Missing")
        }
    }
}
