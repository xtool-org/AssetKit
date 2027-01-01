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
    case watchMarketing = "watch-marketing"

    var rawValueByte: UInt16 {
        switch self {
        case .universal: return 0
        case .iphone: return 1
        case .ipad: return 2
        case .tv: return 3
        case .car: return 4
        case .watch: return 5
        case .marketing, .watchMarketing: return 6
        case .mac: return 7
        }
    }
}

extension CodingUserInfoKey {
    /// The ``Platform`` that a Contents.json is decoded for.
    static let platform = CodingUserInfoKey(rawValue: "AssetKit.platform")!
}

private enum IdiomCodingKey: String, CodingKey {
    case idiom
}

extension KeyedDecodingContainer {
    /// Decodes an array of per-idiom entries. Entries for idioms AssetKit
    /// doesn't know (like `vision`) are skipped, instead of failing the whole
    /// asset. So are ones that can't be decoded, unless their idiom is in the
    /// platform's `idioms`. ``Platform`` picks the ones to compile from the rest.
    func decodeEntries<Entry: Decodable>(
        _ type: Entry.Type,
        forKey key: Key,
        for idioms: KeyPath<Platform, Set<Idiom>>
    ) throws -> [Entry] {
        var list = try nestedUnkeyedContainer(forKey: key)
        var entries: [Entry] = []
        while !list.isAtEnd {
            let entryDecoder = try list.superDecoder()
            let idiom = try entryDecoder.container(keyedBy: IdiomCodingKey.self)
                .decodeIfPresent(String.self, forKey: .idiom)
            // Without an idiom, let `Entry` report the error.
            let knownIdiom = idiom.flatMap(Idiom.init(rawValue:))
            if idiom != nil, knownIdiom == nil { continue }
            do {
                entries.append(try Entry(from: entryDecoder))
            } catch {
                guard let platform = entryDecoder.userInfo[.platform] as? Platform,
                      let knownIdiom, !platform[keyPath: idioms].contains(knownIdiom) else { throw error }
            }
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

// Xcode writes an `info` with a version and an author to every Contents.json.
// Like in actool, it's fine to leave it out, so it isn't decoded.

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
        /// The watches a `watch` entry is for, like `<=145`. See ``WatchSize``.
        var screenWidth: String?
        /// Only iPhones have subtypes for images (like `retina4`).
        var subtype: String?

        enum CodingKeys: String, CodingKey {
            case idiom, scale, filename, appearances, subtype
            case displayGamut = "display-gamut"
            case screenWidth = "screen-width"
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
    var properties: Properties?

    enum CodingKeys: String, CodingKey {
        case images, properties
    }
}

extension ImageSetContents {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        images = try c.decodeEntries(Image.self, forKey: .images, for: \.idioms)
        properties = try c.decodeIfPresent(Properties.self, forKey: .properties)
    }
}

struct AppIconContents: Codable, Sendable {
    struct Image: Codable, Sendable {
        /// Absent in the single-size format some versions of Xcode write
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

        /// The number of pixels the file has to have in each direction.
        var pixelSize: Int? {
            pointSize.map { Int(($0.0 * Double(scale?.factor ?? 1)).rounded()) }
        }

        /// A single 1024x1024 master that actool expands into every size the
        /// target needs: universal idiom, no scale (or 1x), no appearance.
        var isSingleSizeMaster: Bool {
            idiom == .universal && (scale ?? .x1) == .x1 && pointSize.map { $0 == (1024, 1024) } == true
        }
    }
    var images: [Image]

    enum CodingKeys: String, CodingKey {
        case images
    }
}

extension AppIconContents {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        images = try c.decodeEntries(Image.self, forKey: .images, for: \.appIconIdioms)
    }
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
            func parse(_ component: Component?, _ name: String) throws -> Double {
                let s: String
                switch component {
                case nil: throw XCAssetCompilerError.invalidColorComponent("missing \(name)")
                case .number(let value): return Double(Float(value))
                case .string(let value): s = value
                }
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
            var red: Component?
            var green: Component?
            var blue: Component?
            var white: Component?
            var alpha: Component?
        }

        /// Xcode writes strings, but other tools also write numbers.
        enum Component: Codable, Sendable {
            /// A decimal, or an integer out of 255.
            case string(String)
            /// The value itself, even if it's an integer: `1` is 1, unlike `"1"`.
            case number(Double)

            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let number = try? container.decode(Double.self) {
                    self = .number(number)
                } else {
                    self = .string(try container.decode(String.self))
                }
            }

            func encode(to encoder: any Encoder) throws {
                var container = encoder.singleValueContainer()
                switch self {
                case .string(let value): try container.encode(value)
                case .number(let value): try container.encode(value)
                }
            }
        }
    }

    var colors: [ColorEntry]

    enum CodingKeys: String, CodingKey {
        case colors
    }
}

extension ColorSetContents {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        colors = try c.decodeEntries(ColorEntry.self, forKey: .colors, for: \.idioms)
    }
}
