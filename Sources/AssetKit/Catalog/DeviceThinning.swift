/// A device family to compile a catalog for, like actool's `--target-device`.
public enum TargetDevice: String, Sendable, Hashable, CaseIterable {
    case iphone
    case ipad
}

/// An image or color entry that device thinning can drop.
protocol ThinnableEntry {
    associatedtype Traits: Hashable
    var idiom: Idiom { get set }
    /// The entry's traits other than its idiom, as written in Contents.json:
    /// actool doesn't treat an omitted `display-gamut` as `sRGB`, for example.
    var traits: Traits { get }
    /// Whether the entry has content. An image set's slots can be left empty.
    var hasContent: Bool { get }
}

extension Array where Element: ThinnableEntry {
    /// The entries actool keeps when compiling for `devices`.
    ///
    /// Each device keeps the entries for its own idiom. `iphone` also keeps
    /// every `universal` entry; `ipad` keeps only the `universal` entries no
    /// `ipad` entry with the same traits replaces. With several devices, an
    /// entry is kept if any of them keeps it. With none, nothing is thinned.
    func thinned(for devices: Set<TargetDevice>, platform: AssetPlatform = .iOS) -> [Element] {
        if platform == .macOS {
            // Mac-specific renditions replace matching universal slots. Both
            // are stored with the universal idiom in a macOS catalog.
            let overrides = Set(lazy.filter { $0.idiom == .mac && $0.hasContent }.map(\.traits))
            return compactMap { entry in
                if entry.idiom == .universal && overrides.contains(entry.traits) { return nil }
                var result = entry
                result.idiom = .universal
                return result
            }
        }
        guard !devices.isEmpty else { return self }
        let padTraits = Set(lazy.filter { $0.idiom == .ipad && $0.hasContent }.map(\.traits))
        return filter { entry in
            switch entry.idiom {
            case .iphone: devices.contains(.iphone)
            case .ipad: devices.contains(.ipad)
            case .universal: devices.contains(.iphone) || !padTraits.contains(entry.traits)
            default: false
            }
        }
    }
}

struct EntryTraits: Hashable {
    var scale: Scale?
    var appearance: UInt16
    var displayGamut: Gamut?
}

extension ImageSetContents.Image: ThinnableEntry {
    var traits: EntryTraits {
        EntryTraits(scale: scale, appearance: Appearance.keyValue(appearances), displayGamut: displayGamut)
    }

    var hasContent: Bool { filename?.isEmpty == false }
}

extension ColorSetContents.ColorEntry: ThinnableEntry {
    var traits: EntryTraits {
        EntryTraits(scale: nil, appearance: Appearance.keyValue(appearances), displayGamut: displayGamut)
    }

    var hasContent: Bool { color != nil }
}
