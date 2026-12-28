import Foundation

/// Where actool reports a diagnostic about one asset: the catalog, then the
/// asset's path inside it, like `/path/Assets.xcassets:./Icons/Star.imageset`.
func assetLocation(catalog: URL, relativePath: String) -> String {
    "\(catalog.path):./\(relativePath)"
}

/// An error in one asset of a catalog.
public struct AssetError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The catalog and the asset's path inside it, like
    /// `/path/Assets.xcassets:./Icons/Star.imageset`.
    public var location: String
    public var error: XCAssetCompilerError

    public init(location: String, error: XCAssetCompilerError) {
        self.location = location
        self.error = error
    }

    public var description: String { error.description }
}

/// A warning about one asset of a catalog that was still compiled.
public struct AssetWarning: Sendable, Hashable, CustomStringConvertible {
    /// The catalog and the asset's path inside it, as in ``AssetError``.
    public var location: String
    public var message: String

    public init(location: String, message: String) {
        self.location = location
        self.message = message
    }

    public var description: String { "\(location): \(message)" }
}

public enum XCAssetCompilerError: Error, Sendable, Equatable {
    case missingContentsJSON(path: String)
    case malformedContentsJSON(path: String, underlying: String)
    case missingReferencedFile(asset: String, filename: String)
    case scaleFileMissing(asset: String, scale: String)
    case invalidColorComponent(String)
    case unsupportedColorSpace(String)
    case unsupportedGamut(String)
    case multipleAppIconSets([String])
    case appIconNotFound(String)
    case appIconSetInNamespace(String)
    case appIconSizeMissing(asset: String, size: String)
    case appIconSourceSizeMismatch(asset: String, filename: String, expected: String, actual: String)
    case unsupportedAppIconPlatform(asset: String, platform: String)
    case notADirectory(path: String)
    case tooManyAssets(count: Int)
    case unsupportedAssetType(String)
    case malformedJPEG(reason: String)
    case malformedHEIF(reason: String)
    case unsupportedAppIconSource(asset: String, filename: String)
    case svgDimensionsMissing(asset: String, filename: String)
    case svgRasterizationFailed(asset: String, filename: String, underlying: String)
    case pdfRasterizationFailed(asset: String, filename: String, underlying: String)
}

extension XCAssetCompilerError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .missingContentsJSON(let path):
            return "Asset is missing Contents.json: \(path)"
        case .malformedContentsJSON(let path, let underlying):
            return "Could not parse \(path): \(underlying)"
        case .missingReferencedFile(let asset, let filename):
            return "Asset '\(asset)' references missing file '\(filename)'"
        case .scaleFileMissing(let asset, let scale):
            return "Asset '\(asset)' declares scale \(scale) but no file is present for it"
        case .invalidColorComponent(let s):
            return "Invalid color component: '\(s)'"
        case .unsupportedColorSpace(let s):
            return "Unsupported color-space: '\(s)'"
        case .unsupportedGamut(let g):
            return "Unsupported display-gamut: '\(g)' (expected sRGB or display-P3)"
        case .appIconSetInNamespace(let name):
            return "The app icon set '\(name)' must be a top level object in the asset catalog"
        case .multipleAppIconSets(let names):
            return "Catalog has more than one .appiconset: \(names.joined(separator: ", "))"
        case .appIconNotFound(let name):
            return "None of the input catalogs contained a matching app icon set named \"\(name)\"."
        case .appIconSizeMissing(let asset, let size):
            return "AppIcon '\(asset)' declares size \(size) but no source file matched"
        case .appIconSourceSizeMismatch(let asset, let filename, let expected, let actual):
            return "AppIcon '\(asset)' source file '\(filename)' is \(actual) but its entry declares \(expected)"
        case .unsupportedAppIconPlatform(let asset, let platform):
            return "AppIcon '\(asset)' targets platform '\(platform)'; only ios is supported"
        case .notADirectory(let path):
            return "Expected an .xcassets directory at \(path)"
        case .tooManyAssets(let count):
            return "Found \(count) assets, more than the 65535 an Assets.car can hold"
        case .unsupportedAssetType(let name):
            return "Unsupported asset type: \(name)"
        case .malformedJPEG(let reason):
            return "Malformed JPEG: \(reason)"
        case .malformedHEIF(let reason):
            return "Malformed HEIF: \(reason)"
        case .unsupportedAppIconSource(let asset, let filename):
            return "AppIcon '\(asset)' source file '\(filename)' is not a PNG; only .png is supported for app icons"
        case .svgDimensionsMissing(let asset, let filename):
            return "SVG asset '\(asset)' file '\(filename)' has no usable width/height or viewBox; cannot determine intrinsic size"
        case .svgRasterizationFailed(let asset, let filename, let underlying):
            return "Failed to rasterise SVG asset '\(asset)' file '\(filename)': \(underlying)"
        case .pdfRasterizationFailed(let asset, let filename, let underlying):
            return "Failed to rasterise PDF asset '\(asset)' file '\(filename)': \(underlying)"
        }
    }
}
