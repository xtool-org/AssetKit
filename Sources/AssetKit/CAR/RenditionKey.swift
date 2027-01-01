import Foundation

/// Rendition key with a value for every attribute of `v1KeyFormat`.
///
/// Encoded as a sequence of little-endian `UInt16` tokens, one per attribute,
/// in the order declared by the catalog's `KEYFORMAT` (see `keyFormat(for:)`).
/// The pair `(attributeID, attributeValue)` is implicit: the position in the
/// tuple selects which attribute the token belongs to. That is 16 to 22 bytes
/// (8 to 11 u16 tokens).
struct RenditionKey: Hashable, Sendable {
    var appearance: UInt16
    var localization: UInt16
    var scale: UInt16
    var idiom: UInt16
    var subtype: UInt16
    var dimension2: UInt16
    /// The oldest OS release a rendition is for, as a ``DeploymentTarget``.
    /// 0 for renditions any release can use.
    var deploymentTarget: UInt16
    var displayGamut: UInt16
    var identifier: UInt16
    var element: UInt16
    var part: UInt16

    /// CoreUI element IDs that v1 emits. Values dumped from reference
    /// `Assets.car` produced by actool (Xcode 26 / CoreUI 970).
    enum Element: UInt16 {
        /// Element used by `.image`, `.appIcon` and `.color` renditions. The
        /// category is differentiated by `Part` below.
        case bitmap = 85
    }

    /// Values of the deploymentTarget attribute, which `assetutil` shows as
    /// the year of the OS release (actool 27.3 writes 2 for "2017", the iOS 11
    /// generation, and 5 for "2019").
    enum DeploymentTarget: UInt16 {
        /// HEIF images, which CoreUI can't decode before iOS 11.
        case release2017 = 2
    }

    /// CoreUI part IDs that v1 emits.
    enum Part: UInt16 {
        /// Used by SpringBoard's icon-render pipeline (`.appiconset`).
        case appIcon = 220
        /// The list of sizes an app icon has. See ``IconSize``.
        case appIconSizes = 218
        /// Used by UIImage(named:) for generic `.imageset` assets.
        case image = 181
        /// The vector files (SVG or PDF) of a set with
        /// `preserves-vector-representation`. Without it they're under
        /// `image`, at scale 0. The bitmaps rasterised from them, which
        /// `UIImage(named:)` returns, are always under `image`.
        case vectorSource = 42
        case color = 217
    }

    /// - Parameter identifier: The asset's identifier in ``NameIdentifiers``.
    init(rendition: Rendition, identifier: UInt16, platform: Platform = .iOS) {
        self.appearance = AppearanceKeys.id(for: rendition.appearance, platform: platform)
        self.localization = 0
        self.scale = rendition.scale?.rawValueByte ?? 0
        self.idiom = rendition.idiom.rawValueByte
        self.subtype = rendition.watchSize?.subtype ?? 0
        self.deploymentTarget = 0
        self.displayGamut = rendition.gamut == .displayP3 ? 1 : 0
        self.identifier = identifier
        switch rendition.body {
        case .bitmap(let body):
            self.element = Element.bitmap.rawValue
            switch body.kind {
            case .appIcon:
                self.part = Part.appIcon.rawValue
                // Dimension2 is the appicon "Icon Index" slot: it tells the
                // sizes of one appiconset apart.
                self.dimension2 = body.iconIndex
            case .image:
                self.part = Part.image.rawValue
                // Generic image assets don't use Dimension2 at all.
                self.dimension2 = 0
            }
        case .color:
            self.element = Element.bitmap.rawValue
            self.part = Part.color.rawValue
            self.scale = 1
            self.dimension2 = 0
        case .iconSizes:
            self.element = Element.bitmap.rawValue
            self.part = Part.appIconSizes.rawValue
            self.scale = 1
            self.dimension2 = 0
        case .preservedSource(let body):
            self.element = Element.bitmap.rawValue
            self.dimension2 = 0
            switch body.format {
            case .vector(_, let preserved):
                self.part = (preserved ? Part.vectorSource : Part.image).rawValue
            case .jpeg:
                // JPEG sits in the generic-image lookup category — CoreUI
                // decodes the JPG body itself at runtime and returns the
                // resulting bitmap from UIImage(named:).
                self.part = Part.image.rawValue
            case .heif:
                // Like JPEG, but CoreUI can only decode HEIF from iOS 11.
                // Keys have no deployment target on macOS.
                self.part = Part.image.rawValue
                self.deploymentTarget = platform == .macOS ? 0 : DeploymentTarget.release2017.rawValue
            }
        }
    }

    init(
        appearance: UInt16 = 0,
        localization: UInt16 = 0,
        scale: UInt16 = 0,
        idiom: UInt16 = 0,
        subtype: UInt16 = 0,
        dimension2: UInt16 = 0,
        deploymentTarget: UInt16 = 0,
        displayGamut: UInt16 = 0,
        identifier: UInt16 = 0,
        element: UInt16 = 0,
        part: UInt16 = 0
    ) {
        self.appearance = appearance
        self.localization = localization
        self.scale = scale
        self.idiom = idiom
        self.subtype = subtype
        self.dimension2 = dimension2
        self.deploymentTarget = deploymentTarget
        self.displayGamut = displayGamut
        self.identifier = identifier
        self.element = element
        self.part = part
    }

    func value(for attribute: AttributeID) -> UInt16 {
        switch attribute {
        case .size, .layer: return 0
        case .appearance: return appearance
        case .localization: return localization
        case .scale: return scale
        case .idiom: return idiom
        case .subtype: return subtype
        case .dimension2: return dimension2
        case .deploymentTarget: return deploymentTarget
        case .displayGamut: return displayGamut
        case .identifier: return identifier
        case .element: return element
        case .part: return part
        }
    }

    /// Packs one token per attribute of `format`, the catalog's KEYFORMAT.
    func encode(format: [AttributeID] = v1KeyFormat) -> Data {
        var w = ByteWriter()
        for attribute in format {
            w.writeLE(value(for: attribute))
        }
        return w.data
    }

    /// Decodes a key packed in `v1KeyFormat` order.
    static func decode(_ data: Data) -> RenditionKey? {
        guard data.count == 22 else { return nil }
        func u16(_ offset: Int) -> UInt16 {
            let lo = UInt16(data[data.index(data.startIndex, offsetBy: offset)])
            let hi = UInt16(data[data.index(data.startIndex, offsetBy: offset + 1)])
            return lo | (hi << 8)
        }
        return RenditionKey(
            appearance: u16(0),
            localization: u16(2),
            scale: u16(4),
            idiom: u16(6),
            subtype: u16(8),
            dimension2: u16(10),
            deploymentTarget: u16(12),
            displayGamut: u16(14),
            identifier: u16(16),
            element: u16(18),
            part: u16(20)
        )
    }
}
