import Foundation

/// APPEARANCEKEYS tree: maps appearance name strings to UInt16 IDs that match
/// the `appearance` attribute values appearing in rendition keys.
///
/// CoreUI's runtime walks this tree by exact name-string match to resolve
/// the appearance slot in a rendition key. Every numeric ID that can appear
/// in a rendition key must have a row here, or the rendition lookup
/// silently fails (UIImage(named:) returns nil with no error).
///
/// **Platform difference:** iOS uses `UIAppearanceAny` / `UIAppearanceDark`.
/// macOS uses `NSAppearanceNameSystem` / `NSAppearanceNameDarkAqua`, and
/// different IDs for some of them. Renditions have the iOS ones, which
/// `id(for:platform:)` converts. The reference `actool` output only emits the
/// rows for appearances actually used in the catalog (catalogs with no dark
/// variants omit the `UIAppearanceDark` row entirely); we mirror that
/// behaviour by passing the catalog's used-appearances set to `entries`.
enum AppearanceKeys {
    static let any: UInt16 = 0

    /// By ``Rendition/appearance``.
    private static let uiKitNames: [UInt16: String] = [
        0: "UIAppearanceAny",
        1: "UIAppearanceDark",
        2: "UIAppearanceHighContrastAny",
        3: "UIAppearanceHighContrastDark",
        4: "UIAppearanceLight",
        5: "UIAppearanceHighContrastLight",
    ]

    /// By ``Rendition/appearance``.
    private static let appKitAppearances: [UInt16: (id: UInt16, name: String)] = [
        0: (0, "NSAppearanceNameSystem"),
        1: (1, "NSAppearanceNameDarkAqua"),
        2: (3, "NSAppearanceNameAccessibilitySystem"),
        3: (6, "NSAppearanceNameAccessibilityDarkAqua"),
        4: (8, "NSAppearanceNameAqua"),
        5: (9, "NSAppearanceNameAccessibilityAqua"),
    ]

    /// The value that stands for a ``Rendition/appearance`` in the catalog.
    static func id(for appearance: UInt16, platform: Platform) -> UInt16 {
        switch platform {
        case .iOS, .watchOS: appearance
        case .macOS: appKitAppearances[appearance]?.id ?? appearance
        }
    }

    /// - Parameter used: The ``Rendition/appearance``s in the catalog.
    static func entries(used: Set<UInt16>, platform: Platform = .iOS) -> [BOMTree.Entry] {
        // `UIAppearanceAny` (id=0) is always present in the reference, even
        // when every rendition has an explicit appearance, because CoreUI
        // packs `appearance=0` as the default-variant marker in rendition
        // keys regardless of whether a dark variant exists.
        used.union([any]).sorted().compactMap { appearance in
            let name = platform == .macOS ? appKitAppearances[appearance]?.name : uiKitNames[appearance]
            return name.map {
                BOMTree.Entry(key: Data($0.utf8), value: encodeID(id(for: appearance, platform: platform)))
            }
        }
    }

    private static func encodeID(_ id: UInt16) -> Data {
        var w = ByteWriter()
        w.writeLE(id)
        return w.data
    }
}
