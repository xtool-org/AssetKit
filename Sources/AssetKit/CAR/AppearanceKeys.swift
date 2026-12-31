import Foundation

/// APPEARANCEKEYS tree: maps appearance name strings to UInt16 IDs that match
/// the `appearance` attribute values appearing in rendition keys.
///
/// CoreUI's runtime walks this tree by exact name-string match to resolve
/// the appearance slot in a rendition key. Every numeric ID that can appear
/// in a rendition key must have a row here, or the rendition lookup
/// silently fails (UIImage(named:) returns nil with no error).
enum AppearanceKeys {
    static let any: UInt16 = 0

    static let names: [UInt16: String] = [
        0: "UIAppearanceAny",
        1: "UIAppearanceDark",
        2: "UIAppearanceHighContrastAny",
        3: "UIAppearanceHighContrastDark",
        4: "UIAppearanceLight",
        5: "UIAppearanceHighContrastLight",
    ]

    // The array is indexed by the logical appearance from Appearance.keyValue.
    private static let macAppearances: [(id: UInt16, name: String)] = [
        (0, "NSAppearanceNameSystem"),
        (1, "NSAppearanceNameDarkAqua"),
        (3, "NSAppearanceNameAccessibilitySystem"),
        (6, "NSAppearanceNameAccessibilityDarkAqua"),
        (8, "NSAppearanceNameAqua"),
        (9, "NSAppearanceNameAccessibilityAqua"),
    ]

    static func macID(for appearance: UInt16) -> UInt16 {
        macAppearances[Int(appearance)].id
    }

    static func entries(used: Set<UInt16>, platform: AssetPlatform = .iOS) -> [BOMTree.Entry] {
        let names = platform == .macOS ? Dictionary(uniqueKeysWithValues: macAppearances) : Self.names
        return used.union([any]).sorted().compactMap { id in
            names[id].map { BOMTree.Entry(key: Data($0.utf8), value: encodeID(id)) }
        }
    }

    private static func encodeID(_ id: UInt16) -> Data {
        var w = ByteWriter()
        w.writeLE(id)
        return w.data
    }
}
