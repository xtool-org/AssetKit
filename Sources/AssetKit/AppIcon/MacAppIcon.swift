import Foundation

/// App icons on macOS: the renditions in `Assets.car`, and an `.icns` file
/// with the smaller sizes for what doesn't read them.
enum MacAppIcon {
    static func emit(_ appIcon: LoadedAppIcon) throws -> AppIconPlistResult {
        let files = try appIcon.contents.images.compactMap { image -> IconFile? in
            guard let (points, _) = image.pointSize, let filename = image.filename else { return nil }
            return IconFile(
                idiom: .universal, // not in the keys on macOS
                pointSize: points,
                scale: image.scale?.factor ?? 1,
                sourceName: filename,
                data: try appIcon.data(of: filename)
            )
        }
        return AppIconPlistResult(
            infoPlistAdditions: [
                "CFBundleIconFile": appIcon.name,
                "CFBundleIconName": appIcon.name,
            ],
            iconName: appIcon.name,
            iconFiles: files.numberedBySize(),
            looseFiles: [LooseFile(name: "\(appIcon.name).icns", data: try icns(files))]
        )
    }

    /// The sizes actool puts in the `.icns`, in its order.
    private static let icnsElements: [(type: String, points: Double, scale: Int)] = [
        ("ic13", 128, 2),
        ("ic11", 16, 2),
        ("ic04", 16, 1),
        ("ic07", 128, 1),
    ]

    /// Missing sizes are made from the smallest larger icon, or else from the
    /// largest one. (actool prefers ones with the same scale, even if it has
    /// to enlarge them.)
    private static func icns(_ files: [IconFile]) throws -> Data {
        let bySize = files.sorted { $0.pixels < $1.pixels }
        var decoded: [String: PNGResizer.Decoded] = [:]
        var elements: [ICNS.Element] = []
        for (type, points, scale) in icnsElements {
            let pixels = Int(points) * scale
            let file = files.first { $0.pointSize == points && $0.scale == scale }
                ?? bySize.first { $0.pixels >= pixels }
                ?? bySize.last
            guard let file else { continue }
            let source = try decoded[file.sourceName] ?? PNGResizer.decode(file.data)
            decoded[file.sourceName] = source

            let isExact = source.width == pixels && source.height == pixels
            if type == "ic04" {
                elements.append(.init(
                    type: type,
                    data: ICNS.argb(PNGResizer.pixels(of: source, width: pixels, height: pixels))
                ))
            } else {
                elements.append(.init(
                    type: type,
                    data: isExact ? file.data : try PNGResizer.resize(source, width: pixels, height: pixels)
                ))
            }
        }
        return ICNS.encode(elements)
    }
}

/// The `.icns` container: big-endian, with a type and a length before each element.
enum ICNS {
    struct Element {
        var type: String
        var data: Data
    }

    static func encode(_ elements: [Element]) -> Data {
        func header(_ type: String, length: Int) -> Data {
            Data(type.utf8) + withUnsafeBytes(of: UInt32(length + 8).bigEndian) { Data($0) }
        }
        let body = elements.reduce(into: Data()) { $0 += header($1.type, length: $1.data.count) + $1.data }
        return header("icns", length: body.count) + body
    }

    /// The format of `ic04`, which can't be a PNG: `ARGB`, then each channel
    /// run-length encoded on its own.
    static func argb(_ pixels: [PNGResizer.Pixel]) -> Data {
        var out = Data("ARGB".utf8)
        for channel in [\PNGResizer.Pixel.a, \.r, \.g, \.b] {
            out += runLengthEncoded(pixels.map { $0[keyPath: channel] })
        }
        return out
    }

    /// `0..<0x80` is followed by that many bytes plus one, and `0x80...0xFF`
    /// by one that repeats that many times minus `0x7D` (3 to 130).
    static func runLengthEncoded(_ bytes: [UInt8]) -> Data {
        var out = Data()
        var literal: [UInt8] = []
        func flush() {
            guard !literal.isEmpty else { return }
            out.append(UInt8(literal.count - 1))
            out.append(contentsOf: literal)
            literal.removeAll()
        }
        var index = 0
        while index < bytes.count {
            let run = bytes[index...].prefix(130).prefix { $0 == bytes[index] }.count
            if run >= 3 {
                flush()
                out.append(UInt8(run + 0x7D))
                out.append(bytes[index])
                index += run
            } else {
                literal.append(bytes[index])
                if literal.count == 0x80 { flush() }
                index += 1
            }
        }
        flush()
        return out
    }
}
