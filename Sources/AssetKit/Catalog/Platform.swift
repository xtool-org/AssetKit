/// A platform to compile catalogs for. The entries used, and parts of the
/// `Assets.car` format, depend on it. See docs/coreui-970-format.md, "Platforms".
public enum Platform: String, Sendable, Hashable, CaseIterable {
    case iOS
    case macOS
    case watchOS

    /// - Parameter sdkName: An SDK's name, as in actool's `--platform`.
    init?(sdkName: String) {
        switch sdkName {
        case "iphoneos", "iphonesimulator": self = .iOS
        case "macosx": self = .macOS
        case "watchos", "watchsimulator": self = .watchOS
        default: return nil
        }
    }

    /// The name in EXTENDED_METADATA.
    var metadataName: String {
        switch self {
        case .iOS: "ios"
        case .macOS: "macosx"
        case .watchOS: "watch"
        }
    }

    /// The deployment target to assume without a `--minimum-deployment-target`.
    var defaultDeploymentTarget: String {
        switch self {
        case .iOS: "15.0"
        case .macOS: "12.0"
        case .watchOS: "8.0"
        }
    }

    /// The device idioms that image and color entries can have, besides
    /// `universal`. actool skips entries for other ones without a diagnostic.
    var devices: Set<TargetDevice> {
        switch self {
        case .iOS: [.iphone, .ipad]
        case .macOS: [.mac]
        case .watchOS: [.watch]
        }
    }

    /// The idioms that image and color entries for this platform can have.
    var idioms: Set<Idiom> {
        Set(devices.map(\.idiom)).union([.universal])
    }

    /// The idioms that app icons for this platform can have.
    var appIconIdioms: Set<Idiom> {
        switch self {
        case .iOS: [.universal, .iphone, .ipad, .marketing, .car]
        case .macOS: [.universal, .mac]
        case .watchOS: [.universal, .watch, .watchMarketing]
        }
    }

    /// The devices to thin for when `requested` are asked for. A platform
    /// with a single one is always thinned for it, as actool does.
    func devices(requested: Set<TargetDevice>) -> Set<TargetDevice> {
        devices.count == 1 ? devices : devices.intersection(requested)
    }

    /// The scales that images can have.
    var scales: [Scale] {
        switch self {
        case .iOS: [.x1, .x2, .x3]
        case .macOS, .watchOS: [.x1, .x2]
        }
    }

    /// The scales that vector images are rasterized at.
    var vectorScales: [Scale] {
        switch self {
        case .iOS: [.x1, .x2, .x3]
        case .macOS: [.x1, .x2]
        case .watchOS: [.x2]
        }
    }

    /// Whether images in `format` are compiled. actool leaves out HEIF ones on
    /// watchOS, without a diagnostic.
    func supports(_ format: SourceFormat) -> Bool {
        self != .watchOS || format != .heif
    }

    func supports(_ image: ImageSetContents.Image) -> Bool {
        image.filename.flatMap(SourceFormat.detect(filename:)).map(supports) ?? true
    }

    /// The first major release with `ColorResource` and `ImageResource`.
    var firstReleaseWithAssetSymbols: Int {
        switch self {
        case .iOS: 17
        case .macOS: 14
        case .watchOS: 10
        }
    }

    /// The `platform` of the app icon entries without a device idiom.
    fileprivate var appIconPlatform: String? {
        switch self {
        case .iOS: "ios"
        case .macOS: nil
        case .watchOS: "watchos"
        }
    }
}

extension Platform {
    /// The entries of an image set for this platform. Entries that none of the
    /// `requested` devices use are left out, see ``Swift/Array/thinned(for:)``.
    func images(
        _ images: [ImageSetContents.Image],
        for requested: Set<TargetDevice>
    ) -> [ImageSetContents.Image] {
        let entries = images.filter { image in
            guard supports(image.idiom), supports(image.appearances) else { return false }
            guard self == .iOS || image.subtype == nil else { return false }
            if let scale = image.scale {
                // Watches are all 2x, but universal entries can be 1x.
                guard image.idiom == .watch ? scale == .x2 : scales.contains(scale) else { return false }
            }
            if let width = image.screenWidth {
                guard image.idiom == .watch, WatchSize(screenWidth: width) != nil else { return false }
            }
            return true
        }
        return entries.thinned(for: devices(requested: requested)).map { image in
            var image = image
            image.idiom = storedIdiom(image.idiom)
            return image
        }
    }

