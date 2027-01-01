import Foundation

/// Orchestrates the BOM container and CAR-specific blocks/trees.
///
/// Canonical vars-table order is established by call sequence: each
/// `addBlock` is immediately paired with `setVariable`, and `BOMWriter`
/// emits the vars table in insertion order. CoreUI's `UIImage(named:)`
/// lookup walks the vars table in order and rejects catalogs whose
/// ordering doesn't match the reference shape, so adding a new block out
/// of sequence here would break iOS lookups silently.
struct CARWriter: Sendable {
    var platform: Platform = .iOS
    var deploymentTarget: String
    var renditions: [Rendition]

    func write() throws -> Data {
        let layout = CARLayout(renditions: renditions)
        var bom = BOMWriter()

        // Canonical vars-table order, established by the call sequence
        // below: CARHEADER, RENDITIONS, FACETKEYS, APPEARANCEKEYS,
        // KEYFORMAT, EXTENDED_METADATA, BITMAPKEYS. Reordering or omitting
        // a `setVariable` here breaks iOS lookups silently.

        let headerBlockID = bom.addBlock(CARHeaderBlock.data(
            renditionCount: UInt32(renditions.count),
            keySemantics: platform == .macOS ? 1 : 2
        ))
        bom.setVariable("CARHEADER", blockID: headerBlockID)

        let identifiers = try NameIdentifiers(names: layout.assets.map(\.name))
        let keys = renditions.map { RenditionKey(rendition: $0, identifier: identifiers[$0.name], platform: platform) }
        let keyFormat = keyFormat(for: keys, platform: platform)
        let renditionEntries: [BOMTree.Entry] = zip(keys, renditions).map { key, rendition in
            BOMTree.Entry(
                key: key.encode(format: keyFormat),
                value: csiData(for: rendition)
            )
        }
        let renditionsTreeID = BOMTree.insert(into: &bom, entries: renditionEntries)
        bom.setVariable("RENDITIONS", blockID: renditionsTreeID)

        let facetEntries = layout.assets.map { asset in
            BOMTree.Entry(
                key: Data(asset.name.utf8),
                value: FacetKeys.value(identifier: identifiers[asset.name], kind: asset.kind)
            )
        }
        let facetTreeID = BOMTree.insert(into: &bom, entries: facetEntries)
        bom.setVariable("FACETKEYS", blockID: facetTreeID)

        // actool leaves this out on macOS if there's only the default.
        if platform != .macOS || layout.usedAppearances != [AppearanceKeys.any] {
            let appearanceTreeID = BOMTree.insert(
                into: &bom,
                entries: AppearanceKeys.entries(used: layout.usedAppearances, platform: platform)
            )
            bom.setVariable("APPEARANCEKEYS", blockID: appearanceTreeID)
        }

        let kfmtBlockID = bom.addBlock(KeyFormatBlock.data(attributes: keyFormat))
        bom.setVariable("KEYFORMAT", blockID: kfmtBlockID)

        let extendedMetadataBlockID = bom.addBlock(
            ExtendedMetadata.data(deploymentTarget: deploymentTarget, platform: platform)
        )
        bom.setVariable("EXTENDED_METADATA", blockID: extendedMetadataBlockID)

        let bitmapAssets: [(identifier: UInt16, descriptor: Data)] = layout.assets.map { asset in
            let identifier = identifiers[asset.name]
            let keys = asset.renditions.map {
                RenditionKey(rendition: $0, identifier: identifier, platform: platform)
            }
            return (identifier, BitmapKeys.descriptor(keys: keys, attributes: keyFormat))
        }
        if !bitmapAssets.isEmpty {
            let bitmapKeysTreeID = BOMTree.insertInlineKey(
                into: &bom,
                entries: BitmapKeys.entries(for: bitmapAssets),
                blockSize: 1024
            )
            bom.setVariable("BITMAPKEYS", blockID: bitmapKeysTreeID)
        }

        return bom.finalize()
    }

    private func csiData(for rendition: Rendition) -> Data {
        switch rendition.body {
        case .bitmap(let body):
            let scaleFactor = UInt32(rendition.scale?.factor ?? 1) * 100
            return CSIWriter.bitmap(name: rendition.name, body: body, scaleFactor: scaleFactor, flags: rendition.flags)
        case .color(let body):
            return CSIWriter.color(name: rendition.name, body: body)
        case .iconSizes(let sizes):
            return CSIWriter.iconSizes(name: rendition.name, sizes: sizes)
        case .preservedSource(let body):
            // Vector files are scale-free; the reference leaves
            // scaleFactor=0 for them. JPGs and HEIFs respect the @Nx suffix
            // the same way PNGs do.
            let scaleFactor: UInt32 = {
                switch body.format {
                case .vector: return 0
                case .jpeg, .heif: return UInt32(rendition.scale?.factor ?? 1) * 100
                }
            }()
            return CSIWriter.preservedSource(body: body, scaleFactor: scaleFactor, flags: rendition.flags)
        }
    }
}
