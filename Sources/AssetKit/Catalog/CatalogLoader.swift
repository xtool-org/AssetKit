import Foundation

struct LoadedCatalog: Sendable {
    var url: URL
    var imageSets: [LoadedImageSet]
    var colorSets: [LoadedColorSet]
    var appIcons: [LoadedAppIcon]
    /// Assets that were skipped, such as types AssetKit can't compile yet.
    var warnings: [AssetWarning] = []
}

struct LoadedImageSet: Sendable {
    var name: String
    var directory: URL
    var contents: ImageSetContents
    /// The directory's path in the catalog, including folders that don't
    /// provide a namespace, like "Icons/Star.imageset".
    var relativePath = ""
}

struct LoadedColorSet: Sendable {
    var name: String
    var directory: URL
    var contents: ColorSetContents
    /// The directory's path in the catalog, like "Brand.colorset".
    var relativePath = ""
}

struct LoadedAppIcon: Sendable {
    var name: String
    var directory: URL
    var contents: AppIconContents
    /// The directory's path in the catalog, like "AppIcon.appiconset".
    var relativePath = ""
}

/// How the loader treats a folder in a catalog, going by its extension.
private enum FolderKind {
    case imageSet
    case colorSet
    case appIconSet
    /// An asset type actool compiles that AssetKit doesn't yet.
    /// The associated value names it for the warning.
    case unsupported(String)
    /// An asset type for another platform, which actool doesn't compile.
    case otherPlatform
    /// A plain folder. actool treats folders with extensions it doesn't
    /// know (like "Icons.v2") the same way.
    case group

    init(extension ext: String, platform: Platform) {
        switch ext {
        case "imageset": self = .imageSet
        case "colorset": self = .colorSet
        case "appiconset": self = .appIconSet
        case "symbolset": self = .unsupported("Symbol image sets")
        case "dataset": self = .unsupported("Data sets")
        case "spriteatlas": self = .unsupported("Sprite atlases")
        case "textureset", "cubetextureset", "mipmapset": self = .unsupported("Texture sets")
        case "arresourcegroup": self = .unsupported("AR resource groups")
        case "launchimage": self = .unsupported("Launch images")
        case "stickerpack": self = .unsupported("Sticker packs")
        case "iconset": self = platform == .macOS ? .unsupported("Icon sets") : .otherPlatform
        case "complicationset": self = platform == .watchOS ? .unsupported("Complication sets") : .otherPlatform
        // tvOS image stacks and brand assets, visionOS icons.
        case "imagestack", "brandassets", "solidimagestack": self = .otherPlatform
        default: self = .group
        }
    }
}

struct CatalogLoader: Sendable {
    var platform: Platform
    /// The devices to keep image and color entries for. Empty keeps them all.
    var targetDevices: Set<TargetDevice>

    init(platform: Platform = .iOS, targetDevices: Set<TargetDevice> = []) {
        self.platform = platform
        self.targetDevices = targetDevices
    }

    /// - Throws: An ``AssetError`` for a problem with one asset, or an
    ///   ``XCAssetCompilerError`` for one with the catalog itself.
    func load(catalog url: URL) async throws -> LoadedCatalog {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            throw XCAssetCompilerError.notADirectory(path: url.path)
        }

        let decoder = JSONDecoder()
        decoder.userInfo[.platform] = platform

        var imageSets: [LoadedImageSet] = []
        var colorSets: [LoadedColorSet] = []
        var appIcons: [LoadedAppIcon] = []
        var warnings: [AssetWarning] = []

        try walk(url, namespace: "", relativePath: "", fileManager: fm, decoder: decoder) { entry, kind, namespace, path in
            let name = namespace + entry.deletingPathExtension().lastPathComponent
            switch kind {
            case .imageSet:
                var contents = try decode(ImageSetContents.self, at: entry, decoder: decoder)
                contents.images = platform.images(contents.images, for: targetDevices)
                // Like an empty color set, a set without images gets no symbol.
                guard contents.images.contains(where: \.hasContent) else { return }
                imageSets.append(LoadedImageSet(name: name, directory: entry, contents: contents, relativePath: path))
            case .colorSet:
                var contents = try decode(ColorSetContents.self, at: entry, decoder: decoder)
                // actool compiles nothing for an entry without a color, and
                // generates no symbol for a set that's left without entries.
                contents.colors.removeAll { $0.color == nil }
                contents.colors = platform.colors(contents.colors, for: targetDevices)
                guard !contents.colors.isEmpty else { return }
                colorSets.append(LoadedColorSet(name: name, directory: entry, contents: contents, relativePath: path))
            case .appIconSet:
                guard namespace.isEmpty else { throw XCAssetCompilerError.appIconSetInNamespace(name) }
                let contents = try decode(AppIconContents.self, at: entry, decoder: decoder)
                appIcons.append(LoadedAppIcon(name: name, directory: entry, contents: contents, relativePath: path))
            case .unsupported(let type):
                warnings.append(AssetWarning(
                    location: assetLocation(catalog: url, relativePath: path),
                    message: "\(type) aren't supported yet, so \"\(name)\" was skipped."
                ))
            case .otherPlatform, .group:
                break
            }
        }

        return LoadedCatalog(
            url: url,
            imageSets: imageSets,
            colorSets: colorSets,
            appIcons: appIcons,
            warnings: warnings
        )
    }

    private func decode<T: Decodable>(_ type: T.Type, at directory: URL, decoder: JSONDecoder) throws -> T {
        let contentsURL = directory.appendingPathComponent("Contents.json")
        guard FileManager.default.fileExists(atPath: contentsURL.path) else {
            throw XCAssetCompilerError.missingContentsJSON(path: directory.path)
        }
        do {
            let data = try Data(contentsOf: contentsURL)
            return try decoder.decode(T.self, from: data)
        } catch let error as XCAssetCompilerError {
            throw error
        } catch {
            throw XCAssetCompilerError.malformedContentsJSON(
                path: contentsURL.path,
                underlying: String(describing: error)
            )
        }
    }

    /// Calls `visit` with each asset folder under `root`, its kind, the
    /// namespace it's in, and its path in the catalog. Errors it throws come
    /// out as ``AssetError``s located at that folder.
    private func walk(
        _ root: URL,
        catalog: URL? = nil,
        namespace: String,
        relativePath: String,
        fileManager fm: FileManager,
        decoder: JSONDecoder,
        visit: (URL, FolderKind, String, String) throws -> Void
    ) throws {
        let catalog = catalog ?? root
        let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])
        for child in children {
            let values = try child.resourceValues(forKeys: [.isDirectoryKey])
            guard values.isDirectory == true else { continue }
            let path = relativePath + child.lastPathComponent
            func located<T>(_ body: () throws -> T) throws -> T {
                do {
                    return try body()
                } catch let error as XCAssetCompilerError {
                    throw AssetError(location: assetLocation(catalog: catalog, relativePath: path), error: error)
                }
            }

            let kind = FolderKind(extension: child.pathExtension, platform: platform)
            guard case .group = kind else {
                try located { try visit(child, kind, namespace, path) }
                continue
            }
            let hasContents = fm.fileExists(atPath: child.appendingPathComponent("Contents.json").path)
            let folder = try located {
                hasContents ? try decode(FolderContents.self, at: child, decoder: decoder) : nil
            }
            let providesNamespace = folder?.properties?.providesNamespace == true
            try walk(
                child,
                catalog: catalog,
                namespace: providesNamespace ? namespace + child.lastPathComponent + "/" : namespace,
                relativePath: path + "/",
                fileManager: fm,
                decoder: decoder,
                visit: visit
            )
        }
    }
}
