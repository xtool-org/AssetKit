# CoreUI 970 `.car` format reference

This document describes the CoreUI `Assets.car` (Compiled Asset Resource) binary format as emitted by `actool` in Xcode 26 (CoreUI 970, `StorageVersion = 17`, targeting iOS 16+).

It is not a replacement for reading `Sources/AssetKit/`; it is a companion that explains *why* the bytes are the way they are, with particular attention to six places where the public reverse-engineering writeups (Timac 2018, DBG.RE 2026) describe an older format and would have given wrong values if followed literally. This writer was developed against a freshly dumped `actool` reference rather than from those writeups; the divergences below cost real iteration cycles to discover.

## Container

A `.car` is a BOM ("Bill of Materials") container whose payload blocks carry CoreUI-specific data. The BOM format itself is documented elsewhere (libbom, Timac 2018); the relevant points are:

- Header at offset 0, all big-endian: `BOMStore` magic, version, block count, plus offsets to the block index and vars tables.
- Block payloads packed sequentially after the header.
- Block index table: `count u32` then `(addr u32, len u32)` pairs. Block 0 is reserved/null.
- Variables table: `count u32` then per-entry `{ blockID u32, nameLen u8, name[nameLen] }`. CoreUI looks up payloads by name.

The CoreUI-named variables this writer emits, in the canonical order `actool` produces:

| Variable | Type | Purpose |
|---|---|---|
| `CARHEADER` | block | 436-byte fixed-size header with version, storage version, schema version, etc. |
| `RENDITIONS` | tree | Packed-key tuple → CSI rendition bytes. |
| `FACETKEYS` | tree | Asset name → attribute pairs. |
| `APPEARANCEKEYS` | tree | Appearance name string → numeric ID. |
| `KEYFORMAT` | block | Declares the attribute-tuple layout used by RENDITIONS keys. |
| `EXTENDED_METADATA` | block | 1028-byte block; platform / deployment target / authoring tool. |
| `BITMAPKEYS` | tree | Per-asset bitmap descriptors; required for `UIImage(named:)` lookup of generic image assets. |

iOS's `UIImage(named:)` and SpringBoard's icon-render pipeline both walk the vars table in this order and reject catalogs whose ordering doesn't match the reference shape. Order is load-bearing.

## Seven places the public writeups are wrong for CoreUI 970

These are listed by detection mode — §§1–3 and §7 are caught by Apple's own `assetutil --info`; §§4–6 silently produce a catalog that parses cleanly but fails at runtime on a real iOS device. The runtime-only ones were the costly ones to discover, because there's no easy local signal. §7 is also notionally easy to detect, but it only fires on macOS 26.4+ — the older `/usr/bin/assetutil` silently tolerated the wrong shape.

### 1. AttributeID enum values are not stable across CoreUI versions

DBG.RE 2026 lists `appearance=6`, `scale=11`, `identifier=15`. CoreUI 970 emits `appearance=7`, `scale=12`, `identifier=17`. The full v1 schema this writer uses:

```
.element       = 1
.part          = 2
.appearance    = 7
.dimension2    = 9
.scale         = 12
.localization  = 13
.idiom         = 15
.subtype       = 16
.identifier    = 17
.displayGamut  = 24
```

KEYFORMAT lists them in the order appearance, localization, scale, idiom, subtype, dimension2, displayGamut, identifier, element, part, but only the attributes the catalog uses: actool 27.3 leaves out `dimension2` unless the catalog has app icons and `displayGamut` unless it has display-P3 variants, so a catalog of images and colors gets eight. Rendition keys and BITMAPKEYS descriptors follow the catalog's KEYFORMAT.

Implementation: [Sources/AssetKit/CAR/KeyFormat.swift](../Sources/AssetKit/CAR/KeyFormat.swift).

If you target a different Xcode version, re-derive these by dumping a fresh `assetutil --info` reference catalog. CoreUI itself binary-searches rendition keys by raw byte comparison, so a single wrong attribute number desyncs the entire lookup.

### 2. Magic-word byte order is inconsistent per block

CoreUI mixes endianness for its magic words. The following are little-endian multi-char constants (bytes appear reversed on disk):

- `CTAR` → on disk: `R`, `A`, `T`, `C`
- `CTSI` → on disk: `I`, `S`, `T`, `C`
- `kfmt` → on disk: `t`, `m`, `f`, `k`
- `COLR`, stored as `R`, `L`, `O`, `C` on disk

