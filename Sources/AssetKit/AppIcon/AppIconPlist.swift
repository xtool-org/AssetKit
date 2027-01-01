import Foundation

struct AppIconPlistResult: Sendable {
    var infoPlistAdditions: [String: any Sendable]
    var iconName: String
    var iconFiles: [IconFile]
    /// The files to put in the bundle next to `Assets.car`.
    var looseFiles: [LooseFile]
}

struct IconFile: Sendable, Hashable {
    var idiom: Idiom
    /// The watches this is for, or `nil` for any.
    var watchSize: WatchSize?
    var pointSize: Double
    var scale: Int
    /// The icon index, which tells sizes apart in rendition keys. On iOS, it's
    /// 1...6 for 20, 29, 40, 60, 76 and 83.5 points, and 8 for the 1024-point
    /// store icon. On other platforms the sizes are numbered from 1, see
    /// ``Swift/Array/numberedBySize()``.
    var index: UInt16 = 1
    /// Name of the file the pixels came from, or the name actool would give a generated one.
    var sourceName: String
    var data: Data

    var pixels: Int { Int((pointSize * Double(scale)).rounded()) }
}

extension [IconFile] {
    /// Sets each icon's index to the rank of its size.
    func numberedBySize() -> [IconFile] {
        let sizes = Set(map(\.pointSize)).sorted()
        return map { file in
            var file = file
            file.index = UInt16((sizes.firstIndex(of: file.pointSize) ?? 0) + 1)
            return file
        }
    }
}

extension LoadedAppIcon {
    /// The icon with only the entries to compile for `platform`, or `nil` if
    /// there are none.
    ///
    /// - Throws: ``XCAssetCompilerError/noApplicableAppIcon(_:)`` if there are
    ///   icons, but all of them are for other platforms. Like actool, macOS
    ///   then goes without one, as does a set that hasn't been filled in.
    func applicable(to platform: Platform) throws -> LoadedAppIcon? {
        let filled = contents.images.filter { $0.filename?.isEmpty == false }
        var icon = self
        // Dark and tinted variants (iOS 18) are not compiled yet; the default icon is used for every appearance.
        icon.contents.images = platform.appIcons(filled).filter { ($0.appearances ?? []).isEmpty }
        if icon.contents.images.isEmpty {
            guard filled.isEmpty || platform == .macOS else {
                throw XCAssetCompilerError.noApplicableAppIcon(name)
            }
            return nil
        }
        return icon
    }

    func data(of filename: String) throws -> Data {
        let url = directory.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCAssetCompilerError.missingReferencedFile(asset: name, filename: filename)
        }
        guard SourceFormat.detect(filename: filename) == .png else {
            throw XCAssetCompilerError.unsupportedAppIconSource(asset: name, filename: filename)
        }
        return try Data(contentsOf: url)
    }
}

enum AppIconPlistEmitter {
    /// - Parameter appIcon: The entries for `platform`, see
    ///   ``LoadedAppIcon/applicable(to:)``.
    static func emit(_ appIcon: LoadedAppIcon, platform: Platform) throws -> AppIconPlistResult {
        switch platform {
        case .iOS: try emitIOS(appIcon)
        case .macOS: try MacAppIcon.emit(appIcon)
        case .watchOS: try WatchAppIcon.emit(appIcon)
        }
    }

    private static func emitIOS(_ appIcon: LoadedAppIcon) throws -> AppIconPlistResult {
        var iphoneFiles: [String] = []
        var ipadFiles: [String] = []
        var allFiles: [IconFile] = []
        var looseFiles: [LooseFile] = []

        let entries = try iconEntries(for: appIcon)
        for entry in entries {
            let bundleName = "\(appIcon.name)\(formatSize(entry.pointSize))x\(formatSize(entry.pointSize))"
            allFiles.append(IconFile(
                idiom: entry.idiom,
                pointSize: entry.pointSize,
                scale: entry.scale,
                index: iconIndex(idiom: entry.idiom, pointSize: entry.pointSize),
                sourceName: entry.sourceName,
                data: entry.data
            ))
            let looseName = "\(bundleName)\(entry.scale == 1 ? "" : "@\(entry.scale)x").png"
            // iPhone and iPad entries can share a name (and, when generated, pixels).
            if !looseFiles.contains(where: { $0.name == looseName }) {
                looseFiles.append(LooseFile(name: looseName, data: entry.data))
            }
            switch entry.idiom {
            case .iphone:
                if !iphoneFiles.contains(bundleName) { iphoneFiles.append(bundleName) }
            case .ipad:
                if !ipadFiles.contains(bundleName) { ipadFiles.append(bundleName) }
            default:
                break
            }
        }

        var bundleIcons: [String: any Sendable] = [
            "CFBundleIconName": appIcon.name,
        ]
        if !iphoneFiles.isEmpty {
            bundleIcons["CFBundlePrimaryIcon"] = [
                "CFBundleIconName": appIcon.name,
                "CFBundleIconFiles": iphoneFiles,
            ] as [String: any Sendable]
        }

        var additions: [String: any Sendable] = [
            "CFBundleIcons": bundleIcons,
            "CFBundleIconName": appIcon.name,
        ]

        if !ipadFiles.isEmpty {
            additions["CFBundleIcons~ipad"] = [
                "CFBundleIconName": appIcon.name,
                "CFBundlePrimaryIcon": [
                    "CFBundleIconName": appIcon.name,
                    "CFBundleIconFiles": ipadFiles,
                ] as [String: any Sendable],
            ] as [String: any Sendable]
        }

        let fallback = Array(Set(iphoneFiles + ipadFiles)).sorted()
        if !fallback.isEmpty {
            additions["CFBundleIconFiles"] = fallback
        }

        return AppIconPlistResult(
            infoPlistAdditions: additions,
            iconName: appIcon.name,
            iconFiles: allFiles,
            looseFiles: looseFiles
        )
    }

