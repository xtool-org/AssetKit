import Foundation

/// kThemeRenditionAttribute IDs for CoreUI 970 (StorageVersion 17, Xcode 26).
///
/// Values determined by dumping the KEYFORMAT block of an actool-produced
/// Assets.car (`xcrun assetutil --info`). Older CoreUI versions used a
/// different numbering; do not rely on writeups that predate Xcode 14.
enum AttributeID: UInt32 {
    case element = 1
    case part = 2
    case size = 3
    case appearance = 7
    case dimension2 = 9
    case layer = 11
    case scale = 12
    case localization = 13
    case idiom = 15
    case subtype = 16
    case identifier = 17
    case displayGamut = 24
    case deploymentTarget = 25
}

/// Attribute order CoreUI 970 emits in `KEYFORMAT` (and which the rendition key
/// tuple positions mirror exactly). Order is significant: CoreUI binary-searches
/// rendition keys by raw byte comparison after packing them into this slot
/// layout.
let v1KeyFormat: [AttributeID] = [
    .appearance,
    .localization,
    .scale,
    .idiom,
    .subtype,
    .dimension2,
    .deploymentTarget,
    .displayGamut,
    .identifier,
    .element,
    .part,
]

/// ``v1KeyFormat`` for macOS, which has other attributes, in a different order.
/// `size` and `layer` are always 0, and there's no idiom.
let macOSKeyFormat: [AttributeID] = [
    .appearance,
    .localization,
    .element,
    .part,
    .size,
    .identifier,
    .dimension2,
    .layer,
    .scale,
    .displayGamut,
]

/// The catalog's KEYFORMAT: the platform's attributes without `dimension2`,
/// `deploymentTarget` and `displayGamut` when no rendition uses them, as
/// actool writes it (actool 27.3: a catalog of images and colors gets 8
/// attributes, one with app icons adds `dimension2`, one with HEIF images adds
/// `deploymentTarget`, one with display-P3 variants adds `displayGamut`).
func keyFormat(for keys: [RenditionKey], platform: Platform = .iOS) -> [AttributeID] {
    (platform == .macOS ? macOSKeyFormat : v1KeyFormat).filter { attribute in
        switch attribute {
        case .dimension2, .deploymentTarget, .displayGamut:
            return keys.contains { $0.value(for: attribute) != 0 }
        default:
            return true
        }
    }
}

/// `kfmt` block payload.
enum KeyFormatBlock {
    static let magic: UInt32 = 0x6B666D74 // 'kfmt' as LE multi-char constant

    static func data(attributes: [AttributeID] = v1KeyFormat) -> Data {
        var w = ByteWriter()
        w.writeLE(magic)
        w.writeLE(UInt32(0))                            // version
        w.writeLE(UInt32(attributes.count))             // maximumRenditionKeyTokenCount
        for attr in attributes {
            w.writeLE(attr.rawValue)
        }
        return w.data
    }
}
