import Foundation

/// Traditional macOS app icon sets supply a PNG for each point size and scale.
enum MacAppIcon {
    // CoreUI groups 1x and 2x representations by logical size. ICNS instead
    // identifies each size/scale pair with its own four-character code.
    private static let slots = [
        (points: 16, types: ["icp4", "ic11"]),
        (points: 32, types: ["icp5", "ic12"]),
        (points: 128, types: ["ic07", "ic13"]),
        (points: 256, types: ["ic08", "ic14"]),
        (points: 512, types: ["ic09", "ic10"]),
    ]

    static func compile(_ icon: LoadedAppIcon) throws -> (AppIconBundle, [Rendition]) {
        var writer = ByteWriter()
        writer.writeFourCC("icns")
        writer.writeBE(UInt32(0))
        var seen: Set<String> = []
        var renditions: [Rendition] = []
        for image in icon.contents.images where image.idiom == .mac {
            guard let filename = image.filename, !filename.isEmpty else { continue }
            guard let (w, h) = image.pointSize, w == h,
                  let slot = slots.firstIndex(where: { Double($0.points) == w }),
                  let scale = image.scale, scale == .x1 || scale == .x2 else {
                throw XCAssetCompilerError.appIconSizeMissing(asset: icon.name, size: image.size)
            }
            let type = slots[slot].types[scale.factor - 1]
            guard seen.insert(type).inserted else {
                throw XCAssetCompilerError.malformedContentsJSON(
                    path: icon.relativePath, underlying: "Duplicate macOS icon for \(image.size) at \(scale.factor)x"
                )
            }
            guard SourceFormat.detect(filename: filename) == .png else {
                throw XCAssetCompilerError.unsupportedAppIconSource(asset: icon.name, filename: filename)
            }
            let url = icon.directory.appendingPathComponent(filename)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw XCAssetCompilerError.missingReferencedFile(asset: icon.name, filename: filename)
            }
            let bytes = try Data(contentsOf: url)
            let context = PNGSource.Context(
                assetName: icon.name, idiom: .universal, scale: scale, appearance: 0,
                gamut: .sRGB, filename: filename, kind: .appIcon
            )
            let pixels = UInt32(slots[slot].points * scale.factor)
            for var rendition in try PNGSource.renditions(bytes: bytes, context: context) {
                guard case .bitmap(var body) = rendition.body else { continue }
                guard body.width == pixels, body.height == pixels else {
                    throw XCAssetCompilerError.appIconSourceSizeMismatch(
                        asset: icon.name, filename: filename, expected: "\(pixels)x\(pixels)",
                        actual: "\(body.width)x\(body.height)"
                    )
                }
                body.iconIndex = UInt16(slot + 1)
                rendition.body = .bitmap(body)
                renditions.append(rendition)
            }
            writer.writeFourCC(type)
            writer.writeBE(UInt32(bytes.count + 8))
            writer.write(bytes)
        }
        guard !renditions.isEmpty else {
            throw XCAssetCompilerError.appIconSizeMissing(asset: icon.name, size: "macOS")
        }
        writer.patchBE(UInt32(writer.offset), at: 4)
        let bundle = AppIconBundle(
            primaryIconName: icon.name,
            infoPlistAdditions: ["CFBundleIconFile": icon.name, "CFBundleIconName": icon.name],
            looseFiles: [LooseFile(name: icon.name + ".icns", data: writer.data)]
        )
        return (bundle, renditions)
    }
}
