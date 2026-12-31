import Foundation

enum Idiom: String, Codable, Sendable, Hashable {
    case universal
    case iphone
    case ipad
    case mac
    case tv
    case watch
    case car
    case marketing = "ios-marketing"

    var rawValueByte: UInt16 {
        switch self {
        case .universal: return 0
        case .iphone: return 1
        case .ipad: return 2
        case .tv: return 3
        case .car: return 4
        case .watch: return 5
        case .marketing: return 6
        case .mac: return 7
        }
    }

    /// The idioms actool compiles image and color entries for on iOS. It
    /// drops entries for any other idiom (`watch`, `vision`, ...) without
    /// a diagnostic.
    static let iOS: Set<Idiom> = [.universal, .iphone, .ipad]
}

extension CodingUserInfoKey {
    static let assetPlatform = CodingUserInfoKey(rawValue: "AssetKit.platform")!
}

private enum IdiomCodingKey: String, CodingKey {
    case idiom
}

extension KeyedDecodingContainer {
    /// Skip unrelated idioms before decoding platform-specific fields.
    func decodeAssetEntries<Entry: Decodable>(_ type: Entry.Type, forKey key: Key) throws -> [Entry] {
        var list = try nestedUnkeyedContainer(forKey: key)
        var entries: [Entry] = []
        while !list.isAtEnd {
            let entryDecoder = try list.superDecoder()
            let idiom = try entryDecoder.container(keyedBy: IdiomCodingKey.self)
                .decodeIfPresent(String.self, forKey: .idiom)
            // Without an idiom, let `Entry` report the error.
            if let idiom {
                guard let value = Idiom(rawValue: idiom) else { continue }
                let platform = entryDecoder.userInfo[.assetPlatform] as? AssetPlatform ?? .iOS
                let allowed: Set<Idiom> = platform == .macOS ? [.mac, .universal] : Idiom.iOS
                guard allowed.contains(value) else { continue }
            }
            entries.append(try Entry(from: entryDecoder))
        }
        return entries
    }
}

enum Scale: String, Codable, Sendable, Hashable, CaseIterable {
    case x1 = "1x"
    case x2 = "2x"
    case x3 = "3x"

    var factor: Int {
        switch self {
        case .x1: return 1
        case .x2: return 2
        case .x3: return 3
        }
    }

    var rawValueByte: UInt16 { UInt16(factor) }
}

enum Gamut: String, Codable, Sendable, Hashable {
    case sRGB
    case displayP3 = "display-P3"

    /// CoreUI's per-rendition colorSpaceID (stored in the CSI header). Values
    /// derived from actool's reference Assets.car (Xcode 26 / CoreUI 970):
    /// sRGB renditions carry colorSpaceID=1, display-P3 carries 2.
    var colorSpaceID: UInt8 {
        switch self {
        case .sRGB: return 1
        case .displayP3: return 2
        }
    }

    /// Token used in the rendition key's appearance-adjacent slot. Distinct
    /// from `colorSpaceID` because CoreUI's KEYFORMAT no longer encodes
    /// display-gamut as a top-level key (the slot is gone in v1), but this
    /// value is retained for any internal callers that still distinguish.
    var rawValueByte: UInt16 {
        switch self {
        case .sRGB: return 0
        case .displayP3: return 1
        }
    }
}

struct Appearance: Codable, Sendable, Hashable {
    var appearance: String
    var value: String

    static func keyValue(_ appearances: [Appearance]?) -> UInt16 {
        let appearances = appearances ?? []
        let luminosity = appearances.first { $0.appearance == "luminosity" }?.value
        let highContrast = appearances.contains { $0.appearance == "contrast" && $0.value == "high" }
        switch (luminosity, highContrast) {
        case ("dark", false): return 1
        case ("dark", true): return 3
        case ("light", false): return 4
        case ("light", true): return 5
        case (_, true): return 2
        case (_, false): return 0
        }
    }
}

struct CatalogContents: Codable, Sendable {
    struct Info: Codable, Sendable {
        var version: Int
        var author: String
    }
    var info: Info
}

struct FolderContents: Codable, Sendable {
    struct Properties: Codable, Sendable {
        var providesNamespace: Bool?

        enum CodingKeys: String, CodingKey {
            case providesNamespace = "provides-namespace"
        }
    }
    var properties: Properties?
}

struct ImageSetContents: Codable, Sendable {
    struct Image: Codable, Sendable {
        var idiom: Idiom
        var scale: Scale?
        var filename: String?
        var appearances: [Appearance]?
        var displayGamut: Gamut?

        enum CodingKeys: String, CodingKey {
            case idiom, scale, filename, appearances
            case displayGamut = "display-gamut"
        }
    }
    struct Properties: Codable, Sendable {
        var preservesVectorRepresentation: Bool?
        /// `template` or `original`. Anything else leaves it to the system.
        var templateRenderingIntent: String?

        enum CodingKeys: String, CodingKey {
            case preservesVectorRepresentation = "preserves-vector-representation"
            case templateRenderingIntent = "template-rendering-intent"
        }
    }
    var images: [Image]
    var info: CatalogContents.Info
    var properties: Properties?

    enum CodingKeys: String, CodingKey {
        case images, info, properties
    }
}

