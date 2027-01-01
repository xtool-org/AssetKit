import Foundation

public struct CompileResult: Sendable {
    /// The compiled `Assets.car` bytes. Always present, even if the catalog
    /// contained no assets (callers receive a structurally valid empty CAR).
    public var carData: Data

    /// Glue needed to ship an `.appiconset` as part of an app bundle.
    /// `nil` if no app icon was compiled.
    public var appIconBundle: AppIconBundle?

    /// Assets that were skipped, such as types AssetKit can't compile yet.
    public var warnings: [AssetWarning]

    public init(carData: Data, appIconBundle: AppIconBundle? = nil, warnings: [AssetWarning] = []) {
        self.carData = carData
        self.appIconBundle = appIconBundle
        self.warnings = warnings
    }
}

/// App-bundle glue derived from the catalog's `.appiconset`. The .car
/// alone is not enough to ship an iOS app icon: SpringBoard's icon-render
/// pipeline falls back to a set of loose PNGs in the bundle root, and the
/// `Info.plist` must declare them. macOS apps have an `.icns` file instead,
/// and watchOS apps only need the `Info.plist` keys.
public struct AppIconBundle: Sendable {
    /// The basename of the `.appiconset` (e.g. "AppIcon"), used as the
    /// `CFBundleIconName` value.
    public var primaryIconName: String

    /// Plist keys to merge into the app's `Info.plist`. On iOS, includes
    /// `CFBundleIconName`, `CFBundleIcons`, `CFBundleIcons~ipad`, and the
    /// flat `CFBundleIconFiles` fallback list. On macOS, `CFBundleIconName`
    /// and `CFBundleIconFile`, and on watchOS, `CFBundleIcons`.
    public var infoPlistAdditions: [String: any Sendable]

    /// Files that must be copied into the app bundle alongside `Assets.car`:
    /// an `.icns` on macOS, none on watchOS, and PNGs on iOS, named per
    /// `CFBundleIconFiles` entries (e.g. `AppIcon60x60@2x.png`). SpringBoard's
    /// icon-rendering pipeline reads the PNGs directly when CoreUI's rendition
    /// lookup misses (which happens when our CRC32-derived NameIdentifier
    /// differs from actool's hash) -- without them, home-screen icons fail to
    /// render.
    public var looseFiles: [LooseFile]

    public init(
        primaryIconName: String,
        infoPlistAdditions: [String: any Sendable],
        looseFiles: [LooseFile]
    ) {
        self.primaryIconName = primaryIconName
        self.infoPlistAdditions = infoPlistAdditions
        self.looseFiles = looseFiles
    }
}

public struct LooseFile: Sendable {
    /// Filename relative to the app bundle root (e.g. "AppIcon60x60@2x.png").
    public var name: String
    public var data: Data

    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

public struct XCAssetCompiler: Sendable {
    public var deploymentTarget: String
    /// Strategy used to rasterise `.svg` sources. Defaults to
    /// `ResvgRasterizer`.
    public var svgRasterizer: any SVGRasterizer
    /// The devices to compile image and color sets for, like actool's
    /// `--target-device`. Empty compiles every iOS idiom. App icons aren't
    /// thinned yet. Devices other than the platform's have no effect, so this
    /// only matters for iOS.
    public var targetDevices: Set<TargetDevice>
    /// The platform to compile for.
    public var platform: Platform

    public init(
        platform: Platform = .iOS,
        deploymentTarget: String,
        svgRasterizer: any SVGRasterizer = ResvgRasterizer(),
        targetDevices: Set<TargetDevice> = []
    ) {
        self.platform = platform
        self.deploymentTarget = deploymentTarget
        self.svgRasterizer = svgRasterizer
        self.targetDevices = targetDevices
    }

    /// Compiles a single catalog. Its `.appiconset`, if any, becomes the
    /// app icon; more than one is an error.
    ///
    /// - Throws: An ``AssetError`` for a problem with one asset, or an
    ///   ``XCAssetCompilerError`` otherwise.
    public func compile(catalog catalogURL: URL) async throws -> CompileResult {
        let loaded = try await CatalogLoader(platform: platform, targetDevices: targetDevices).load(catalog: catalogURL)
        guard loaded.appIcons.count <= 1 else {
            throw XCAssetCompilerError.multipleAppIconSets(loaded.appIcons.map(\.name).sorted())
        }
        return try await compile(loaded: [loaded], appIcon: loaded.appIcons.first.map { ($0, loaded) })
    }

