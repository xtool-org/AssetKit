import Foundation
import Subprocess
import Testing
@testable import AssetKit

@Suite("macOS catalogs")
struct MacCatalogTests {
    @Test("Mac variants override universal entries without dropping other scales")
    func filterEntries() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("Test.xcassets")
        try TestCatalog.make(at: catalog, colors: [])
        let set = catalog.appendingPathComponent("Logo.imageset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        let json = """
        {
            "images": [
                {"idiom":"universal","scale":"1x","filename":"fallback.png"},
                {"idiom":"universal","scale":"2x","filename":"shared.png"},
                {"idiom":"universal","scale":"3x","filename":"large.png"},
                {"idiom":"mac","scale":"1x","filename":"desktop.png"},
                {"idiom":"mac","scale":"2x"},
                {"idiom":"ipad","scale":"1x","filename":"tablet.png"}
            ],
            "info":{"version":1,"author":"xcode"}
        }
        """
        try Data(json.utf8).write(to: set.appendingPathComponent("Contents.json"))
        let mac = try await CatalogLoader(platform: .macOS).load(catalog: catalog)
        let ios = try await CatalogLoader().load(catalog: catalog)
        let entries = try #require(mac.imageSets.first).contents.images
        #expect(entries.compactMap(\.filename) == ["shared.png", "desktop.png"])
        #expect(entries.allSatisfy { $0.idiom == .universal })
        #expect(ios.imageSets.first?.contents.images.compactMap(\.filename) == [
            "fallback.png", "shared.png", "large.png", "tablet.png",
        ])
    }

    @Test("Mac-only colors participate in asset symbol generation")
    func macSymbols() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("Test.xcassets")
        try TestCatalog.make(at: catalog, colors: ["Desktop", "Phone"])
        for (name, idiom) in [("Desktop", "mac"), ("Phone", "iphone")] {
            let url = catalog.appendingPathComponent("\(name).colorset/Contents.json")
            let json = try String(contentsOf: url, encoding: .utf8)
            try Data(json.replacingOccurrences(of: "universal", with: idiom).utf8).write(to: url)
        }
        let tool = try ACTool(arguments: [
            "--platform", "macosx", "--generate-swift-asset-symbols", "Symbols.swift", "Test.xcassets",
        ])
        _ = try await tool.run(workingDirectory: root)
        let symbols = try String(contentsOf: root.appendingPathComponent("Symbols.swift"), encoding: .utf8)
        #expect(symbols.contains("static let desktop "))
        #expect(!symbols.contains("static let phone "))
    }

    @Test("Mac app icons use an ICNS file and the Mac Info.plist keys")
    func compileMacIcon() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("Test.xcassets")
        try TestCatalog.make(at: catalog, colors: ["Tint"], appIcons: ["Logo"])
        let icons = catalog.appendingPathComponent("Logo.appiconset")
        let json = """
        {
            "images": [
                {"idiom":"universal","platform":"ios","size":"1024x1024","filename":"absent.png"},
                {"idiom":"mac","size":"16x16","scale":"2x","filename":"small.png"},
                {"idiom":"mac","size":"32x32","scale":"1x","filename":"small.png"}
            ],
            "info":{"version":1,"author":"xcode"}
        }
        """
        let png = try TestCatalog.png(size: 32)
        try png.write(to: icons.appendingPathComponent("small.png"))
        try Data(json.utf8).write(to: icons.appendingPathComponent("Contents.json"))
        let tool = try ACTool(arguments: [
            "--compile", "out", "--platform", "macosx", "--target-device", "mac",
            "--minimum-deployment-target", "14.0", "--app-icon", "Logo",
            "--output-partial-info-plist", "out/info.plist", "Test.xcassets",
        ])
        _ = try await tool.run(workingDirectory: root)
        let out = root.appendingPathComponent("out")
        let data = try Data(contentsOf: out.appendingPathComponent("info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        #expect(plist as? [String: String] == ["CFBundleIconFile": "Logo", "CFBundleIconName": "Logo"])
        let icns = try Data(contentsOf: out.appendingPathComponent("Logo.icns"))
        #expect(icns.prefix(4) == Data("icns".utf8))
        #expect(icns.count == 24 + 2 * png.count)
        #expect(icns.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self).bigEndian } == UInt32(icns.count))
        #expect(icns[8..<12] == Data("ic11".utf8))
        #expect(icns[(16 + png.count)..<(20 + png.count)] == Data("icp5".utf8))
        let car = try Data(contentsOf: out.appendingPathComponent("Assets.car"))
        // One MSIS entry per logical size even when the pixel dimensions match.
        var table = ByteWriter()
        table.writeFourCC("SISM")
        for field: UInt32 in [1, 2, 16, 16, 1, 32, 32, 2] { table.writeLE(field) }
        #expect(car.range(of: table.data) != nil)
        #expect(car.range(of: Data("macosx".utf8)) != nil)
        #expect(car.range(of: Data("NSAppearanceNameSystem".utf8)) != nil)
        #expect(car.range(of: Data("UIAppearanceAny".utf8)) == nil)
    }

    @Test("Mac icons index sparse point sizes in ascending order", .enabled(if: FileManager.default.fileExists(atPath: "/usr/bin/xcrun")))
    func sparseIconSizes() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("Test.xcassets")
        try TestCatalog.make(at: catalog, colors: [], appIcons: ["Logo"])
        let icons = catalog.appendingPathComponent("Logo.appiconset")
        let json = """
        {
            "images": [
                {"idiom":"mac","size":"128x128","scale":"1x","filename":"large.png"},
                {"idiom":"mac","size":"32x32","scale":"2x","filename":"retina.png"},
                {"idiom":"mac","size":"32x32","scale":"1x","filename":"small.png"}
            ],
            "info":{"version":1,"author":"xcode"}
        }
        """
        for (size, file) in [(128, "large.png"), (64, "retina.png"), (32, "small.png")] {
            try TestCatalog.png(size: size).write(to: icons.appendingPathComponent(file))
        }
        try Data(json.utf8).write(to: icons.appendingPathComponent("Contents.json"))
        let result = try await XCAssetCompiler(deploymentTarget: "14.0", platform: .macOS).compile(catalog: catalog)
        let car = root.appendingPathComponent("Assets.car")
        try result.carData.write(to: car)
        let invocation = try await Subprocess.run(
            .path("/usr/bin/xcrun"), arguments: ["assetutil", "--info", car.path],
            output: .data(limit: .max), error: .string(limit: .max)
        )
        try #require(invocation.terminationStatus.isSuccess)
        let info = try JSONSerialization.jsonObject(with: invocation.standardOutput)
        let entries = try #require(info as? [[String: Any]])
        let logo = entries.filter { $0["Name"] as? String == "Logo" }
        let tables = logo.filter { $0["AssetType"] as? String == "MultiSized Image" }
        try #require(tables.count == 1)
        #expect(tables[0]["Sizes"] as? [String] == ["32x32 index:1 idiom:universal", "128x128 index:2 idiom:universal"])
        let images = logo.filter { $0["AssetType"] as? String == "Icon Image" }
        #expect(images.count == 3)
        for image in images {
            let width = try #require(image["PixelWidth"] as? Int)
            #expect(image["Icon Index"] as? Int == (width == 128 ? 2 : 1))
        }
    }

    @Test("assetutil reads Mac appearance keys", .enabled(if: FileManager.default.fileExists(atPath: "/usr/bin/xcrun")))
    func appearanceKeys() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("Test.xcassets")
        try TestCatalog.make(at: catalog, colors: ["Tint"])
        let url = catalog.appendingPathComponent("Tint.colorset/Contents.json")
        let json = try String(contentsOf: url, encoding: .utf8)
        let light = #""appearances": [{"appearance":"luminosity","value":"light"}], "idiom""#
        try Data(json.replacingOccurrences(of: #""idiom""#, with: light).utf8).write(to: url)
        let compiler = XCAssetCompiler(deploymentTarget: "14.0", platform: .macOS)
        let result = try await compiler.compile(catalog: catalog)
        let car = root.appendingPathComponent("Assets.car")
        try result.carData.write(to: car)
        let invocation = try await Subprocess.run(
            .path("/usr/bin/xcrun"), arguments: ["assetutil", "--info", car.path],
            output: .data(limit: .max), error: .string(limit: .max)
        )
        try #require(invocation.terminationStatus.isSuccess)
        let info = try JSONSerialization.jsonObject(with: invocation.standardOutput)
        let entries = try #require(info as? [[String: Any]])
        let header = try #require(entries.first)
        #expect(header["Platform"] as? String == "macosx")
        #expect(header["PlatformVersion"] as? String == "14.0")
        let appearances = try #require(header["Appearances"] as? [String: Int])
        #expect(appearances["NSAppearanceNameAqua"] == 8)
        #expect(appearances["NSAppearanceNameSystem"] == 0)
    }
}
