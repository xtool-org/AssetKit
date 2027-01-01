import ArgumentParser
import Foundation

/// actool's command line, limited to the flags SwiftBuild passes.
///
/// Flags that don't affect what AssetKit emits (device model thinning,
/// sticker packs, on-demand resources, ...) are accepted and ignored, so the
/// invocations SwiftBuild makes parse cleanly. They are hidden from `--help`.
struct ACToolOptions: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "actool",
        abstract: "Compiles asset catalogs into Assets.car (an actool replacement built on AssetKit)."
    )

    // MARK: Modes

    @Flag(help: "Print the actool version this tool emulates.")
    var version = false

    @Flag(help: "Print the asset tag combinations used by the input catalogs.")
    var printAssetTagCombinations = false

    // MARK: Compilation

    @Argument(help: "The .xcassets catalogs to compile.")
    var inputs: [String] = []

    @Option(help: ArgumentHelp("Directory to write Assets.car and loose app icon files to.", valueName: "directory"))
    var compile: String?

    @Option(help: "The format to report results in.")
    var outputFormat: ACToolOutputFormat = .xml1

    @Option(help: ArgumentHelp("Path to write the Info.plist additions to.", valueName: "path"))
    var outputPartialInfoPlist: String?

    @Option(help: ArgumentHelp("Path to write ld64-style dependency info to.", valueName: "path"))
    var exportDependencyInfo: String?

    @Option(help: ArgumentHelp("The .appiconset to compile as the app icon.", valueName: "name"))
    var appIcon: String?

    @Option(help: ArgumentHelp("The color set to record as NSAccentColorName.", valueName: "name"))
    var accentColor: String?

    @Option(help: ArgumentHelp("The color set to record as NSWidgetBackgroundColorName.", valueName: "name"))
    var widgetBackgroundColor: String?

    @Option(help: ArgumentHelp("Deployment target recorded in Assets.car.", valueName: "version"))
    var minimumDeploymentTarget: String?

    @Option(help: "The platform to compile for: iphoneos (the default), macosx, watchos, or a simulator.")
    var platform: String?

    /// `uikit` with `--platform macosx` is Mac Catalyst.
    @Option(help: .hidden) var uiFrameworkFamily: String?

    @Option(help: ArgumentHelp(
        "A device family to compile image and color sets for (iphone, ipad, mac or watch). Repeat for each family.",
        valueName: "device"
    ))
    var targetDevice: [String] = []

    /// The `--target-device` families AssetKit can thin for. Those of other
    /// platforms are ignored.
    var targetDevices: Set<TargetDevice> {
        Set(targetDevice.compactMap(TargetDevice.init(rawValue:)))
    }

    @Option(help: ArgumentHelp(
        "The app icon files to write next to Assets.car (default, all or none).",
        valueName: "behavior"
    ))
    var standaloneIconBehavior = StandaloneIconBehavior.default

    struct UnsupportedPlatform: Error, CustomStringConvertible {
        var description: String
    }

    func resolvedPlatform() throws(UnsupportedPlatform) -> Platform {
        guard let platform else { return .iOS }
        guard let resolved = Platform(sdkName: platform) else {
            throw UnsupportedPlatform(
                description: "Unsupported platform '\(platform)'. Only iOS, macOS and watchOS are supported."
            )
        }
        if resolved == .macOS, uiFrameworkFamily == "uikit" {
            throw UnsupportedPlatform(description: "Mac Catalyst isn't supported yet.")
        }
        return resolved
    }

    // MARK: Asset symbols

    @Option(help: .hidden) var bundleIdentifier: String?
    @Option(help: .hidden) var generateSwiftAssetSymbols: String?
    @Option(help: .hidden) var generateObjcAssetSymbols: String?
    @Option(help: .hidden) var generateAssetSymbolIndex: String?
    @Option(help: .hidden) var generateSwiftAssetSymbolExtensions: String?
    @Option(help: .hidden) var generateAssetSymbolFrameworkSupport: [String] = []
    @Option(help: .hidden) var generateAssetSymbolBackwardsDeploymentSupport: String?
    @Option(help: .hidden) var generateAssetSymbolWarnings: String?
    @Option(help: .hidden) var generateAssetSymbolErrors: String?

    // MARK: Accepted and ignored

    @Flag(help: .hidden) var notices = false
    @Flag(help: .hidden) var warnings = false
    @Flag(help: .hidden) var includeAllAppIcons = false
    @Flag(help: .hidden) var skipAppStoreDeployment = false
    @Flag(help: .hidden) var compressPngs = false
    @Flag(help: .hidden) var includeStickerContent = false

    @Option(help: .hidden) var alternateAppIcon: [String] = []
    @Option(help: .hidden) var includeLanguage: [String] = []
    @Option(help: .hidden) var launchImage: String?
    @Option(help: .hidden) var enableOnDemandResources: String?
    @Option(help: .hidden) var stickersIconRole: String?
    @Option(help: .hidden) var stickerPackIdentifierPrefix: String?
    @Option(help: .hidden) var stickerPackStringsFile: [String] = []
    @Option(help: .hidden) var enableIncrementalDistill: String?
    @Option(help: .hidden) var targetName: String?
    @Option(help: .hidden) var optimization: String?
    @Option(help: .hidden) var filterForThinningDeviceConfiguration: String?
    @Option(help: .hidden) var filterForDeviceModel: String?
    @Option(help: .hidden) var filterForDeviceOsVersion: String?
    @Option(help: .hidden) var includePartialInfoPlistLocalizations: String?
    @Option(help: .hidden) var developmentRegion: String?
    @Option(help: .hidden) var lightweightAssetRuntimeMode: String?
    @Option(help: .hidden) var assetPackOutputSpecifications: String?
    @Option(help: .hidden) var complication: String?
    @Option(help: .hidden) var flattenedAppIconPath: String?
    @Option(help: .hidden) var leaderboardIdentifierPrefix: String?
    @Option(help: .hidden) var leaderboardSetIdentifierPrefix: String?

    var generatesAssetSymbols: Bool {
        generateSwiftAssetSymbols != nil
            || generateObjcAssetSymbols != nil
            || generateAssetSymbolIndex != nil
    }
}

enum ACToolOutputFormat: String, ExpressibleByArgument, CaseIterable, Sendable {
    case humanReadableText = "human-readable-text"
    case xml1
    case binary1
}

extension StandaloneIconBehavior: ExpressibleByArgument {}