    /// Compiles several catalogs into one `Assets.car`, as actool does.
    ///
    /// - Parameter appIconName: The `.appiconset` to compile as the app
    ///   icon (actool's `--app-icon`). Other app icon sets are skipped. If
    ///   `nil`, no app icon is compiled.
    /// - Throws: An ``AssetError`` for a problem with one asset, or an
    ///   ``XCAssetCompilerError`` otherwise.
    public func compile(catalogs catalogURLs: [URL], appIcon appIconName: String?) async throws -> CompileResult {
        let loader = CatalogLoader(platform: platform, targetDevices: targetDevices)
        var loaded: [LoadedCatalog] = []
        for url in catalogURLs {
            loaded.append(try await loader.load(catalog: url))
        }

        var appIcon: (LoadedAppIcon, LoadedCatalog)?
        if let appIconName {
            let matches = loaded.lazy.flatMap { catalog in catalog.appIcons.lazy.map { ($0, catalog) } }
            guard let match = matches.first(where: { $0.0.name == appIconName }) else {
                throw XCAssetCompilerError.appIconNotFound(appIconName)
            }
            appIcon = match
        }
        return try await compile(loaded: loaded, appIcon: appIcon)
    }

    private func compile(
        loaded catalogs: [LoadedCatalog],
        appIcon: (icon: LoadedAppIcon, catalog: LoadedCatalog)?
    ) async throws -> CompileResult {
        var renditions: [Rendition] = []
        var warnings = catalogs.flatMap(\.warnings)

        for catalog in catalogs {
            for imageSet in catalog.imageSets {
                renditions += try await located(catalog, imageSet.relativePath) {
                    try await ImageRenderer.renditions(for: imageSet, platform: platform, svgRasterizer: svgRasterizer)
                }
                if imageSet.contents.images.contains(where: { !platform.supports($0) }) {
                    // actool leaves them out as well, but doesn't say so.
                    warnings.append(AssetWarning(
                        location: assetLocation(catalog: catalog.url, relativePath: imageSet.relativePath),
                        message: "HEIF images aren't supported on \(platform.rawValue), so \"\(imageSet.name)\" can't use them."
                    ))
                }
            }
            for colorSet in catalog.colorSets {
                renditions += try await located(catalog, colorSet.relativePath) {
                    try ColorRenderer.renditions(for: colorSet)
                }
            }
        }

        var appIconBundle: AppIconBundle?
        if let (appIcon, catalog) = appIcon {
            try await located(catalog, appIcon.relativePath) {
                guard let appIcon = try appIcon.applicable(to: platform) else { return }
                let plist = try AppIconPlistEmitter.emit(appIcon, platform: platform)
                renditions += try ImageRenderer.appIconRenditions(for: appIcon, files: plist.iconFiles)
                if platform != .iOS {
                    renditions += ImageRenderer.appIconSizeRenditions(for: appIcon, files: plist.iconFiles)
                }
                appIconBundle = AppIconBundle(
                    primaryIconName: plist.iconName,
                    infoPlistAdditions: plist.infoPlistAdditions,
                    looseFiles: plist.looseFiles
                )
            }
        }

        let writer = CARWriter(platform: platform, deploymentTarget: deploymentTarget, renditions: renditions)
        let bytes = try writer.write()

        return CompileResult(carData: bytes, appIconBundle: appIconBundle, warnings: warnings)
    }

    /// Runs `body`, attributing the ``XCAssetCompilerError``s it throws to
    /// the asset at `relativePath` in `catalog`.
    private func located<T>(
        _ catalog: LoadedCatalog,
        _ relativePath: String,
        _ body: () async throws -> T
    ) async throws -> T {
        do {
            return try await body()
        } catch let error as XCAssetCompilerError {
            throw AssetError(location: assetLocation(catalog: catalog.url, relativePath: relativePath), error: error)
        }
    }
}
