/// A device family to compile a catalog for, like actool's `--target-device`.
public enum TargetDevice: String, Sendable, Hashable, CaseIterable {
    case iphone
    case ipad
    case mac
    case watch

    var idiom: Idiom {
        switch self {
        case .iphone: .iphone
        case .ipad: .ipad
        case .mac: .mac
        case .watch: .watch
        }
    }
}

/// An image or color entry that device thinning can drop.
protocol ThinnableEntry {
    associatedtype Traits: Hashable
    var idiom: Idiom { get }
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
    /// every `universal` entry; the others keep only the `universal` entries
    /// that no entry of their own with the same traits replaces. With several
    /// devices, an entry is kept if any of them keeps it. With none, nothing
    /// is thinned.
    func thinned(for devices: Set<TargetDevice>) -> [Element] {
        guard !devices.isEmpty else { return self }
        let replaced = devices.map { device in
            device == .iphone ? [] : Set(lazy.filter { $0.idiom == device.idiom && $0.hasContent }.map(\.traits))
        }
        return filter { entry in
            entry.idiom == .universal
                ? replaced.contains { !$0.contains(entry.traits) }
                : devices.contains { $0.idiom == entry.idiom }
        }
    }
}

struct EntryTraits: Hashable {
    var scale: Scale?
    var appearance: UInt16
    var displayGamut: Gamut?
    var screenWidth: String?
}

extension ImageSetContents.Image: ThinnableEntry {
    var traits: EntryTraits {
        EntryTraits(
            scale: scale,
            appearance: Appearance.keyValue(appearances),
            displayGamut: displayGamut,
            screenWidth: screenWidth
        )
    }

    var hasContent: Bool { filename?.isEmpty == false }
}

extension ColorSetContents.ColorEntry: ThinnableEntry {
    var traits: EntryTraits {
        EntryTraits(scale: nil, appearance: Appearance.keyValue(appearances), displayGamut: displayGamut)
    }

    var hasContent: Bool { color != nil }
}
