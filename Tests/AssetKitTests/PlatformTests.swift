import Foundation
import Testing
@testable import AssetKit

/// The expected values are what actool 27.3 writes for the same catalogs.
@Suite("Platforms")
struct PlatformTests {
    // MARK: Entries

    @Test("Mac entries replace the universal ones with the same traits, and lose their idiom")
    func macImages() throws {
        let entries = try images("""
        { "idiom": "universal", "scale": "1x", "filename": "u1.png" },
        { "idiom": "universal", "scale": "2x", "filename": "u2.png" },
        { "idiom": "universal", "scale": "3x", "filename": "u3.png" },
        { "idiom": "mac", "scale": "1x", "filename": "m1.png" },
        { "idiom": "mac", "scale": "2x" },
        { "idiom": "iphone", "scale": "2x", "filename": "i2.png" },
        { "idiom": "watch", "scale": "2x", "filename": "w2.png" }
        """)
        let kept = Platform.macOS.images(entries, for: [.iphone])
        #expect(kept.compactMap(\.filename) == ["u2.png", "m1.png"])
        #expect(kept.allSatisfy { $0.idiom == .universal })
    }

    @Test("Watch entries are 2x or unscaled, have no appearances, and can be for one size of watch")
    func watchImages() throws {
        let entries = try images("""
        { "idiom": "universal", "scale": "1x", "filename": "u1.png" },
        { "idiom": "universal", "scale": "2x", "filename": "u2.png" },
        { "idiom": "universal", "scale": "3x", "filename": "u3.png" },
        { "idiom": "watch", "scale": "1x", "filename": "w1.png" },
        { "idiom": "watch", "scale": "2x", "filename": "w2.png" },
        { "idiom": "watch", "filename": "w.pdf" },
        { "idiom": "watch", "scale": "2x", "screen-width": ">161", "filename": "40mm.png" },
        { "idiom": "watch", "scale": "2x", "screen-width": ">999", "filename": "unknown.png" },
        { "idiom": "watch", "scale": "2x", "filename": "dark.png",
          "appearances": [{ "appearance": "luminosity", "value": "dark" }] }
        """)
        let kept = Platform.watchOS.images(entries, for: [])
        #expect(kept.compactMap(\.filename) == ["u1.png", "w2.png", "w.pdf", "40mm.png"])
        #expect(kept.last?.idiom == .watch)
    }

    // MARK: Format

