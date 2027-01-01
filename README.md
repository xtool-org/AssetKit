# AssetKit

A clean-room Swift implementation of Apple's `actool` that compiles `.xcassets` catalogs into the `Assets.car` file format.

Targets CoreUI 970 (Xcode 26 / iOS 16+). See [docs/coreui-970-format.md](docs/coreui-970-format.md) for the format reference.

## Usage

```swift
.package(url: "https://github.com/xtool-org/AssetKit", .upToNextMinor(from: ...)),
```

### actool replacement

`ACTool` accepts actool's command line (the subset SwiftBuild uses) and
produces the same outputs: `Assets.car`, the loose app icon PNGs or `.icns`, the partial
Info.plist, dependency info, and results on stdout in the requested
`--output-format`.

```swift
do {
    let tool = try ACTool(arguments: ["--compile", "out", "--app-icon", "AppIcon", /* ... */ "Assets.xcassets"])
    let stdout = try await tool.run(workingDirectory: cwd)
} catch {
    // error.output is what actool would print, error.exitCode its exit status
}
```

The `xactool` executable wraps it:

```sh
swift run xactool --compile out --platform iphoneos --minimum-deployment-target 17.0 \
    --app-icon AppIcon --output-partial-info-plist out/partial.plist Assets.xcassets
```

### Direct API

```swift
import AssetKit

let compiler = XCAssetCompiler(platform: .iOS, deploymentTarget: "16.0")
let result = try await compiler.compile(catalog: catalogURL)

try result.carData.write(to: outputURL.appendingPathComponent("Assets.car"))

if let bundle = result.appIconBundle {
    // Merge bundle.infoPlistAdditions into the app's Info.plist
    // Write each bundle.looseFiles entry next to Assets.car: PNGs on iOS,
    // or an .icns on macOS
}
```

## What it supports

- `.imageset`
  - PNG sources (1x/2x/3x scales, sRGB and display-P3, dark/light appearances)
  - SVG and PDF sources, rasterised at 1x/2x/3x (which is what `UIImage(named:)` reads) next to the vector file itself. `preserves-vector-representation` is supported. Rasterisation uses bundled copies of [resvg](https://github.com/linebender/resvg) and [hayro](https://github.com/LaurenzV/hayro); for SVGs it can be replaced with another `SVGRasterizer`. PDFs have to embed their fonts.
  - JPG sources stored as preserved raw renditions (JPEG bytes passed through; original compression preserved)
  - `template-rendering-intent`, for all of the above
- `.colorset` (sRGB and display-P3, hex or float components, dark/light appearances)
- `.appiconset` (per-idiom and per-size, with the loose PNGs that iOS apps have next to `Assets.car`, or the `.icns` file that macOS apps have, as `--standalone-icon-behavior` says). PNG sources only. As with actool, files that don't have the size their entry says, and entries for a size there isn't, are left out with a warning.
  - Single-size icons (Xcode 14+: one 1024x1024 `universal` / `platform: ios` entry): the iPhone, iPad and Settings/Spotlight/notification sizes are generated from the master by area-averaged downscaling, and the master is kept as the store icon. The master must be exactly 1024x1024. For watchOS (`platform: watchos`) the master is compiled as is, since watchOS scales it itself. Dark and tinted (iOS 18) entries are skipped: the default icon is used for every appearance.
- Asset symbol generation (`GeneratedAssetSymbols.swift`, `.h` and `-Index.plist`, through `ACTool`'s `--generate-swift-asset-symbols`, `--generate-objc-asset-symbols` and `--generate-asset-symbol-index`), so `Image(.logo)` and `UIColor(resource: .brand)` work as they do with Xcode. The output matches actool's: the same naming rules and UIKit/AppKit/SwiftUI conveniences, the backwards-deployment shims for deployment targets below iOS 17, macOS 14 and watchOS 10, and the `#warning`s for asset names that don't make usable symbols.

### Platforms

The platform is `XCAssetCompiler`'s `platform`, or actool's `--platform`. As with actool, it decides which entries are used:

| | iOS | macOS | watchOS |
|---|---|---|---|
| Idioms, besides `universal` | `iphone`, `ipad` | `mac` | `watch`, including ones with a `screen-width` |
| Scales | 1x, 2x, 3x | 1x, 2x | 2x, and 1x for `universal` |
| Vector images rasterised at | 1x, 2x, 3x | 1x, 2x | 2x |
| Appearances | all | all | default only |
| HEIF images | yes | yes | no (skipped with a warning) |

Mac Catalyst (`--platform macosx --ui-framework-family uikit`) has a format of its own, which isn't supported yet.

## What it deliberately doesn't support

- Multi-rendition fanout — actool emits multiple compression variants per asset (`deepmap-lzfse`, `deepmap2`, `palette-img`); this writer emits one rendition per `(idiom, scale, appearance)` tuple per source format. Sufficient for iOS 16+.
- Data sets, sticker sets, AR reference objects
- tvOS, visionOS and Mac Catalyst
- Mac `.iconset`s and watchOS complication sets, which are skipped with a warning

These can be added; the format mechanisms in `Sources/AssetKit/CAR/` are general enough.

## Compression

Bitmap renditions are compressed with LZFSE on every platform via a vendored
copy of Apple's reference encoder (`Sources/CLZFSE/`, BSD 3-Clause). CAR
output is byte-deterministic across Linux and macOS.

## Tests

```sh
swift test
```

The test suite includes a macOS-only gate (`AssetutilParseTests`) that compiles a fixture catalog and verifies Apple's own `xcrun assetutil --info` parses the bytes and reports the expected rendition fields. This is the durable verification for CoreUI format compatibility and gates merges via CI.

## License

MIT. See [LICENSE](LICENSE).