These are written in character order (no reversal):

- `MLEC`, `KCBC`, `META`

There's no obvious pattern in the source code for which is which; it must be matched against actool's output per block. Mixing this up produces files that look superficially correct in a hex viewer but fail at runtime.

### 3. A 104-byte TVL section is required between the CSI header and the bitmap body

For raw-bitmap renditions, CoreUI 970 expects a TVL (type-length-value) metadata block of exactly 104 bytes between the 184-byte CSI header and the MLEC-framed bitmap payload. Five entries:

| Type | Length | Value |
|---|---|---|
| 1001 | 20 | bitmap descriptor: `(1, 0, 0, width, height)` |
| 1003 | 28 | destination rect: `(1, 0, 0, 0, 0, width, height)` |
| 1004 | 8 | slice/scale pair: `(0, 1.0f)` |
| 1006 | 4 | `1` — likely bitmap-count or has-mipmap-stages flag |
| 1007 | 4 | bytes per row, aligned up to 16 |

Without this section, CoreUI parses the rendition key but cannot materialise the bitmap. `assetutil --info` reports `AssetType: Unknown` and omits `PixelWidth`, `PixelHeight`, `Encoding`, and `Compression`.

Implementation: [Sources/AssetKit/CAR/CSIWriter.swift](../Sources/AssetKit/CAR/CSIWriter.swift).

### 4. iOS uses `UIAppearanceAny` / `UIAppearanceDark` in APPEARANCEKEYS — not the macOS names

The APPEARANCEKEYS tree maps appearance name strings to the numeric IDs that appear in the `appearance` slot of rendition keys. CoreUI walks this tree by exact string match.

- iOS and watchOS: `UIAppearanceAny` (0), `UIAppearanceDark` (1)
- macOS: `NSAppearanceNameSystem` (0), `NSAppearanceNameDarkAqua` (1)

For iOS, actool 27.1 also writes `UIAppearanceHighContrastAny` (2), `UIAppearanceHighContrastDark` (3), `UIAppearanceLight` (4) and `UIAppearanceHighContrastLight` (5) for high-contrast and light variants, each only when a rendition uses it.

Registering only the macOS names produces a catalog where `UIImage(named:)` returns nil at runtime for every asset, even though `assetutil --info` parses cleanly. SpringBoard's appicon path doesn't depend on APPEARANCEKEYS (it falls back to loose PNGs we emit alongside `Assets.car`, see §"SpringBoard fallback" below), which masks the bug for icon-only catalogs.

On macOS, the others are `NSAppearanceNameAccessibilitySystem` (3), `NSAppearanceNameAccessibilityDarkAqua` (6), `NSAppearanceNameAqua` (8, for light variants) and `NSAppearanceNameAccessibilityAqua` (9). The IDs in rendition keys follow. There, actool leaves out APPEARANCEKEYS altogether when a catalog only has default appearances.