extension ImageSetContents {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        images = try c.decodeAssetEntries(Image.self, forKey: .images)
        info = try c.decode(CatalogContents.Info.self, forKey: .info)
        properties = try c.decodeIfPresent(Properties.self, forKey: .properties)
    }
}

struct AppIconContents: Codable, Sendable {
    struct Image: Codable, Sendable {
        /// Absent in the single-size format Xcode 14+ writes
        /// (`{"platform": "ios", "size": "1024x1024"}`); decoded as `.universal`.
        var idiom: Idiom
        var size: String
        var scale: Scale?
        var filename: String?
        var role: String?
        var subtype: String?
        var platform: String?
        /// Dark / tinted variants (iOS 18+). Absent for the default ("Any") icon.
        var appearances: [Appearance]?

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            idiom = try c.decodeIfPresent(Idiom.self, forKey: .idiom) ?? .universal
            size = try c.decode(String.self, forKey: .size)
            scale = try c.decodeIfPresent(Scale.self, forKey: .scale)
            filename = try c.decodeIfPresent(String.self, forKey: .filename)
            role = try c.decodeIfPresent(String.self, forKey: .role)
            subtype = try c.decodeIfPresent(String.self, forKey: .subtype)
            platform = try c.decodeIfPresent(String.self, forKey: .platform)
            appearances = try c.decodeIfPresent([Appearance].self, forKey: .appearances)
        }

        var pointSize: (Double, Double)? {
            let parts = size.split(separator: "x")
            guard parts.count == 2,
                  let w = Double(parts[0]),
                  let h = Double(parts[1]) else { return nil }
            return (w, h)
        }

        /// A single 1024x1024 master that actool expands into every size the
        /// target needs: universal idiom, no scale (or 1x), no appearance.
        var isSingleSizeMaster: Bool {
            idiom == .universal && (scale ?? .x1) == .x1 && pointSize.map { $0 == (1024, 1024) } == true
        }
    }
    var images: [Image]
    var info: CatalogContents.Info
}

struct ColorSetContents: Codable, Sendable {
    struct ColorEntry: Codable, Sendable {
        var idiom: Idiom
        var appearances: [Appearance]?
        var displayGamut: Gamut?
        /// Absent for an entry left at Xcode's default, like a new project's
        /// AccentColor (which then follows the system accent). actool compiles
        /// nothing for such an entry.
        var color: Color?

        enum CodingKeys: String, CodingKey {
            case idiom, appearances, color
            case displayGamut = "display-gamut"
        }
    }

    struct Color: Codable, Sendable {
        /// Absent when the entry references a system color instead.
        var colorSpace: String?
        var components: Components?
        /// A system color name such as "systemBlueColor" (Xcode: Content >
        /// System color).
        var reference: String?

        enum CodingKeys: String, CodingKey {
            case colorSpace = "color-space"
            case components, reference
        }

        static let colorSpaceIDs: [String: UInt32] = [
            "srgb": 1,
            "gray-gamma-22": 2,
            "display-p3": 3,
            "extended-srgb": 4,
            "extended-linear-srgb": 5,
            "extended-gray": 6,
        ]

        func colorSpaceID() throws -> UInt32 {
            guard let colorSpace, let id = Self.colorSpaceIDs[colorSpace] else {
                throw XCAssetCompilerError.unsupportedColorSpace(colorSpace ?? "missing")
            }
            return id
        }

        func values() throws -> [Double] {
            func parse(_ s: String?, _ name: String) throws -> Double {
                guard let s else { throw XCAssetCompilerError.invalidColorComponent("missing \(name)") }
                if s.hasPrefix("0x") || s.hasPrefix("0X") {
                    guard let n = UInt8(s.dropFirst(2), radix: 16) else {
                        throw XCAssetCompilerError.invalidColorComponent(s)
                    }
                    return Double(n) / 255
                }
                if s.contains(".") {
                    // actool reads decimal components as Float32 (0.2 is
                    // stored as 0x3FC99999A0000000); 0-255 and hex forms
                    // keep full precision.
                    guard let n = Float(s) else { throw XCAssetCompilerError.invalidColorComponent(s) }
                    return Double(n)
                }
                guard let n = Int(s) else { throw XCAssetCompilerError.invalidColorComponent(s) }
                return Double(n) / 255
            }
            guard let c = components else { throw XCAssetCompilerError.invalidColorComponent("missing components") }
            if ["gray-gamma-22", "extended-gray"].contains(colorSpace) {
                return [try parse(c.white, "white"), try parse(c.alpha, "alpha")]
            }
            return [try parse(c.red, "red"), try parse(c.green, "green"), try parse(c.blue, "blue"), try parse(c.alpha, "alpha")]
        }

        struct Components: Codable, Sendable {
            var red: String?
            var green: String?
            var blue: String?
            var white: String?
            var alpha: String?
        }
    }

    var colors: [ColorEntry]
    var info: CatalogContents.Info

    enum CodingKeys: String, CodingKey {
        case colors, info
    }
}

extension ColorSetContents {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        colors = try c.decodeAssetEntries(ColorEntry.self, forKey: .colors)
        info = try c.decode(CatalogContents.Info.self, forKey: .info)
    }
}
