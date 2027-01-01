import Foundation

/// App icons on watchOS. The renditions in `Assets.car` are all there is to
/// them, without loose files.
enum WatchAppIcon {
    /// The size of the icon in Xcode's single-size format, which watchOS
    /// scales itself, and of the store icon.
    private static let masterSize = 1024.0

    /// The sizes of the other icons, and the watches they're for in
    /// Contents.json. Each one is only for one watch.
    private static let slots: [(points: Double, subtype: String?)] = [
        (24, "38mm"), (27.5, "42mm"), (33, "45mm"), // notification center
        (29, nil), // companion settings
        (40, "38mm"), (44, "40mm"), (46, "41mm"), (50, "44mm"), (51, "45mm"), (54, "49mm"), // home screen
        (86, "38mm"), (98, "42mm"), (108, "44mm"), (117, "45mm"), (129, "49mm"), // short look
    ]

    static func emit(_ appIcon: LoadedAppIcon) throws -> AppIconPlistResult {
        let files = try appIcon.contents.images.compactMap { image -> IconFile? in
            guard let (points, _) = image.pointSize, let filename = image.filename else { return nil }
            let isMaster = points == masterSize
            guard isMaster || slots.contains(where: { $0 == (points, image.subtype) }) else { return nil }
            return IconFile(
                // The single-size icon is keyed as one for the watch.
                idiom: image.idiom == .watchMarketing ? .watchMarketing : .watch,
                // The 40pt icon also stands in on watches without their own.
                watchSize: points == 40 ? nil : image.subtype.flatMap(WatchSize.init(rawValue:)),
                pointSize: points,
                scale: image.scale?.factor ?? 1,
                sourceName: filename,
                data: try appIcon.data(of: filename)
            )
        }
        return AppIconPlistResult(
            infoPlistAdditions: [
                "CFBundleIcons": [
                    "CFBundlePrimaryIcon": ["CFBundleIconName": appIcon.name] as [String: any Sendable],
                ] as [String: any Sendable],
            ],
            iconName: appIcon.name,
            iconFiles: files.numberedBySize(),
            looseFiles: []
        )
    }
}
