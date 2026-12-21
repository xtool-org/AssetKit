import Foundation

struct LoadedCatalog: Sendable {
    var url: URL
    var imageSets: [LoadedImageSet]
    var colorSets: [LoadedColorSet]
    var appIcons: [LoadedAppIcon]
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

struct CatalogLoader: Sendable {
    init() {}

    /// - Throws: An ``AssetError`` for a problem with one asset, or an
    ///   ``XCAssetCompilerError`` for one with the catalog itself.
    func load(catalog url: URL) async throws -> LoadedCatalog {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            throw XCAssetCompilerError.notADirectory(path: url.path)
        }

        let decoder = JSONDecoder()

        var imageSets: [LoadedImageSet] = []
        var colorSets: [LoadedColorSet] = []
        var appIcons: [LoadedAppIcon] = []

        try walk(url, namespace: "", relativePath: "", fileManager: fm, decoder: decoder) { entry, namespace, path in
            let ext = entry.pathExtension
            let name = namespace + entry.deletingPathExtension().lastPathComponent
            switch ext {
            case "imageset":
                let contents = try decode(ImageSetContents.self, at: entry, decoder: decoder)
                imageSets.append(LoadedImageSet(name: name, directory: entry, contents: contents, relativePath: path))
            case "colorset":
                var contents = try decode(ColorSetContents.self, at: entry, decoder: decoder)
                // actool compiles nothing for an entry without a color, and
                // generates no symbol for a set that's left without entries.
                contents.colors.removeAll { $0.color == nil }
                guard !contents.colors.isEmpty else { return }
                colorSets.append(LoadedColorSet(name: name, directory: entry, contents: contents, relativePath: path))
            case "appiconset":
                guard namespace.isEmpty else { throw XCAssetCompilerError.appIconSetInNamespace(name) }
                let contents = try decode(AppIconContents.self, at: entry, decoder: decoder)
                appIcons.append(LoadedAppIcon(name: name, directory: entry, contents: contents, relativePath: path))
            default:
                if !ext.isEmpty {
                    throw XCAssetCompilerError.unsupportedAssetType("\(name).\(ext)")
                }
            }
        }

        return LoadedCatalog(
            url: url,
            imageSets: imageSets,
            colorSets: colorSets,
            appIcons: appIcons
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

    /// Calls `visit` with each asset folder under `root`, the namespace it's
    /// in, and its path in the catalog. Errors it throws come out as
    /// ``AssetError``s located at that folder.
    private func walk(
        _ root: URL,
        catalog: URL? = nil,
        namespace: String,
        relativePath: String,
        fileManager fm: FileManager,
        decoder: JSONDecoder,
        visit: (URL, String, String) throws -> Void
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

            if ["imageset", "colorset", "appiconset"].contains(child.pathExtension) {
                try located { try visit(child, namespace, path) }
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
