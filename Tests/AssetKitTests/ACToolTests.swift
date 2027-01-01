import Foundation
import Testing
import AssetKit

@Suite("ACTool")
struct ACToolTests {
    @Test("--version matches what SwiftBuild decodes")
    func version() async throws {
        let output = try await ACTool(arguments: ["--version", "--output-format", "xml1"])
            .run(workingDirectory: FileManager.default.temporaryDirectory)
        let plist = try #require(try plist(output))
        let version = try #require(plist["com.apple.actool.version"] as? [String: String])
        #expect(version["bundle-version"] == ACTool.bundleVersion)
        #expect(version["short-bundle-version"] == ACTool.shortBundleVersion)
    }

    @Test("Human-readable --version")
    func versionText() async throws {
        let output = try await ACTool(arguments: ["--version", "--output-format", "human-readable-text"])
            .run(workingDirectory: FileManager.default.temporaryDirectory)
        #expect(String(decoding: output, as: UTF8.self) == """
        /* com.apple.actool.version */
        bundle-version: \(ACTool.bundleVersion)
        short-bundle-version: \(ACTool.shortBundleVersion)

        """)
    }

    @Test("Unknown arguments are reported as actool errors")
    func unknownArgument() throws {
        let error = #expect(throws: ACToolError.self) {
            try ACTool(arguments: ["--bogus-flag"])
        }
        #expect(error?.exitCode == 1)
        let plist = try #require(try error.flatMap { try plist($0.output) })
        let errors = plist["com.apple.actool.errors"] as? [[String: String]]
        #expect(errors?.first?["description"]?.contains("--bogus-flag") == true)
    }

    @Test("--help exits successfully")
    func help() {
        let error = #expect(throws: ACToolError.self) {
            try ACTool(arguments: ["--help"])
        }
        #expect(error?.exitCode == 0)
        #expect(error?.description.contains("USAGE: actool") == true)
    }

    @Test("Asset tag combinations are empty")
    func assetTagCombinations() async throws {
        let output = try await ACTool(arguments: ["--print-asset-tag-combinations", "--output-format", "xml1"])
            .run(workingDirectory: FileManager.default.temporaryDirectory)
        let plist = try #require(try plist(output))
        #expect((plist["com.apple.actool.asset-tag-combinations"] as? [Any])?.isEmpty == true)
    }

    @Test("Compiles the way SwiftBuild invokes it")
    func compile() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestCatalog.make(at: root.appendingPathComponent("A.xcassets"), colors: ["Accent"], appIcons: ["AppIcon"])
        try TestCatalog.make(at: root.appendingPathComponent("B.xcassets"), colors: ["Other"])

        // Relative paths, like SwiftBuild's, resolved against the working directory.
        let tool = try ACTool(arguments: [
            "--output-format", "human-readable-text",
            "--notices", "--warnings",
            "--export-dependency-info", "out/assetcatalog_dependencies_thinned",
            "--output-partial-info-plist", "out/assetcatalog_generated_info.plist_thinned",
            "--app-icon", "AppIcon",
            "--accent-color", "Accent",
            "--compress-pngs",
            "--enable-on-demand-resources", "NO",
            "--development-region", "en",
            "--target-device", "iphone",
            "--target-device", "ipad",
            "--minimum-deployment-target", "17.0",
            "--platform", "iphoneos",
            "--compile", "out/thinned",
            "A.xcassets", "B.xcassets",
        ])
        let output = String(decoding: try await tool.run(workingDirectory: root), as: UTF8.self)

        let out = root.appendingPathComponent("out").standardizedFileURL
        let plistURL = out.appendingPathComponent("assetcatalog_generated_info.plist_thinned")
        let car = out.appendingPathComponent("thinned/Assets.car")
        let icon = out.appendingPathComponent("thinned/AppIcon60x60@2x.png")
        #expect(output == """
        /* com.apple.actool.compilation-results */
        \(plistURL.path)
        \(icon.path)
        \(car.path)


        """)

        let carData = try Data(contentsOf: car)
        #expect(carData.starts(with: Data("BOMStore".utf8)))
        // Assets from both catalogs end up in the one CAR.
        #expect(carData.range(of: Data("Accent".utf8)) != nil)
        #expect(carData.range(of: Data("Other".utf8)) != nil)
        #expect(FileManager.default.fileExists(atPath: icon.path))

        let partial = try #require(try plist(Data(contentsOf: plistURL)))
        #expect(partial["NSAccentColorName"] as? String == "Accent")
        let icons = partial["CFBundleIcons"] as? [String: Any]
        let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        #expect(primary?["CFBundleIconFiles"] as? [String] == ["AppIcon60x60"])

        let deps = try Data(contentsOf: out.appendingPathComponent("assetcatalog_dependencies_thinned"))
        #expect(dependencyRecords(deps) == [
            .init(opcode: 0x00, path: "actool-\(ACTool.bundleVersion)"),
            .init(opcode: 0x10, path: root.appendingPathComponent("A.xcassets").standardizedFileURL.path),
            .init(opcode: 0x10, path: root.appendingPathComponent("B.xcassets").standardizedFileURL.path),
            .init(opcode: 0x40, path: plistURL.path),
            .init(opcode: 0x40, path: icon.path),
            .init(opcode: 0x40, path: car.path),
        ])
    }

    @Test("Without --app-icon, no icon is compiled")
    func noAppIcon() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestCatalog.make(at: root.appendingPathComponent("A.xcassets"), colors: [], appIcons: ["AppIcon"])

        let output = try await ACTool(arguments: [
            "--compile", "out", "--output-partial-info-plist", "out/partial.plist", "A.xcassets",
        ]).run(workingDirectory: root)
        let plist = try #require(try plist(output))
        let results = plist["com.apple.actool.compilation-results"] as? [String: [String]]
        #expect(results?["output-files"]?.map { URL(fileURLWithPath: $0).lastPathComponent } == [
            "partial.plist", "Assets.car",
        ])
        let partial = try #require(try self.plist(Data(contentsOf: root.appendingPathComponent("out/partial.plist"))))
        #expect(partial.isEmpty)
    }

    @Test("A missing app icon fails with actool's exit code")
    func missingAppIcon() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestCatalog.make(at: root.appendingPathComponent("A.xcassets"), colors: ["Accent"])

        let tool = try ACTool(arguments: [
            "--output-format", "human-readable-text",
            "--compile", "out",
            "--output-partial-info-plist", "out/partial.plist",
            "--export-dependency-info", "deps/deps",
            "--app-icon", "Missing",
            "A.xcassets",
        ])
        let error = await #expect(throws: ACToolError.self) {
            try await tool.run(workingDirectory: root)
        }
        #expect(error?.exitCode == 1)
        let catalog = root.appendingPathComponent("A.xcassets").standardizedFileURL.path
        #expect(error?.description == """
        /* com.apple.actool.errors */
        \(catalog): error: None of the input catalogs contained a matching app icon set named "Missing".

        """)
        // SwiftBuild expects the dependency info to exist regardless.
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("deps/deps").path))
    }

    @Test("Diagnostics about an asset are located at it, not at the first catalog")
    func assetDiagnostics() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestCatalog.make(at: root.appendingPathComponent("A.xcassets"), colors: ["Accent"])
        let b = root.appendingPathComponent("B.xcassets")
        try TestCatalog.make(at: b, colors: [])
        let info = #""info": { "version": 1, "author": "xcode" }"#
        func write(_ path: String, _ contents: String) throws {
            let dir = b.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: dir.appendingPathComponent("Contents.json"))
        }
        try write("Rocket.symbolset", #"{ "symbols": [], \#(info) }"#)

        let arguments = ["--output-format", "human-readable-text", "--compile", "out", "A.xcassets", "B.xcassets"]
        let output = try await ACTool(arguments: arguments).run(workingDirectory: root)
        let catalog = b.standardizedFileURL.path
        #expect(String(decoding: output, as: UTF8.self).hasPrefix("""
        /* com.apple.actool.warnings */
        \(catalog):./Rocket.symbolset: warning: Symbol image sets aren't supported yet, so "Rocket" was skipped.

        """))

        try write("Broken.imageset", #"{ "images": ["#)
        let error = await #expect(throws: ACToolError.self) {
            try await ACTool(arguments: arguments).run(workingDirectory: root)
        }
        #expect(error?.description.contains("\n\(catalog):./Broken.imageset: error: Could not parse") == true)
    }

    @Test("Thins for the --target-device families it's given")
    func targetDevices() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("A.xcassets")
        try TestCatalog.make(at: catalog, colors: ["Shared"])
        let dir = catalog.appendingPathComponent("PadOnly.colorset")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let color = #"{ "color-space": "srgb", "components": { "red": "1", "green": "0", "blue": "0", "alpha": "1" } }"#
        let json = #"{ "colors": [{ "idiom": "ipad", "color": \#(color) }], "info": { "version": 1, "author": "xcode" } }"#
        try Data(json.utf8).write(to: dir.appendingPathComponent("Contents.json"))

        func symbols(_ devices: [String]) async throws -> String {
            let arguments = ["--compile", "out", "--generate-swift-asset-symbols", "Symbols.swift", "A.xcassets"]
                + devices.flatMap { ["--target-device", $0] }
            _ = try await ACTool(arguments: arguments).run(workingDirectory: root)
            return try String(contentsOf: root.appendingPathComponent("Symbols.swift"), encoding: .utf8)
        }

        let phone = try await symbols(["iphone", "watch"])
        #expect(phone.contains("static let shared ") && !phone.contains("padOnly"))
        let pad = try await symbols(["ipad"])
        #expect(pad.contains("static let shared ") && pad.contains("static let padOnly "))
    }

    @Test("tvOS, visionOS and Mac Catalyst are errors", arguments: [
        ["--platform", "appletvos"],
        ["--platform", "xros"],
        ["--platform", "macosx", "--ui-framework-family", "uikit"],
    ])
    func unsupportedPlatform(_ arguments: [String]) async throws {
        let tool = try ACTool(arguments: ["--compile", "out"] + arguments + ["A.xcassets"])
        let error = await #expect(throws: ACToolError.self) {
            try await tool.run(workingDirectory: FileManager.default.temporaryDirectory)
        }
        #expect(error?.exitCode == 1)
    }

    @Test("Lists a Mac app's .icns with the outputs")
    func macOS() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestCatalog.makeAppIcon(in: root.appendingPathComponent("A.xcassets"), entries: [
            .init(json: #""idiom": "mac", "size": "16x16", "scale": "1x""#, pixels: 16),
        ])
        let output = try await ACTool(arguments: [
            "--compile", "out", "--platform", "macosx", "--minimum-deployment-target", "14.0",
            "--app-icon", "AppIcon", "--output-partial-info-plist", "out/partial.plist", "A.xcassets",
        ]).run(workingDirectory: root)
        let results = try #require(try plist(output))["com.apple.actool.compilation-results"] as? [String: [String]]
        #expect(results?["output-files"]?.map { URL(fileURLWithPath: $0).lastPathComponent } == [
            "partial.plist", "AppIcon.icns", "Assets.car",
        ])
        let partial = try #require(try plist(Data(contentsOf: root.appendingPathComponent("out/partial.plist"))))
        #expect(partial as? [String: String] == ["CFBundleIconFile": "AppIcon", "CFBundleIconName": "AppIcon"])
    }

    // MARK: - Helpers

    private func plist(_ data: Data) throws -> [String: Any]? {
        try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}

private struct DependencyRecord: Equatable {
    var opcode: UInt8
    var path: String
}

private func dependencyRecords(_ data: Data) -> [DependencyRecord] {
    var records: [DependencyRecord] = []
    var bytes = data[...]
    while let opcode = bytes.first {
        let rest = bytes.dropFirst()
        let end = rest.firstIndex(of: 0) ?? rest.endIndex
        records.append(DependencyRecord(opcode: opcode, path: String(decoding: rest[..<end], as: UTF8.self)))
        bytes = rest[end...].dropFirst()
    }
    return records
}
