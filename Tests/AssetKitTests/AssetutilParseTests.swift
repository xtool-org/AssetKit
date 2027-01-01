import Foundation
import Subprocess
import Testing
@testable import AssetKit

/// End-to-end CI gate: compile the bundled fixture catalog, then shell out to
/// Apple's `assetutil --info` and assert it parses our `Assets.car` cleanly
/// with the expected rendition fields. macOS-only; the test is skipped where
/// `xcrun` is unavailable.
///
/// This is the durable verification for CoreUI format compatibility. The
/// underlying byte format drifts across Xcode releases (see
/// `Sources/AssetKit/CAR/KeyFormat.swift`), so this test will catch
/// the regression on a future macOS runner before users do.
@Suite("assetutil parse gate")
struct AssetutilParseTests {

    @Test(
        "assetutil parses the compiled Assets.car and reports expected fields",
        .enabled(if: FileManager.default.fileExists(atPath: "/usr/bin/xcrun"))
    )
    func parsesCleanly() async throws {
        let bundle = Bundle.module
        guard let fixtureURL = bundle.url(
            forResource: "Test",
            withExtension: "xcassets",
            subdirectory: "Fixtures"
        ) else {
            Issue.record("Fixtures/Test.xcassets missing from test bundle")
            return
        }

        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("xcasset-assetutil-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let compiler = XCAssetCompiler(
            deploymentTarget: "16.0",
            svgRasterizer: StubSVGRasterizer()
        )
        let result = try await compiler.compile(catalog: fixtureURL)
        guard let entries = try await info(result.carData, in: scratch) else { return }

        try assertHeader(entries.first)

        let renditions = entries.dropFirst().filter { $0["AssetType"] as? String == "Icon Image" }
        #expect(renditions.count == 2, "expected two raw Icon Image renditions (@2x and @3x)")

        for (i, rendition) in renditions.enumerated() {
            #expect(rendition["Idiom"] as? String == "phone", "rendition[\(i)] idiom")
            #expect(rendition["Name"] as? String == "AppIcon", "rendition[\(i)] name")
            #expect(rendition["Encoding"] as? String == "ARGB", "rendition[\(i)] encoding")
            #expect(rendition["BitsPerComponent"] as? Int == 8, "rendition[\(i)] BitsPerComponent")
            #expect(rendition["ColorModel"] as? String == "RGB", "rendition[\(i)] ColorModel")
            #expect((rendition["Colorspace"] as? String)?.lowercased() == "srgb", "rendition[\(i)] Colorspace")
        }

        let twoX = renditions.first { ($0["Scale"] as? Int) == 2 }
        let threeX = renditions.first { ($0["Scale"] as? Int) == 3 }
        #expect(twoX?["PixelWidth"] as? Int == 120)
        #expect(twoX?["PixelHeight"] as? Int == 120)
        #expect(twoX?["RenditionName"] as? String == "icon@2x.png")
        #expect(threeX?["PixelWidth"] as? Int == 180)
        #expect(threeX?["PixelHeight"] as? Int == 180)
        #expect(threeX?["RenditionName"] as? String == "icon@3x.png")
    }

    @Test(
        "assetutil parses macOS and watchOS catalogs",
        .enabled(if: FileManager.default.fileExists(atPath: "/usr/bin/xcrun")),
        arguments: [
            (Platform.macOS, "macosx", #""idiom": "mac", "size": "16x16", "scale": "2x""#, 32),
            (Platform.watchOS, "watch", #""idiom": "watch", "size": "24x24", "scale": "2x", "subtype": "38mm""#, 48),
        ]
    )
    func otherPlatforms(platform: Platform, name: String, icon: String, pixels: Int) async throws {
        let scratch = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let catalog = scratch.appendingPathComponent("A.xcassets")
        try TestCatalog.make(at: catalog, colors: ["Accent"])
        try TestCatalog.makeAppIcon(in: catalog, entries: [.init(json: icon, pixels: pixels)])

        let compiler = XCAssetCompiler(platform: platform, deploymentTarget: platform.defaultDeploymentTarget)
        let car = try await compiler.compile(catalog: catalog).carData
        guard let entries = try await info(car, in: scratch) else { return }

        #expect(entries.first?["Platform"] as? String == name)
        func entry(_ type: String) throws -> [String: Any] {
            try #require(entries.first { $0["AssetType"] as? String == type }, "no \(type)")
        }
        #expect(try entry("Color")["Name"] as? String == "Accent")
        let image = try entry("Icon Image")
        #expect(image["PixelWidth"] as? Int == pixels)
        #expect(image["Icon Index"] as? Int == 1)
        let sizes = try entry("MultiSized Image")
        #expect(sizes["Name"] as? String == "AppIcon")
        #expect((sizes["Sizes"] as? [String])?.count == 1)
    }

    /// The output of `assetutil --info` for a catalog, or `nil` if it can't
    /// be parsed, which is recorded as an issue.
    private func info(_ carData: Data, in scratch: URL) async throws -> [[String: Any]]? {
        let carURL = scratch.appendingPathComponent("Assets.car")
        try carData.write(to: carURL)

        let invocation = try await Subprocess.run(
            .path("/usr/bin/xcrun"),
            arguments: ["assetutil", "--info", carURL.path],
            output: .data(limit: .max),
            error: .string(limit: .max)
        )

        if !invocation.terminationStatus.isSuccess {
            Issue.record("""
            xcrun assetutil \(invocation.terminationStatus):
            \(invocation.standardError)
            """)
            return nil
        }

        guard let entries = try JSONSerialization.jsonObject(with: invocation.standardOutput) as? [[String: Any]] else {
            Issue.record("assetutil output did not parse as a JSON array of objects")
            return nil
        }
        return entries
    }

    private func assertHeader(_ header: [String: Any]?) throws {
        guard let header else {
            Issue.record("assetutil output missing header entry")
            return
        }
        #expect(header["StorageVersion"] as? Int == 17, "StorageVersion mismatch")
        #expect(header["Platform"] as? String == "ios", "Platform mismatch")
        #expect(header["SchemaVersion"] as? Int == 2, "SchemaVersion mismatch")
    }
}