    /// The entries of a color set for this platform, like ``images(_:for:)``.
    func colors(
        _ colors: [ColorSetContents.ColorEntry],
        for requested: Set<TargetDevice>
    ) -> [ColorSetContents.ColorEntry] {
        colors.filter { supports($0.idiom) && supports($0.appearances) }
            .thinned(for: devices(requested: requested))
            .map { color in
                var color = color
                color.idiom = storedIdiom(color.idiom)
                return color
            }
    }

    /// The entries of an app icon set for this platform.
    func appIcons(_ images: [AppIconContents.Image]) -> [AppIconContents.Image] {
        images.filter { image in
            guard image.idiom == .universal else { return appIconIdioms.contains(image.idiom) }
            guard let appIconPlatform else { return false }
            // Older versions of Xcode leave the platform out for iOS.
            return (image.platform ?? "ios") == appIconPlatform
        }
    }

    /// Whether there are icons of an entry's size, scale and idiom. actool
    /// leaves the others out, as "unassigned children".
    func hasAppIconSlot(for image: AppIconContents.Image) -> Bool {
        guard let (points, height) = image.pointSize, points == height else { return false }
        if points == 1024 {
            return [.universal, .marketing, .watch, .watchMarketing].contains(image.idiom)
                && (image.scale ?? .x1) == .x1
        }
        return switch (image.idiom, points) {
        // In the format with a single set of icons for iPhone and iPad.
        case (.universal, _): self == .iOS
        case (.iphone, 29): image.scale != nil
        case (.iphone, 20), (.iphone, 40), (.iphone, 60), (.car, 60): image.scale == .x2 || image.scale == .x3
        case (.ipad, 83.5): image.scale == .x2
        case (.iphone, 57),
             (.ipad, 20), (.ipad, 29), (.ipad, 40), (.ipad, 50), (.ipad, 72), (.ipad, 76),
             (.mac, 16), (.mac, 32), (.mac, 128), (.mac, 256), (.mac, 512):
            image.scale == .x1 || image.scale == .x2
        case (.watch, _): image.scale == .x2 && WatchAppIcon.hasSlot(points: points, subtype: image.subtype)
        default: false
        }
    }

    private func supports(_ idiom: Idiom) -> Bool {
        idioms.contains(idiom)
    }

    /// watchOS has no appearances, and actool skips the entries for them.
    private func supports(_ appearances: [Appearance]?) -> Bool {
        self != .watchOS || (appearances ?? []).isEmpty
    }

    /// Rendition keys have no idiom on macOS. `mac` entries replace the
    /// `universal` ones, and combine with those that are left.
    private func storedIdiom(_ idiom: Idiom) -> Idiom {
        self == .macOS ? .universal : idiom
    }
}

/// The case size of a watch, which images and app icons can be specific to.
enum WatchSize: String, CaseIterable {
    case mm38 = "38mm"
    case mm40 = "40mm"
    case mm41 = "41mm"
    case mm42 = "42mm"
    case mm44 = "44mm"
    case mm45 = "45mm"
    case mm49 = "49mm"

    /// - Parameter screenWidth: An image entry's `screen-width`.
    init?(screenWidth: String) {
        switch screenWidth {
        case "<=145": self = .mm38
        case ">145": self = .mm42
        case ">161": self = .mm40
        case ">183": self = .mm44
        case ">=177": self = .mm41
        case ">=198": self = .mm45
        case ">=205": self = .mm49
        default: return nil
        }
    }

    /// The value of a rendition key's `subtype`.
    var subtype: UInt16 {
        switch self {
        case .mm38: 320
        case .mm40: 340
        case .mm41: 430
        case .mm42: 384
        case .mm44: 390
        case .mm45: 484
        case .mm49: 502
        }
    }

    /// The bit that stands for ``subtype`` in a BITMAPKEYS descriptor, which
    /// is too large to be one itself.
    var bitmapKeysBit: UInt32 {
        switch self {
        case .mm38: 8
        case .mm40: 13
        case .mm41: 23
        case .mm42: 9
        case .mm44: 14
        case .mm45: 24
        case .mm49: 28
        }
    }
}