The `UIAppearanceAny` row (id=0) is always emitted on iOS, because every rendition key packs `appearance=0` as the default-variant marker — even in catalogs with no explicit appearance entries. The `UIAppearanceDark` row (id=1) is emitted only when at least one rendition in the catalog declares the dark variant (matches actool's reference: dark-free catalogs omit the row entirely). Each appearance ID is encoded as a single `u16 LE`.

Implementation: [Sources/AssetKit/CAR/AppearanceKeys.swift](../Sources/AssetKit/CAR/AppearanceKeys.swift).

### 5. `actool` allocates value blocks before key blocks in BOM trees

For BOM trees with separate key/value blocks (most trees other than BITMAPKEYS), the convention is to allocate the value block *before* its corresponding key block — so the value block has the lower block ID.

`UIImage(named:)` returns nil if this ordering is reversed. The catalog still parses with `assetutil` because the file structure is valid; iOS's runtime walks the leaf assuming value-first IDs.

Implementation: [Sources/AssetKit/BOM/BOMTree.swift](../Sources/AssetKit/BOM/BOMTree.swift).

### 6. BITMAPKEYS is required for `UIImage(named:)` resolution

The BITMAPKEYS tree carries per-asset bitmap descriptors that CoreUI consults during `UIImage(named:)` resolution for `.imageset` (and analogous) assets. Without this tree present, image lookups return nil at runtime even though the renditions are physically present in the file and FACETKEYS / RENDITIONS resolve correctly.

Structure:

- Tree is `isPathInternal = true` and uses a `blockSize` of 1024.
- Each leaf entry's "key" slot is an inline `u32` `NameIdentifier` (not a block pointer like other trees).
- Each value is a descriptor of `4 * (n + 1)` bytes for `n` KEYFORMAT attributes.

The descriptor starts with `(1, 0, byteCount, attributeCount)`, followed by one `u32` per KEYFORMAT attribute in KEYFORMAT order. Appearance, identifier, element and part are `0xFFFFFFFF`. Every other attribute is a mask with bit `1 << value` set for each value the asset's renditions use (watch subtypes have bits of their own, see [Platforms](#platforms)), so actool 27.1 writes a scale mask of `0x2` for a 1x-only image, `0x4` for a 2x-only image and `0xE` for 1x/2x/3x. A mask that leaves out a scale the asset has makes CoreUI skip that scale's renditions.

The `renditionFlags` field in the CSI header is 0 for app icons and colors. For images, actool 27.3 combines:

| Bit | Meaning |
|---|---|
| `0x4` | A vector file, or a bitmap rasterised from one |
| `0x8` | The set's `template-rendering-intent` is `template` |
| `0x10` | The set has no rendering intent, or an `automatic` one. For `original`, neither this nor `0x8` is set |
| `0x100` | The set has `preserves-vector-representation`, including on its PNG and JPG files |

Vector files only ever have `0x4`.

actool writes a descriptor for every asset, named colors included.

Implementation: [Sources/AssetKit/CAR/BitmapKeys.swift](../Sources/AssetKit/CAR/BitmapKeys.swift).

### Named colors

Checked against actool 27.3. A color rendition is keyed at `element=85`, `part=217`, `scale=1`, and its FACETKEYS entry carries the same element and part. The CSI header has layout 1009 and zero scale, pixel format and color space, followed by a 28-byte TVL (1004 with 8 zero bytes, then 1006 with value 1) and a `COLR` record:

| Field | Value |
|---|---|
| magic | `COLR`, stored as `R`, `L`, `O`, `C` |
| version | 1 |
| color space | 1 srgb, 2 gray-gamma-22, 3 display-p3, 4 extended-srgb, 5 extended-linear-srgb, 6 extended-gray |
| component count | 4 for RGB spaces, 2 for gray |
| components | `Float64` each |

Components written as decimals (`"0.200"`) are read as `Float32` and stored widened (`0x3FC99999A0000000`); 0-255 integers (`"128"`, and also `"1"`, which is 1/255) and hex (`"0x80"`) keep full precision. A system color (`"reference": "systemBlueColor"`) is a record with `0x100` added to the color space and a fallback color, followed by a second `COLR` record holding the name (length, then UTF-8). actool 27.3 writes the system color's real sRGB value as the fallback; this writer writes gray (black, or white for dark variants), since CoreUI resolves the name.

Appearance IDs: 0 any, 1 dark, 2 high contrast, 3 high contrast dark, 4 light, 5 high contrast light. A `display-gamut` of `display-P3` sets `displayGamut=1` in the key.

Implementation: [Sources/AssetKit/CAR/CSIWriter.swift](../Sources/AssetKit/CAR/CSIWriter.swift).

### 7. BOM tree leaves must be padded to the declared `blockSize`

Every BOM tree header declares a `blockSize` (`u32`) — the B-tree page size, e.g. `4096` for RENDITIONS / FACETKEYS / APPEARANCEKEYS and `1024` for BITMAPKEYS. The leaf BOM block that the header points to must be at least `blockSize` bytes; pad with zeros after the entry list. `actool` always pads.

On macOS ≤ 26.0, `/usr/bin/assetutil` read only the bytes the leaf's count field said were there and silently tolerated a short underlying block. On macOS 26.4+, `assetutil` reads the full `blockSize` from the leaf stream and aborts with `assetutil: fatal error error exiting: 'BOMStreamGetDataPointer buffer overflow' invalid file` if the block is shorter. iOS's runtime walks leaves by the count field and was never affected — but a catalog that emits short leaves is now unparseable by Apple's own validator on a current macOS.

Note that `/usr/bin/assetutil` is a system binary, not bundled with Xcode — its strictness tracks the macOS version, not the selected Xcode. See also: [the AssetutilParseTests gate](../Tests/AssetKitTests/AssetutilParseTests.swift).

A node with more entries than fit in `blockSize` (510 for 4096, 126 for 1024) makes CoreUI abort when it opens the catalog. Larger trees have several leaves, linked in both directions, under a root with `isLeaf=0`. The root's entries are `{ child block ID, key }`, with the last key of that child, followed by the ID of the last leaf. When keys have a fixed length, the root has a copy of its keys at the end like leaves do.

Implementation: [Sources/AssetKit/BOM/BOMTree.swift](../Sources/AssetKit/BOM/BOMTree.swift).

## 7. Preserved-source renditions: SVG, PDF and JPG via the DWAR envelope

CoreUI 970 (Xcode 26) introduced a new rendition shape for sources the user wants stored verbatim rather than decoded into a raw bitmap. SVG, PDF, JPG and HEIF all ride this path. The envelope is reused; the surrounding CSI header's `pixelFormat` selects the decoder CoreUI invokes at draw time.

### DWAR envelope

A 12-byte framing wrapper at the start of the rendition body:

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 4 | magic | `'DWAR'` in character order on disk (not LE-reversed like `CTSI` / `CTAR`). Same convention as `MLEC`, `KCBC`, `META`. |
| 4 | 4 | flags `u32 LE` | `1` ⇒ payload is an LZFSE-framed inner stream (`bvxn` or `bvx2`); `0` ⇒ payload is the raw source bytes. |
| 8 | 4 | innerLen `u32 LE` | Length of the payload that follows. |
| 12 | innerLen | payload | LZFSE frame for SVG; the raw file for the others. |

The same envelope serves all formats; the inner compression mode is chosen per source.

### Renditions emitted for vector files

An imageset's entries are grouped by idiom, appearance and gamut. Checked against actool 27.3, a group with SVG or PDF files gets:

1. **Bitmaps at 1x, 2x and 3x**, except at scales where the group has a PNG or other image, which is used as it is. Each one is rasterised from the entry for that scale, or else from the 1x one, or else from the one with the highest scale. An entry without a scale is a 1x one.
2. **The vector files.** With `preserves-vector-representation`, each file is stored at `part=42` with its entry's scale. Without it, only the file with the highest scale is stored, at `part=181` and `scale=0`.

`UIImage(named:)` resolves to the bitmaps. Their `pixelFormat` and `layout` are the same as for PNGs (`'ARGB'`, 12), and they're sRGB even for a display-P3 entry. actool also packs small ones into atlases (layout 1003), and adds 16-bit P3 bitmaps for files with colors outside sRGB. This writer does neither.

The size at scale `k` depends on the format:

- PDF: the page's crop box times `k`, divided by the entry's scale, rounded to the nearest pixel.
- SVG: the size times `k`, rounded up. The entry's scale doesn't matter. The width and height come from the attributes, or from the `viewBox` for missing ones and percentages. `in`, `cm` and `mm` are converted at 72 per inch, and other units are ignored (`12pt` is 12).

For fractional sizes, actool draws PDFs at exactly `k` from the bottom left, leaving or cutting off a part of a pixel. This writer stretches files to the rounded size. It also applies a PDF page's `/Rotate`, which actool ignores.

### Vector rendition

| CSI field | Value |
|---|---|
| `layout` | `9` (new in CoreUI 970) |
| `pixelFormat` | `'SVG '` or `'PDF '` (trailing space) as an LE multi-char constant; on-disk bytes ` `, `G`, `V`, `S`. |
| `renditionFlags` | `0x4` (see section 6) |
| `width` / `height` / `scaleFactor` / `colorSpace` | all `0` (vector is scale-free; the file has its own size) |
| `tvlLength` | `28` |
| `bitmapCount` | `1` |
| body | SVG: `DWAR(flags=1)` followed by `bvxn(LZFSE-encoded raw SVG XML bytes)`. PDF: `DWAR(flags=0)` followed by the PDF. actool rewrites it with Quartz as a PDF 1.3 with only the first page; this writer stores the original. |

The TVL section carries only two entries:

| Type | Length | Value |
|---|---|---|
| 1004 | 8 | slice/scale pair `(0, 1.0f)` |
| 1006 | 4 | `1` |

Entries `1001` (bitmap descriptor), `1003` (destination rect), and `1007` (bytes-per-row) are absent — they are pixel-specific and have no meaning for a vector source.

### JPG raw-passthrough rendition

| CSI field | Value |
|---|---|
| `layout` | `12` — **same as bitmap**; JPG sits inside CoreUI's bitmap-asset category and reuses the bitmap layout value |
| `pixelFormat` | `'JPEG'` as an LE multi-char constant; on-disk bytes `G`, `E`, `P`, `J`. |
| `renditionFlags` | same as for a PNG (see section 6) |
| `width` / `height` / `colorSpace` | `0` in the CSI header; decoded dimensions live in TVL `1001` and `1003` |
| `scaleFactor` | `scale*100` (respects `@Nx` filename suffix, same as PNG) |
| `tvlLength` | `92` |
| `bitmapCount` | `1` |
| body | `DWAR(flags=0)` followed by raw JPEG bytes (JFIF / EXIF / SOS markers all included verbatim) |

The TVL section is shaped like the bitmap TVL but with type `1007` (bytes-per-row) omitted — bytes-per-row is a strided-bitmap concept that has no analogue in a JPEG bitstream. The decoded width / height in `1001` and `1003` are populated by walking the JPEG segment chain to SOF0 / SOF1 / SOF2; see [Sources/AssetKit/Rendition/JPEGSource.swift](../Sources/AssetKit/Rendition/JPEGSource.swift).

| Type | Length | Value |
|---|---|---|
| 1001 | 20 | `(1, 0, 0, width, height)` |
| 1003 | 28 | `(1, 0, 0, 0, 0, width, height)` |
| 1004 | 8 | slice/scale pair `(0, 1.0f)` |
| 1006 | 4 | `1` |

### Surrounding-table treatment

JPG renditions sit in the generic-image category at every layer above the CSI body, exactly like PNG. Vector files diverge in two places because CoreUI keys the vector-source slot separately from the bitmap-source slot.

- **FACETKEYS**: `(element=85, part=181)` for all source formats. The asset-level entry is opaque to source format; one FACETKEYS row per asset name regardless of whether the underlying renditions are PNG, JPG, SVG or PDF.
- **BITMAPKEYS** descriptors are computed from each asset's renditions the same way for all source formats (see section 6 above).
- **RENDITIONS tree key** (per-rendition, 20-byte packed-attribute tuple):
  - PNG, JPG → `(element=85, part=181)`.
  - PNG, JPG without a scale → `scale=1`. CoreUI's lookups don't find them at `scale=0`.
  - Vector file → `(element=85, part=42)` with its entry's scale, or `(element=85, part=181, scale=0)`, see above.
  - For all source formats, the `appearance` slot still carries dark-mode variants.
- **APPEARANCEKEYS**: rows emitted on demand — `UIAppearanceAny` always, `UIAppearanceDark` only when at least one rendition declares the dark variant. Each ID is a single `u16 LE`.
- **KEYFORMAT**, **EXTENDED_METADATA**, **CARHEADER**: unchanged.

Implementation: [Sources/AssetKit/CAR/CSIWriter.swift](../Sources/AssetKit/CAR/CSIWriter.swift), [Sources/AssetKit/Rendition/Rendition.swift](../Sources/AssetKit/Rendition/Rendition.swift), [Sources/AssetKit/Rendition/ImageRenderer.swift](../Sources/AssetKit/Rendition/ImageRenderer.swift).

### Historical note

Older Xcode releases (11 through 13 era) converted SVG to PDF internally and stored the PDF stream as a CoreUI vector rendition body. Modern actool no longer does the PDF round-trip: it stores the SVG XML directly, LZFSE-compressed inside the DWAR envelope. Anything you may have read about `preserves-vector-representation` triggering an SVG-to-PDF intermediate is the older shape.

## Platforms

Checked against actool 27.3. The container, the CSI renditions and most tables are the same on every platform. These are the differences:

| | iOS | macOS | watchOS |
|---|---|---|---|
| Platform in `EXTENDED_METADATA` | `ios` | `macosx` | `watch` |
| `CARHEADER` key semantics | 2 | 1 | 2 |
| `KEYFORMAT` | see [section 1](#1-attributeid-enum-values-are-not-stable-across-coreui-versions) | its own, below | as on iOS |
| Idioms in keys | 0 universal, 1 phone, 2 pad, 6 store icon | none | 0 universal, 5 watch, 6 store icon |
| `deploymentTarget` for HEIF | 2 | none | actool skips HEIF images |

macOS keys are `appearance, localization, element, part, size, identifier, dimension2, layer, scale, displayGamut`, where `size` (3) and `layer` (11) are always 0, and `dimension2` and `displayGamut` are again left out when nothing uses them. Without an idiom in the keys, a `mac` entry and a `universal` one with the same traits would collide, so actool only keeps the `mac` one.

A watch entry can be for one size of watch, through `screen-width` in an image set or `subtype` in an app icon set. It becomes the key's `subtype`, which `BITMAPKEYS` maps to a bit:

| Watch | `screen-width` | `subtype` | Bit |
|---|---|---|---|
| 38mm | `<=145` | 320 | 8 |
| 40mm | `>161` | 340 | 13 |
| 42mm | `>145` | 384 | 9 |
| 44mm | `>183` | 390 | 14 |
| 41mm | `>=177` | 430 | 23 |
| 45mm | `>=198` | 484 | 24 |
| 49mm | `>=205` | 502 | 28 |

### App icons on macOS and watchOS

The icon index (`dimension2`) is the rank of the icon's point size among those in the set, starting at 1, rather than a fixed number per size. Next to the bitmaps (`part=220`) there's a list of the sizes for each idiom and subtype: `part=218`, scale 1, CSI layout 1010, with the same header and TVL as a color, then

| Field | Value |
|---|---|
| magic | `SISM`, in this order on disk |
| version | 1 |
| count | number of sizes |
| sizes | width, height (points) and icon index, `u32` each |

- **macOS:** the bundle also has `<name>.icns` with `ic13` (128pt@2x), `ic11` (16pt@2x), `ic04` (16pt) and `ic07` (128pt), in this order. They're PNGs, except for `ic04`: `ARGB`, then the four channels, each run-length encoded. For a size the set doesn't have, actool resizes another icon, preferring one with the same scale; this writer uses the smallest larger one, to avoid enlarging. `Info.plist` gets `CFBundleIconFile` and `CFBundleIconName`.
- **watchOS:** there are no loose files, and `Info.plist` only gets `CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName`. Each size is only valid with one `subtype`. The 40pt icon for 38mm watches has subtype 0 in its key. A single-size icon is one 1024pt rendition with idiom 5.

If a set only has icons for other platforms, actool fails on iOS and watchOS, and goes without an icon on macOS. If all its slots are empty, there's no icon and no error on any platform.

Mac Catalyst (`--platform macosx --ui-framework-family uikit`) mixes the two: iOS's `KEYFORMAT` with idiom 7 for `mac`. This writer doesn't support it.

Implementation: [Sources/AssetKit/Catalog/Platform.swift](../Sources/AssetKit/Catalog/Platform.swift).

## SpringBoard fallback (loose-PNG escape hatch)

The library emits loose PNGs into the bundle root alongside `Assets.car`, named per `CFBundleIconFiles` (e.g. `AppIcon60x60@2x.png`). These are not redundant with the CAR-embedded renditions — they exist because SpringBoard's home-screen icon-render pipeline uses the loose-PNG fallback whenever CoreUI's rendition lookup misses.

This writer's `NameIdentifier` is `CRC32-IEEE(name) & 0xFFFF`, or the next free number if another name in the catalog has the same one. Like actool's, identifiers are unique in a catalog: with a shared one, looking up one asset can return the other. `actool`'s hash function differs. The truncated CRC32 produces a value that matches across this writer's own FACETKEYS and RENDITIONS trees (which is what CoreUI requires for lookup), but doesn't match what SpringBoard would compute for the same asset name. The loose-PNG fallback masks this for app icons.

Imagesets have no such fallback. This is why divergences #4-6 above gate `UIImage(named:)` for image assets — there's no second chance.

## App icons: what actool emits, and what is still unverified

Observed in a catalog compiled by Xcode 26.5 from a multi-size `.appiconset` (iPhone and iPad 20/29/40/60/76/83.5 pt plus a 1024 px store icon), dumped without `assetutil`:

- One bitmap rendition (`element=85`, `part=220`) per source file, named after the file (`AppIcon-60x60@2x.png`), not after the set.
- The `dimension2` slot is the icon index: 1, 2, 3, 4, 5, 6 for 20, 29, 40, 60, 76, 83.5 pt, and 8 for the store icon (`idiom=6`, `ios-marketing`). This writer follows that mapping, so icons of the same idiom and scale no longer collide on one key.
- Additional `part=218` records named `AppIcon` with no pixel data (one per scale / idiom / subtype). This writer only emits them for macOS and watchOS, see [Platforms](#platforms).
- The loose PNGs next to `Assets.car` are only `AppIcon60x60@2x.png` and `AppIcon76x76@2x~ipad.png`, with `CFBundleIconFiles` limited to those names plus `CFBundleIconName`. This writer emits every size, without the `~ipad` suffix.
- That catalog's `KEYFORMAT` has ten tokens (attribute 8 sits between `dimension2` and `identifier`). This writer lists only the attributes the catalog uses (see section 1).

Single-size icons (`{"platform": "ios", "size": "1024x1024"}`) are handled by generating the same per-size set from the master (area-averaged downscale), then going through the multi-size path. Whether actool emits the same renditions for a single-size source (it probably does, for the sizes the deployment target needs) has not been checked against actool output. Dark and tinted entries are skipped.

To settle it on a Mac, compile a single-size catalog and compare:

```sh
xcrun actool --compile out --platform iphoneos --minimum-deployment-target 17.0 \
  --app-icon AppIcon --output-partial-info-plist out/partial.plist \
  --output-format human-readable-text Single.xcassets
xcrun assetutil --info out/Assets.car | jq '.[] | {Name, RenditionName, Idiom, Scale, Appearance, PixelWidth}'
cat out/partial.plist; ls out
```

Run it once with the default icon only and once with dark and tinted images added, and compare the rendition list, `Appearance` values and the partial plist with this writer's output.

## Workflow: generating a fresh `actool` reference

When changing any CoreUI block-emitting code (`CAR/*.swift`, `BOM/*.swift`), the durable safety net is to generate a reference Assets.car with `actool` and compare bytes.

```sh
# Create a fixture .xcassets, then:
xcrun actool \
  --compile /tmp/actool-out \
  --platform iphoneos \
  --minimum-deployment-target 16.0 \
  --output-partial-info-plist /tmp/actool-out/partial.plist \
  Test.xcassets

# Inspect:
xcrun assetutil --info /tmp/actool-out/Assets.car

# Hex-diff against this writer's output:
xxd /tmp/actool-out/Assets.car > /tmp/ref.hex
xxd /tmp/our-output/Assets.car > /tmp/ours.hex
diff /tmp/ref.hex /tmp/ours.hex
```

The `assetutil` parse gate in [Tests/AssetKitTests/AssetutilParseTests.swift](../Tests/AssetKitTests/AssetutilParseTests.swift) automates the most important half of this for the project's CI.

Crash signals like `_swapKeyFormat` are register heuristics from the iOS crash reporter, not diagnoses; treat them as "something is wrong upstream of this point" rather than "this specific function is the bug."

## Drift across Xcode and macOS versions

CoreUI's format has changed silently in past Xcode releases without changes to the writeups people cite. Anyone targeting a newer Xcode should:

1. Dump a reference Assets.car with that Xcode's `actool`.
2. Re-derive the AttributeID enum values from the KEYFORMAT block of that reference.
3. Re-verify the magic-word endianness for each block.
4. Re-verify the BITMAPKEYS descriptor layout against `.imageset` and `.appiconset` reference outputs.
5. Run the `assetutil` parse gate against new fixture catalogs.

Two distinct sources of drift to keep separate:

- **Xcode (`actool`) drift** — the bytes Apple's compiler emits. Item §1 (AttributeIDs) is the classic example.
- **macOS (`/usr/bin/assetutil`) drift** — how strictly Apple's validator reads existing bytes. `assetutil` is a system binary, not bundled with Xcode; its parser strictness tracks the macOS version. §7 (leaf padding) was discovered exactly this way: a catalog accepted by `assetutil` on macOS 26.0 was rejected by the same code on macOS 26.4 with no change to `actool` or the writer in between. When the parse gate splits between local and CI, compare `sw_vers` first; the Xcode pin doesn't move `assetutil`.

The format is undocumented and Apple is under no obligation to keep it stable. This document and this writer reflect a snapshot of CoreUI 970; treat it as such.