    /// See ``IconFile/index``.
    private static func iconIndex(idiom: Idiom, pointSize: Double) -> UInt16 {
        if idiom == .marketing { return 8 }
        switch pointSize {
        case 20: return 1
        case 29: return 2
        case 40: return 3
        case 60: return 4
        case 76: return 5
        case 83.5: return 6
        default: return 1
        }
    }

    private struct Entry {
        var idiom: Idiom
        var pointSize: Double
        var scale: Int
        var sourceName: String
        var data: Data
    }

    /// The icons to emit: one per `Contents.json` entry, or, for the single-size
    /// format, the sizes generated from the 1024x1024 master.
    private static func iconEntries(for appIcon: LoadedAppIcon) throws -> [Entry] {
        var entries: [Entry] = []
        for image in appIcon.contents.images {
            guard let filename = image.filename else { continue }
            let data = try appIcon.data(of: filename)

            if image.isSingleSizeMaster {
                entries.append(contentsOf: try expandMaster(data, filename: filename, appIcon: appIcon))
                continue
            }
            guard let (w, _) = image.pointSize, let scale = image.scale?.factor else {
                throw XCAssetCompilerError.appIconSizeMissing(asset: appIcon.name, size: image.size)
            }
            entries.append(Entry(idiom: image.idiom, pointSize: w, scale: scale, sourceName: filename, data: data))
        }
        return entries
    }

    /// Point sizes and scales actool generates from a single-size master for iOS.
    private static let generatedSizes: [(idiom: Idiom, points: Double, scale: Int)] = [
        (.iphone, 20, 2), (.iphone, 20, 3),
        (.iphone, 29, 2), (.iphone, 29, 3),
        (.iphone, 40, 2), (.iphone, 40, 3),
        (.iphone, 60, 2), (.iphone, 60, 3),
        (.ipad, 20, 1), (.ipad, 20, 2),
        (.ipad, 29, 1), (.ipad, 29, 2),
        (.ipad, 40, 1), (.ipad, 40, 2),
        (.ipad, 76, 1), (.ipad, 76, 2),
        (.ipad, 83.5, 2),
    ]

    private static func expandMaster(_ data: Data, filename: String, appIcon: LoadedAppIcon) throws -> [Entry] {
        let master = try PNGResizer.decode(data)
        guard master.width == 1024, master.height == 1024 else {
            throw XCAssetCompilerError.appIconSourceSizeMismatch(
                asset: appIcon.name,
                filename: filename,
                expected: "1024x1024",
                actual: "\(master.width)x\(master.height)"
            )
        }
        var resized: [Int: Data] = [:]
        var out: [Entry] = []
        for size in generatedSizes {
            let pixels = Int((size.points * Double(size.scale)).rounded())
            if resized[pixels] == nil {
                resized[pixels] = try PNGResizer.resize(master, width: pixels, height: pixels)
            }
            let suffix = size.scale == 1 ? "" : "@\(size.scale)x"
            let name = "\(formatSize(size.points))x\(formatSize(size.points))"
            out.append(Entry(
                idiom: size.idiom,
                pointSize: size.points,
                scale: size.scale,
                sourceName: "\(appIcon.name)-\(name)\(suffix).png",
                data: resized[pixels]!
            ))
        }
        // The store icon is the master itself.
        out.append(Entry(idiom: .marketing, pointSize: 1024, scale: 1, sourceName: filename, data: data))
        return out
    }

    private static func formatSize(_ n: Double) -> String {
        let rounded = n.rounded()
        if abs(n - rounded) < 0.001 {
            return String(format: "%.0f", n)
        }
        return String(format: "%g", n)
    }
}
