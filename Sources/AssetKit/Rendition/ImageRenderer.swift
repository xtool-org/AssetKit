import Foundation

/// Dispatches each source file in an asset to the matching source-format
/// handler (`PNGSource`, `VectorSource`, `JPEGSource`, `HEIFSource`). Owns filesystem I/O,
/// missing-file detection, and the imageset / appiconset iteration; the
/// handlers own per-format rendition construction.
enum ImageRenderer {
    static func renditions(
        for set: LoadedImageSet,
        platform: Platform = .iOS,
        svgRasterizer: any SVGRasterizer
    ) async throws -> [Rendition] {
        let properties = set.contents.properties
        let preservesVector = properties?.preservesVectorRepresentation == true
        var out: [Rendition] = []
        // Vector files depend on the variant's other files, so they come last.
        var vectors: [(variant: VectorSource.Variant, files: [VectorSource.File])] = []
        var otherScales: [VectorSource.Variant: Set<Scale>] = [:]
        for image in set.contents.images {
            guard let filename = image.filename, !filename.isEmpty else { continue }
            let src = set.directory.appendingPathComponent(filename)
            guard FileManager.default.fileExists(atPath: src.path) else {
                throw XCAssetCompilerError.missingReferencedFile(asset: set.name, filename: filename)
            }
            guard let format = SourceFormat.detect(filename: filename) else {
                throw XCAssetCompilerError.unsupportedAssetType(filename)
            }
            guard platform.supports(format) else { continue }
            let firstRendition = out.count
            let bytes = try Data(contentsOf: src)
            let appearance = Appearance.keyValue(image.appearances)
            let variant = VectorSource.Variant(
                idiom: image.idiom,
                watchSize: image.screenWidth.flatMap(WatchSize.init(screenWidth:)),
                appearance: appearance,
                gamut: image.displayGamut ?? .sRGB
            )
            // Unscaled images other than vectors are for 1x, like actool has
            // it. CoreUI doesn't find them at scale 0.
            let scale = image.scale ?? .x1
            func addVector(_ format: VectorFormat) {
                let file = VectorSource.File(format: format, data: bytes, filename: filename, scale: image.scale)
                if let index = vectors.firstIndex(where: { $0.variant == variant }) {
                    vectors[index].files.append(file)
                } else {
                    vectors.append((variant, [file]))
                }
            }
            switch format {
            case .svg, .pdf: break
            case .png, .jpeg, .heif: otherScales[variant, default: []].insert(scale)
            }
            switch format {
            case .png:
                let ctx = PNGSource.Context(
                    assetName: set.name,
                    idiom: image.idiom,
                    scale: scale,
                    appearance: appearance,
                    gamut: variant.gamut,
                    filename: filename,
                    kind: .image
                )
                out.append(contentsOf: try PNGSource.renditions(bytes: bytes, context: ctx))
            case .svg:
                addVector(.svg)
            case .pdf:
                addVector(.pdf)
            case .jpeg:
                let ctx = JPEGSource.Context(
                    assetName: set.name,
                    idiom: image.idiom,
                    scale: scale,
                    appearance: appearance,
                    filename: filename
                )
                out.append(contentsOf: try JPEGSource.renditions(bytes: bytes, context: ctx))
            case .heif:
                let ctx = HEIFSource.Context(
                    assetName: set.name,
                    idiom: image.idiom,
                    scale: scale,
                    appearance: appearance,
                    filename: filename
                )
                out.append(try HEIFSource.rendition(bytes: bytes, context: ctx))
            }
            for i in firstRendition..<out.count {
                out[i].watchSize = variant.watchSize
            }
        }
        for (variant, files) in vectors {
            out += try await VectorSource.renditions(
                asset: set.name,
                variant: variant,
                files: files,
                otherScales: otherScales[variant] ?? [],
                scales: platform.vectorScales,
                preserved: preservesVector,
                svgRasterizer: svgRasterizer
            )
        }

        var flags: RenditionFlags = preservesVector ? .preservesVector : []
        switch properties?.templateRenderingIntent {
        case "template": flags.insert(.template)
        case "original": break
        default: flags.insert(.automatic)
        }
        for i in out.indices where !out[i].isVectorFile {
            out[i].flags.formUnion(flags)
        }
        return out
    }

    static func appIconRenditions(for appIcon: LoadedAppIcon, files: [IconFile]) throws -> [Rendition] {
        var out: [Rendition] = []
        for file in files {
            let filename = file.sourceName
            let bytes = file.data
            let scale: Scale = {
                switch file.scale {
                case 1: return .x1
                case 2: return .x2
                case 3: return .x3
                default: return .x1
                }
            }()
            // We pass the source filename through as renditionName because
            // actool uses the filename (not the asset name) here.
            let ctx = PNGSource.Context(
                assetName: appIcon.name,
                idiom: file.idiom,
                scale: scale,
                appearance: 0,
                gamut: .sRGB,
                filename: filename,
                kind: .appIcon
            )
            var renditions = try PNGSource.renditions(bytes: bytes, context: ctx)
            for i in renditions.indices {
                if case .bitmap(var body) = renditions[i].body {
                    body.iconIndex = file.index
                    renditions[i].body = .bitmap(body)
                }
                renditions[i].watchSize = file.watchSize
            }
            out.append(contentsOf: renditions)
        }
        return out
    }

    /// The lists of the sizes an app icon has, one for each device it's for.
    /// Only macOS and watchOS icons get them so far. actool also writes them
    /// for iOS.
    static func appIconSizeRenditions(for appIcon: LoadedAppIcon, files: [IconFile]) -> [Rendition] {
        struct Device: Hashable {
            var idiom: Idiom
            var watchSize: WatchSize?
        }
        let devices = Dictionary(grouping: files) { Device(idiom: $0.idiom, watchSize: $0.watchSize) }
        return devices.sorted {
            ($0.key.idiom.rawValueByte, $0.key.watchSize?.subtype ?? 0)
                < ($1.key.idiom.rawValueByte, $1.key.watchSize?.subtype ?? 0)
        }.map { device, files in
            let sizes = Set(files.map { IconSize(points: UInt32($0.pointSize), index: $0.index) })
            return Rendition(
                name: appIcon.name,
                idiom: device.idiom,
                watchSize: device.watchSize,
                scale: .x1,
                appearance: 0,
                gamut: .sRGB,
                body: .iconSizes(sizes.sorted { $0.index < $1.index })
            )
        }
    }
}
