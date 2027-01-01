import Foundation

struct Rendition: Sendable {
    enum Body: Sendable {
        case bitmap(BitmapBody)
        case color(ColorBody)
        case preservedSource(PreservedSourceBody)
        case multiSize(MultiSizeBody)
    }

    var name: String
    var idiom: Idiom
    var scale: Scale?
    var appearance: UInt16
    var gamut: Gamut?
    var flags: RenditionFlags = []
    var body: Body

    /// Whether this is an SVG or PDF itself, rather than an image made from one.
    var isVectorFile: Bool {
        guard case .preservedSource(let source) = body, case .vector = source.format else { return false }
        return true
    }
}

/// The CSI header's `renditionFlags`, as actool 27.3 sets them on images. App
/// icons and colors have none.
struct RenditionFlags: OptionSet, Sendable, Hashable {
    var rawValue: UInt32

    /// The rendition is a vector file, or was rasterised from one.
    static let vector = RenditionFlags(rawValue: 0x4)
    /// The set's `template-rendering-intent` is `template`.
    static let template = RenditionFlags(rawValue: 0x8)
    /// The set leaves the rendering intent to the system. An intent of
    /// `original` is neither this nor `template`.
    static let automatic = RenditionFlags(rawValue: 0x10)
    /// The set has `preserves-vector-representation`, even if this file isn't a vector.
    static let preservesVector = RenditionFlags(rawValue: 0x100)
}

struct BitmapBody: Sendable {
    /// Which CoreUI rendition category this bitmap belongs to. Determines the
    /// `(element, part)` pair we encode in the rendition key and FACETKEYS
    /// value -- actool picks different codes for appicons vs. generic images,
    /// and UIImage(named:) only finds renditions whose part matches the
    /// expected category for the lookup path.
    enum Kind: Sendable {
        /// `element=85, part=220`. Used by SpringBoard's icon-render pipeline.
        case appIcon
        /// `element=85, part=181`. Used by UIImage(named:) for generic image
        /// assets from an `.imageset`.
        case image
    }

    var width: UInt32
    var height: UInt32
    var pixelsBGRA: [UInt8]
    var colorSpaceID: UInt8
    var kind: Kind
    /// App icon sizes are told apart by the key's dimension2 slot (the "icon index"):
    /// 1...6 for 20, 29, 40, 60, 76 and 83.5 points, 8 for the 1024-point store icon.
    /// Matches an actool-built catalog; unused for other kinds.
    var iconIndex: UInt16 = 1
    /// The EXIF orientation UIKit applies when drawing (1 for upright). The
    /// pixels are stored as the source file has them.
    var orientation: UInt32 = 1
    /// The source filename (e.g. "icon@2x.png"). Stored in the CSI header's
    /// 128-char name field; actool uses the filename here, not the asset name.
    var renditionName: String
}

/// The "MultiSized Image" record actool writes next to an app icon's bitmaps:
/// the list of sizes and their icon indices for one idiom.
struct MultiSizeBody: Sendable {
    struct Size: Sendable, Hashable {
        var width: UInt32
        var height: UInt32
        var iconIndex: UInt16
    }

    var sizes: [Size]
}

struct ColorBody: Sendable {
    /// Components in the color space's order: (r, g, b, a) for RGB spaces,
    /// (white, alpha) for gray ones.
    var components: [Double]
    var colorSpaceID: UInt32
    /// System color name ("systemBlueColor"). The components then hold a
    /// fallback that CoreUI uses only if it cannot resolve the name.
    var systemName: String? = nil
}

enum VectorFormat: Sendable {
    case svg
    case pdf
}

/// Source file kept verbatim inside a DWAR envelope rather than rasterised
/// or re-encoded. Used for `.svg` (LZFSE-compressed XML inner payload), and
/// for `.pdf`, `.jpg` and `.heic` (stored as they are). The source-format
/// distinction is carried in the surrounding CSI header's `pixelFormat` and
/// in `Format` below.
struct PreservedSourceBody: Sendable {
    /// Source format plus the per-format data CoreUI needs alongside the
    /// raw bytes. JPEG carries decoded pixel dimensions (populated by
    /// `JPEGDimensions` and emitted into TVL types 1001 / 1003); vector files
    /// carry no size (the reference Assets.car leaves the dimension TVL
    /// entries out for them). Keeping
    /// these in the enum makes it unrepresentable to construct a JPEG body
    /// without dimensions.
    enum Format: Sendable {
        /// `preserved` is the set's `preserves-vector-representation`, which
        /// decides the part CoreUI finds the file under.
        case vector(VectorFormat, preserved: Bool)
        /// `width` and `height` are the stored size, before `orientation`
        /// (EXIF-style, 1 for upright) is applied.
        case jpeg(width: UInt32, height: UInt32, orientation: UInt32)
        /// As for JPEG, for the primary image.
        case heif(width: UInt32, height: UInt32, orientation: UInt32)
    }

    var format: Format
    /// The user-provided source bytes, unmodified. For SVG this is the raw
    /// XML; for JPG this is the entire JPEG file including JFIF / EXIF
    /// segments.
    var sourceData: Data
    /// The source filename (e.g. "Svg.svg", "Jpg@2x.jpg"). Stored in the
    /// CSI header's 128-char name field; actool uses the filename here, not
    /// the asset name.
    var renditionName: String
}
