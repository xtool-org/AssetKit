import Foundation

/// HEIF source handler (`.heic`): preserved verbatim inside a DWAR envelope,
/// like JPEG, for CoreUI to decode at draw time.
///
/// actool 27.3 also stores a decoded bitmap for releases before iOS 11, which
/// can't decode HEIF. Every deployment target Xcode supports is newer, so we
/// only emit the HEIF rendition, keyed for iOS 11 and later as actool keys it.
enum HEIFSource {
    struct Context {
        var assetName: String
        var idiom: Idiom
        var scale: Scale?
        var appearance: UInt16
        var filename: String
    }

    static func rendition(bytes: Data, context: Context) throws -> Rendition {
        let info = try Info.read(bytes)
        return Rendition(
            name: context.assetName,
            idiom: context.idiom,
            scale: context.scale,
            appearance: context.appearance,
            gamut: nil,
            body: .preservedSource(PreservedSourceBody(
                format: .heif(width: info.width, height: info.height, orientation: info.orientation),
                sourceData: bytes,
                renditionName: context.filename
            ))
        )
    }

    /// The primary image's stored size and EXIF orientation, read from the
    /// container's boxes without decoding any image data.
    struct Info: Equatable {
        var width: UInt32
        var height: UInt32
        var orientation: UInt32

        static func read(_ data: Data) throws -> Info {
            let file = [UInt8](data)
            let top = try boxes(in: file, from: 0, to: file.count)
            guard top.contains(where: { $0.type == "ftyp" }) else { throw malformed("missing ftyp box") }
            guard let meta = top.first(where: { $0.type == "meta" }) else { throw malformed("missing meta box") }
            // meta is a FullBox: its children follow the version and flags.
            let children = try boxes(in: file, from: meta.start + 4, to: meta.end)
            guard let pitm = children.first(where: { $0.type == "pitm" }) else {
                throw malformed("missing pitm box")
            }
            let primary = try read(file, pitm.start + 4, file[pitm.start] == 0 ? 2 : 4, in: pitm)
            guard let iprp = children.first(where: { $0.type == "iprp" }) else {
                throw malformed("missing iprp box")
            }
            let properties = try boxes(in: file, from: iprp.start, to: iprp.end)
            guard let ipco = properties.first(where: { $0.type == "ipco" }) else {
                throw malformed("missing ipco box")
            }
            let items = try boxes(in: file, from: ipco.start, to: ipco.end)
            let associated = try associations(of: primary, in: file, properties: properties)
                .map { index in
                    guard index >= 1, index <= items.count else { throw malformed("bad property index \(index)") }
                    return items[index - 1]
                }

            guard let ispe = associated.first(where: { $0.type == "ispe" }) else {
                throw malformed("the primary image has no ispe box")
            }
            let width = try read(file, ispe.start + 4, 4, in: ispe)
            let height = try read(file, ispe.start + 8, 4, in: ispe)

            // Rotations and mirrors apply in association order.
            var transform = Transform.identity
            for property in associated {
                switch property.type {
                case "irot":
                    let quarterTurns = try read(file, property.start, 1, in: property) & 3
                    for _ in 0..<quarterTurns { transform = .rotateCounterclockwise * transform }
                case "imir":
                    let leftRight = try read(file, property.start, 1, in: property) & 1 == 1
                    transform = (leftRight ? .mirrorLeftRight : .mirrorTopBottom) * transform
                default:
                    break
                }
            }
            return Info(width: UInt32(width), height: UInt32(height), orientation: transform.exifOrientation)
        }

        /// The property indices `ipma` associates with `item`, in order.
        private static func associations(of item: Int, in file: [UInt8], properties: [Box]) throws -> [Int] {
            var indices: [Int] = []
            for ipma in properties where ipma.type == "ipma" {
                let version = file[ipma.start]
                let wideIndices = file[ipma.start + 3] & 1 == 1
                var offset = ipma.start + 4
                let entries = try read(file, offset, 4, in: ipma)
                offset += 4
                for _ in 0..<entries {
                    let idSize = version < 1 ? 2 : 4
                    let id = try read(file, offset, idSize, in: ipma)
                    let count = try read(file, offset + idSize, 1, in: ipma)
                    offset += idSize + 1
                    for _ in 0..<count {
                        // The top bit marks the property essential.
                        let value = try read(file, offset, wideIndices ? 2 : 1, in: ipma)
                        offset += wideIndices ? 2 : 1
                        if id == item { indices.append(value & (wideIndices ? 0x7FFF : 0x7F)) }
                    }
                }
            }
            return indices
        }

        private struct Box {
            var type: String
            /// Where the box's payload starts and ends.
            var start: Int
            var end: Int
        }

        private static func boxes(in file: [UInt8], from start: Int, to end: Int) throws -> [Box] {
            var out: [Box] = []
            var offset = start
            while offset < end {
                guard offset + 8 <= end else { throw malformed("truncated box header") }
                var size = readBE(file, offset, 4)
                let type = String(decoding: file[offset + 4..<offset + 8], as: UTF8.self)
                var header = 8
                if size == 1 {
                    guard offset + 16 <= end else { throw malformed("truncated box header") }
                    size = readBE(file, offset + 8, 8)
                    header = 16
                } else if size == 0 {
                    size = end - offset
                }
                guard size >= header, size <= end - offset else { throw malformed("\(type) box overruns its parent") }
                out.append(Box(type: type, start: offset + header, end: offset + size))
                offset += size
            }
            return out
        }

        private static func read(_ file: [UInt8], _ offset: Int, _ count: Int, in box: Box) throws -> Int {
            guard offset >= box.start, offset + count <= box.end else { throw malformed("\(box.type) box is too short") }
            return readBE(file, offset, count)
        }

        private static func readBE(_ file: [UInt8], _ offset: Int, _ count: Int) -> Int {
            file[offset..<offset + count].reduce(0) { $0 << 8 | Int($1) }
        }

        private static func malformed(_ reason: String) -> XCAssetCompilerError {
            .malformedHEIF(reason: reason)
        }
    }

    /// A rotation or mirror as a matrix acting on (x, y) with y pointing down.
    private struct Transform: Equatable {
        var a: Int, b: Int, c: Int, d: Int

        static let identity = Transform(a: 1, b: 0, c: 0, d: 1)
        static let rotateCounterclockwise = Transform(a: 0, b: 1, c: -1, d: 0)
        static let mirrorLeftRight = Transform(a: -1, b: 0, c: 0, d: 1)
        static let mirrorTopBottom = Transform(a: 1, b: 0, c: 0, d: -1)

        static func * (lhs: Transform, rhs: Transform) -> Transform {
            Transform(
                a: lhs.a * rhs.a + lhs.b * rhs.c, b: lhs.a * rhs.b + lhs.b * rhs.d,
                c: lhs.c * rhs.a + lhs.d * rhs.c, d: lhs.c * rhs.b + lhs.d * rhs.d
            )
        }

        /// EXIF orientations 1...8, in order.
        private static let exif: [Transform] = [
            .identity,
            .mirrorLeftRight,
            Transform(a: -1, b: 0, c: 0, d: -1),
            .mirrorTopBottom,
            Transform(a: 0, b: 1, c: 1, d: 0),
            Transform(a: 0, b: -1, c: 1, d: 0),
            Transform(a: 0, b: -1, c: -1, d: 0),
            .rotateCounterclockwise,
        ]

        var exifOrientation: UInt32 {
            // Every product of rotations and mirrors is one of the eight.
            UInt32(Self.exif.firstIndex(of: self)! + 1)
        }
    }
}