    @Test("macOS keys have their own attributes, without an idiom")
    func macKeyFormat() {
        let color = RenditionKey(scale: 1, identifier: 1, element: 85, part: 217)
        let icon = RenditionKey(scale: 2, dimension2: 4, identifier: 2, element: 85, part: 220)
        let p3 = RenditionKey(scale: 1, displayGamut: 1, identifier: 1, element: 85, part: 217)
        #expect(keyFormat(for: [color], platform: .macOS) == [
            .appearance, .localization, .element, .part, .size, .identifier, .layer, .scale,
        ])
        #expect(keyFormat(for: [color, icon, p3], platform: .macOS) == [
            .appearance, .localization, .element, .part, .size, .identifier, .dimension2, .layer, .scale, .displayGamut,
        ])
        #expect(keyFormat(for: [color], platform: .watchOS) == keyFormat(for: [color], platform: .iOS))
    }

    @Test("macOS appearances have AppKit's names, and their own values")
    func macAppearances() {
        let entries = AppearanceKeys.entries(used: [0, 1, 2, 3, 4, 5], platform: .macOS)
        #expect(entries.map { String(decoding: $0.key, as: UTF8.self) } == [
            "NSAppearanceNameSystem",
            "NSAppearanceNameDarkAqua",
            "NSAppearanceNameAccessibilitySystem",
            "NSAppearanceNameAccessibilityDarkAqua",
            "NSAppearanceNameAqua",
            "NSAppearanceNameAccessibilityAqua",
        ])
        #expect(entries.map { $0.value.first } == [0, 1, 3, 6, 8, 9])
        #expect((0...5).map { AppearanceKeys.id(for: $0, platform: .macOS) } == [0, 1, 3, 6, 8, 9])
    }

    @Test("BITMAPKEYS has a bit per watch size, since the subtypes are larger than 31")
    func watchBitmapKeys() {
        let keys = [0, WatchSize.mm38.subtype, WatchSize.mm49.subtype].map {
            RenditionKey(scale: 2, idiom: 5, subtype: $0, identifier: 7, element: 85, part: 181)
        }
        let words = BitmapKeys.descriptor(keys: keys).withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
        let masks = Dictionary(uniqueKeysWithValues: zip(v1KeyFormat, words.dropFirst(4)))
        #expect(masks[.subtype] == 0x1000_0101)
        #expect(masks[.idiom] == 0x20)
    }

    // MARK: App icons

    @Test("A Mac icon has its sizes numbered in order, and an .icns with the small ones")
    func macIcon() async throws {
        let icon = try await appIcon(.macOS, entries: [
            .init(json: #""idiom": "mac", "size": "128x128", "scale": "1x""#, pixels: 128),
            .init(json: #""idiom": "mac", "size": "16x16", "scale": "1x""#, pixels: 16),
            .init(json: #""idiom": "mac", "size": "16x16", "scale": "2x""#, pixels: 32),
            .init(json: #""idiom": "iphone", "size": "60x60", "scale": "2x""#, pixels: 120),
        ])
        #expect(icon.files.map(\.index) == [2, 1, 1])
        #expect(icon.files.map(\.scale) == [1, 1, 2])
        #expect(icon.sizes == [[IconSize(points: 16, index: 1), IconSize(points: 128, index: 2)]])

        #expect(icon.bundle.infoPlistAdditions as? [String: String] == [
            "CFBundleIconFile": "AppIcon", "CFBundleIconName": "AppIcon",
        ])
        #expect(icon.bundle.looseFiles.map(\.name) == ["AppIcon.icns"])
        let icns = [UInt8](try #require(icon.bundle.looseFiles.first).data)
        var types: [String] = []
        var offset = 8
        while offset < icns.count {
            types.append(String(decoding: icns[offset..<offset + 4], as: UTF8.self))
            offset += icns[offset + 4..<offset + 8].reduce(0) { $0 << 8 | Int($1) }
        }
        #expect(types == ["ic13", "ic11", "ic04", "ic07"])
        #expect(offset == icns.count)
        #expect(icns[4..<8].reduce(0) { $0 << 8 | Int($1) } == icns.count)
    }

    @Test("Run-length encodes .icns channels")
    func icnsRuns() {
        #expect([UInt8](ICNS.runLengthEncoded([1, 2, 2, 3, 3, 3, 4])) == [2, 1, 2, 2, 0x80, 3, 0, 4])
        #expect([UInt8](ICNS.runLengthEncoded(Array(repeating: 9, count: 256))) == [0xFF, 9, 0xFB, 9])
        let distinct = (0..<130).map { UInt8($0) }
        #expect([UInt8](ICNS.runLengthEncoded(distinct)) == [0x7F] + distinct[..<128] + [1, 128, 129])
    }

    @Test("Watch icons are keyed by the watch they're for, and need no loose files")
    func watchIcon() async throws {
        let icon = try await appIcon(.watchOS, entries: [
            .init(json: #""idiom": "watch", "size": "24x24", "scale": "2x", "subtype": "38mm""#, pixels: 48),
            .init(json: #""idiom": "watch", "size": "40x40", "scale": "2x", "subtype": "38mm""#, pixels: 80),
            .init(json: #""idiom": "watch", "size": "50x50", "scale": "2x", "subtype": "44mm""#, pixels: 100),
            // not a size that 38mm watches use
            .init(json: #""idiom": "watch", "size": "50x50", "scale": "2x", "subtype": "38mm""#, pixels: 100),
        ])
        #expect(icon.files.map(\.pointSize) == [24, 40, 50])
        #expect(icon.files.map(\.watchSize) == [.mm38, nil, .mm44])
        #expect(icon.files.map(\.index) == [1, 2, 3])
        #expect(icon.sizes == [
            [IconSize(points: 40, index: 2)],
            [IconSize(points: 24, index: 1)],
            [IconSize(points: 50, index: 3)],
        ])
        #expect(icon.bundle.looseFiles.isEmpty)
        let icons = icon.bundle.infoPlistAdditions["CFBundleIcons"] as? [String: [String: String]]
        #expect(icons == ["CFBundlePrimaryIcon": ["CFBundleIconName": "AppIcon"]])
        #expect(icon.bundle.infoPlistAdditions.count == 1)
    }

    @Test("Each platform uses its own entries of a shared icon set")
    func sharedIconSet() async throws {
        let entries: [TestCatalog.IconEntry] = [
            .init(json: #""idiom": "iphone", "size": "60x60", "scale": "2x""#, pixels: 120),
            .init(json: #""idiom": "mac", "size": "16x16", "scale": "1x""#, pixels: 16),
            .init(json: #""idiom": "universal", "platform": "ios", "size": "20x20", "scale": "2x""#, pixels: 40),
            .init(json: #""idiom": "watch", "size": "40x40", "scale": "2x", "subtype": "38mm""#, pixels: 80),
        ]
        #expect(try await appIcon(.iOS, entries: entries).files.map(\.sourceName) == ["0.png", "2.png", "2.png"])
        #expect(try await appIcon(.macOS, entries: entries).files.map(\.sourceName) == ["1.png"])
        let watch = try await appIcon(.watchOS, entries: entries).files
        #expect(watch.map(\.sourceName) == ["3.png"])
        #expect(watch.map(\.idiom) == [.watch])
    }

    @Test("iOS icons are numbered by size, with lists for iPhone and iPad")
    func iOSIcon() async throws {
        let icon = try await appIcon(.iOS, entries: [
            .init(json: #""idiom": "iphone", "size": "57x57", "scale": "1x""#, pixels: 57),
            .init(json: #""idiom": "iphone", "size": "29x29", "scale": "1x""#, pixels: 29),
            .init(json: #""idiom": "ipad", "size": "83.5x83.5", "scale": "2x""#, pixels: 167),
            // both an iPhone and an iPad icon
            .init(json: #""idiom": "universal", "platform": "ios", "size": "38x38", "scale": "2x""#, pixels: 76),
        ])
        #expect(icon.files.map(\.idiom) == [.iphone, .iphone, .ipad, .iphone, .ipad])
        #expect(icon.files.map(\.index) == [3, 1, 4, 2, 2])
        #expect(icon.sizes == [
            [IconSize(points: 29, index: 1), IconSize(points: 38, index: 2), IconSize(points: 57, index: 3)],
            [IconSize(points: 38, index: 2), IconSize(points: 83, index: 4)],
        ])
    }

    @Test("--standalone-icon-behavior picks the files next to Assets.car")
    func standaloneIcons() throws {
        let png = try TestCatalog.png(size: 32)
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try png.write(to: root.appendingPathComponent("icon.png"))
        func emit(
            _ platform: Platform, _ entry: String, _ behavior: StandaloneIconBehavior
        ) throws -> AppIconPlistResult {
            let json = #"{ "images": [{ "filename": "icon.png", \#(entry) }], "info": { "version": 1, "author": "xcode" } }"#
            let contents = try JSONDecoder().decode(AppIconContents.self, from: Data(json.utf8))
            return try AppIconPlistEmitter.emit(
                LoadedAppIcon(name: "AppIcon", directory: root, contents: contents),
                platform: platform,
                standaloneIcons: behavior
            )
        }

        let mac = #""idiom": "mac", "size": "16x16", "scale": "2x""#
        let none = try emit(.macOS, mac, .none)
        #expect(none.looseFiles.isEmpty)
        #expect(none.infoPlistAdditions as? [String: String] == ["CFBundleIconName": "AppIcon"])

        let phone = #""idiom": "iphone", "size": "60x60", "scale": "2x""#
        #expect(try emit(.iOS, phone, .all).looseFiles.map(\.name) == ["AppIcon60x60@2x.png"])
        let phoneNone = try emit(.iOS, phone, .none)
        #expect(phoneNone.looseFiles.isEmpty && phoneNone.iconFiles.count == 1)
        #expect(phoneNone.infoPlistAdditions["CFBundleIconFiles"] == nil)
        let icons = phoneNone.infoPlistAdditions["CFBundleIcons"] as? [String: any Sendable]
        #expect(icons?["CFBundlePrimaryIcon"] as? [String: String] == ["CFBundleIconName": "AppIcon"])
    }

    // MARK: Diagnostics

    @Test("Icons with the wrong size, or without a slot, are left out with a warning")
    func unusableIcons() async throws {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        func applicable(_ entries: [TestCatalog.IconEntry]) async throws -> (icon: LoadedAppIcon?, warnings: [String]) {
            let catalog = root.appendingPathComponent("\(UUID().uuidString).xcassets")
            try TestCatalog.makeAppIcon(in: catalog, entries: entries)
            let loaded = try await CatalogLoader(platform: .macOS).load(catalog: catalog)
            return try #require(loaded.appIcons.first).applicable(to: .macOS)
        }
        func mac(_ size: String, _ scale: String, pixels: Int) -> TestCatalog.IconEntry {
            .init(json: #""idiom": "mac", "size": "\#(size)x\#(size)", "scale": "\#(scale)""#, pixels: pixels)
        }

        let (icon, warnings) = try await applicable([
            mac("16", "1x", pixels: 16),
            mac("16", "1x", pixels: 16), // repeated
            mac("32", "1x", pixels: 48), // wrong size
            mac("32", "1x", pixels: 32), // the one before still takes up the slot
            mac("64", "1x", pixels: 64), // not a Mac icon size
            mac("16", "3x", pixels: 48),
        ])
        #expect(icon?.contents.images.map(\.filename) == ["0.png"])
        #expect(warnings == [
            "2.png is 48x48 but should be 32x32, so it was left out.",
            #"The app icon set "AppIcon" has 4 unassigned children: 1.png, 3.png, 4.png, 5.png."#,
        ])

        let (none, warning) = try await applicable([mac("32", "1x", pixels: 48)])
        #expect(none == nil)
        #expect(warning.count == 1)
    }

    @Test("Entries for other platforms can have values AssetKit doesn't know")
    func undecodableEntries() throws {
        func decode(_ entry: String, for platform: Platform) throws -> Int {
            let decoder = JSONDecoder()
            decoder.userInfo[.platform] = platform
            let json = #"{ "images": [\#(entry)], "info": { "version": 1, "author": "xcode" } }"#
            return try decoder.decode(ImageSetContents.self, from: Data(json.utf8)).images.count
        }
        let entry = #"{ "idiom": "watch", "scale": "4x", "filename": "a.png" }"#
        #expect(try decode(entry, for: .iOS) == 0)
        #expect(try decode(entry, for: .macOS) == 0)
        #expect(throws: DecodingError.self) { try decode(entry, for: .watchOS) }
        // CarPlay has app icons, but not images.
        #expect(try decode(#"{ "idiom": "car", "scale": "4x", "filename": "a.png" }"#, for: .iOS) == 0)
    }

    @Test("Warns about HEIF images on watchOS")
    func watchHEIF() async throws {
        let heif = try #require(
            Bundle.module.url(forResource: "Rotated", withExtension: "heic", subdirectory: "Fixtures/HEIF")
        )
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("A.xcassets")
        let set = catalog.appendingPathComponent("Photo.imageset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: heif, to: set.appendingPathComponent("photo.heic"))
        let json = #"{ "images": [{ "idiom": "universal", "filename": "photo.heic" }], "info": { "version": 1, "author": "xcode" } }"#
        try Data(json.utf8).write(to: set.appendingPathComponent("Contents.json"))

        for platform in Platform.allCases {
            let result = try await XCAssetCompiler(
                platform: platform, deploymentTarget: platform.defaultDeploymentTarget
            ).compile(catalog: catalog)
            #expect(result.warnings.count == (platform == .watchOS ? 1 : 0))
        }
    }

    // MARK: Helpers

    private func images(_ json: String) throws -> [ImageSetContents.Image] {
        try JSONDecoder().decode(
            ImageSetContents.self,
            from: Data(#"{ "images": [\#(json)], "info": { "version": 1, "author": "xcode" } }"#.utf8)
        ).images
    }

    private func appIcon(
        _ platform: Platform,
        entries: [TestCatalog.IconEntry]
    ) async throws -> (files: [IconFile], sizes: [[IconSize]], bundle: AppIconBundle) {
        let root = try TestCatalog.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("A.xcassets")
        try TestCatalog.makeAppIcon(in: catalog, entries: entries)

        let loaded = try await CatalogLoader(platform: platform).load(catalog: catalog)
        let icon = try #require(try loaded.appIcons.first?.applicable(to: platform).icon)
        let files = try AppIconPlistEmitter.emit(icon, platform: platform).iconFiles
        let sizes = ImageRenderer.appIconSizeRenditions(for: icon, files: files).compactMap { rendition in
            if case .iconSizes(let sizes) = rendition.body { sizes } else { nil }
        }
        let result = try await XCAssetCompiler(
            platform: platform, deploymentTarget: platform.defaultDeploymentTarget
        ).compile(catalog: catalog)
        return (files, sizes, try #require(result.appIconBundle))
    }
}
