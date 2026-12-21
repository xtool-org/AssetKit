import Foundation

/// JPEG source handler: preserved verbatim inside a DWAR envelope, handed
/// to CoreUI's JPEG decoder at draw time. CoreUI 970 still expects decoded
/// width/height and the EXIF orientation in the CSI TVL section, so we sniff
/// the SOF marker and the Exif segment without touching pixel data.
enum JPEGSource {
    struct Context {
        var assetName: String
        var idiom: Idiom
        var scale: Scale?
        var appearance: UInt16
        var filename: String
    }

    static func renditions(bytes: Data, context: Context) throws -> [Rendition] {
        let info = try Info.read(bytes)
        return [Rendition(
            name: context.assetName,
            idiom: context.idiom,
            scale: context.scale,
            appearance: context.appearance,
            gamut: nil,
            body: .preservedSource(PreservedSourceBody(
                format: .jpeg(width: info.width, height: info.height, orientation: info.orientation),
                sourceData: bytes,
                renditionName: context.filename
            ))
        )]
    }

    /// The stored size, before `orientation` is applied, and the EXIF
    /// orientation (1 when there's none).
    struct Info: Equatable {
        var width: UInt32
        var height: UInt32
        var orientation: UInt32

        static func read(_ data: Data) throws -> Info {
            let (width, height, orientation) = try Dimensions.read(data)
            return Info(width: width, height: height, orientation: orientation)
        }
    }

    /// Walks the segment chain to a Start-Of-Frame marker, picking up the
    /// EXIF orientation from an `APP1` Exif segment on the way (encoders put
    /// it first). Only inspects markers, never pixel data.
    ///
    /// JPEG markers covered: SOF0 (baseline), SOF1 (extended sequential),
    /// SOF2 (progressive). Other SOFn markers exist in the spec but are
    /// not produced by mainstream encoders; treating an unrecognised SOF
    /// as malformed catches genuinely odd input rather than silently
    /// emitting zero dimensions.
    private enum Dimensions {
        static func read(_ data: Data) throws -> (width: UInt32, height: UInt32, orientation: UInt32) {
            let bytes = [UInt8](data)
            guard bytes.count >= 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else {
                throw XCAssetCompilerError.malformedJPEG(reason: "missing SOI marker")
            }
            var i = 2
            var orientation: UInt32?
            while i < bytes.count {
                // Skip any fill bytes between segments (legal per spec).
                while i < bytes.count && bytes[i] != 0xFF { i += 1 }
                while i < bytes.count && bytes[i] == 0xFF { i += 1 }
                guard i < bytes.count else { break }
                let marker = bytes[i]
                i += 1
                // Standalone markers carry no length and no payload.
                if marker == 0xD8 || marker == 0xD9 || (marker >= 0xD0 && marker <= 0xD7) {
                    continue
                }
                guard i + 2 <= bytes.count else {
                    throw XCAssetCompilerError.malformedJPEG(reason: "truncated segment length")
                }
                let segLen = Int(bytes[i]) << 8 | Int(bytes[i + 1])
                guard segLen >= 2, i + segLen <= bytes.count else {
                    throw XCAssetCompilerError.malformedJPEG(reason: "segment overruns file")
                }
                if marker == 0xC0 || marker == 0xC1 || marker == 0xC2 {
                    // SOFn payload: precision u8, height u16 BE, width u16 BE, ...
                    guard segLen >= 7 else {
                        throw XCAssetCompilerError.malformedJPEG(reason: "SOF segment too short")
                    }
                    let h = UInt32(bytes[i + 3]) << 8 | UInt32(bytes[i + 4])
                    let w = UInt32(bytes[i + 5]) << 8 | UInt32(bytes[i + 6])
                    return (w, h, orientation ?? 1)
                }
                let exifHeader: [UInt8] = Array("Exif".utf8) + [0, 0]
                // There should only be one Exif segment; like ImageIO, use the first.
                if orientation == nil, marker == 0xE1, segLen >= 8, Array(bytes[(i + 2)..<(i + 8)]) == exifHeader {
                    orientation = EXIFOrientation.read(tiff: bytes[(i + 8)..<(i + segLen)])
                }
                i += segLen
            }
            throw XCAssetCompilerError.malformedJPEG(reason: "no SOF marker found")
        }
    }
}
