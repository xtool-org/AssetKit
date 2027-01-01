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
    /// The icon index, which tells sizes apart in rendition keys, and is how
    /// ``IconSize`` refers to them. See ``Swift/Array/numberedBySize()``.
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
    /// there are none, and a warning for each kind of entry that can't be used.
    ///
    /// Like with actool, the first entry for a slot is the one that counts,
    /// even if it can't be used.
    ///
    /// - Throws: ``XCAssetCompilerError/noApplicableAppIcon(_:)`` if there are
    ///   icons, but all of them are for other platforms. Like actool, macOS
    ///   then goes without one, as does a set that hasn't been filled in.
    ///   ``XCAssetCompilerError/appIconSourceSizeMismatch(asset:filename:expected:actual:)``
    ///   if the files that are left all have the wrong size, except on macOS.
    func applicable(to platform: Platform) throws -> (icon: LoadedAppIcon?, warnings: [String]) {
        struct Slot: Hashable {
            var idiom: Idiom
            var size: String
            var scale: Scale
            var subtype: String?
        }

        let filled = contents.images.filter { $0.filename?.isEmpty == false }
        // Dark and tinted variants (iOS 18) are not compiled yet; the default icon is used for every appearance.
        let entries = platform.appIcons(contents.images).filter { ($0.appearances ?? []).isEmpty }
        guard entries.contains(where: { $0.filename?.isEmpty == false }) else {
            guard filled.isEmpty || platform == .macOS else {
                throw XCAssetCompilerError.noApplicableAppIcon(name)
            }
            return (nil, [])
        }

        var slots: Set<Slot> = []
        var images: [AppIconContents.Image] = []
        var unassigned: [String] = []
        var mismatches: [XCAssetCompilerError] = []
        var warnings: [String] = []
        for image in entries {
            let filename = image.filename.flatMap { $0.isEmpty ? nil : $0 }
            let slot = Slot(
                idiom: image.idiom,
                size: image.size,
                scale: image.scale ?? .x1,
                subtype: image.idiom == .watch ? image.subtype : nil
            )
            guard platform.hasAppIconSlot(for: image), slots.insert(slot).inserted else {
                if let filename { unassigned.append(filename) }
                continue
            }
            guard let filename, let expected = image.pixelSize else { continue }
            if let (width, height) = PNGResizer.size(of: try data(of: filename)), (width, height) != (expected, expected) {
                mismatches.append(.appIconSourceSizeMismatch(
                    asset: name,
                    filename: filename,
                    expected: "\(expected)x\(expected)",
                    actual: "\(width)x\(height)"
                ))
                warnings.append(
                    "\(filename) is \(width)x\(height) but should be \(expected)x\(expected), so it was left out."
                )
                continue
            }
            images.append(image)
        }
        if !unassigned.isEmpty {
            let children = unassigned.count == 1 ? "an unassigned child" : "\(unassigned.count) unassigned children"
            warnings.append(
                "The app icon set \"\(name)\" has \(children): \(unassigned.joined(separator: ", "))."
            )
        }

        guard !images.isEmpty else {
            if platform != .macOS, let mismatch = mismatches.first { throw mismatch }
            return (nil, warnings)
        }
        var icon = self
        icon.contents.images = images
        return (icon, warnings)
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

/// Which files an app icon gets next to `Assets.car`, like actool's
/// `--standalone-icon-behavior`.
public enum StandaloneIconBehavior: String, Sendable, Hashable, CaseIterable {
    /// On macOS, an `.icns` with the smaller sizes. On iOS, a PNG of every
    /// size (actool only has the home screen ones).
    case `default`
    /// Every size. The same as ``default`` on iOS.
    case all
    /// None, and no mention of them in `Info.plist`.
    case none
}

enum AppIconPlistEmitter {
    /// - Parameter appIcon: The entries for `platform`, see
    ///   ``LoadedAppIcon/applicable(to:)``.
    static func emit(
        _ appIcon: LoadedAppIcon,
        platform: Platform,
        standaloneIcons: StandaloneIconBehavior = .default
    ) throws -> AppIconPlistResult {
        switch platform {
        case .iOS: try emitIOS(appIcon, standaloneIcons: standaloneIcons)
        case .macOS: try MacAppIcon.emit(appIcon, standaloneIcons: standaloneIcons)
        case .watchOS: try WatchAppIcon.emit(appIcon)
        }
    }

    private static func emitIOS(
        _ appIcon: LoadedAppIcon,
        standaloneIcons: StandaloneIconBehavior
    ) throws -> AppIconPlistResult {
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
                sourceName: entry.sourceName,
                data: entry.data
            ))
            guard standaloneIcons != .none else { continue }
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
        if entries.contains(where: { $0.idiom == .iphone }) {
            bundleIcons["CFBundlePrimaryIcon"] = primaryIcon(appIcon, files: iphoneFiles)
        }

        var additions: [String: any Sendable] = [
            "CFBundleIcons": bundleIcons,
            "CFBundleIconName": appIcon.name,
        ]

        if entries.contains(where: { $0.idiom == .ipad }) {
            additions["CFBundleIcons~ipad"] = [
                "CFBundleIconName": appIcon.name,
                "CFBundlePrimaryIcon": primaryIcon(appIcon, files: ipadFiles),
            ] as [String: any Sendable]
        }

        let fallback = Array(Set(iphoneFiles + ipadFiles)).sorted()
        if !fallback.isEmpty {
            additions["CFBundleIconFiles"] = fallback
        }

        return AppIconPlistResult(
            infoPlistAdditions: additions,
            iconName: appIcon.name,
            iconFiles: allFiles.numberedBySize(),
            looseFiles: looseFiles
        )
    }

    private static func primaryIcon(_ appIcon: LoadedAppIcon, files: [String]) -> [String: any Sendable] {
        var icon: [String: any Sendable] = ["CFBundleIconName": appIcon.name]
        if !files.isEmpty { icon["CFBundleIconFiles"] = files }
        return icon
    }

    private struct Entry {
        var idiom: Idiom
        var pointSize: Double
        var scale: Int
        var sourceName: String
        var data: Data
    }

    /// The icons to emit: one per `Contents.json` entry, and the sizes generated
    /// from a 1024x1024 master that don't have one. `universal` entries for a
    /// size are both an iPhone and an iPad icon.
    private static func iconEntries(for appIcon: LoadedAppIcon) throws -> [Entry] {
        var entries: [Entry] = []
        var generated: [Entry] = []
        for image in appIcon.contents.images {
            guard let filename = image.filename, let (points, _) = image.pointSize else { continue }
            let data = try appIcon.data(of: filename)

            if image.isSingleSizeMaster {
                generated = try expandMaster(data, filename: filename, appIcon: appIcon)
                continue
            }
            for idiom in image.idiom == .universal ? [.iphone, .ipad] : [image.idiom] {
                entries.append(Entry(
                    idiom: idiom,
                    pointSize: points,
                    scale: image.scale?.factor ?? 1,
                    sourceName: filename,
                    data: data
                ))
            }
        }
        return entries + generated.filter { icon in
            !entries.contains { ($0.idiom, $0.pointSize, $0.scale) == (icon.idiom, icon.pointSize, icon.scale) }
        }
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
