import Foundation

/// Writes a BOM B+ tree.
///
/// Layout (big-endian unless noted):
/// - Tree header block: `'tree' u32`, `version u32`, `childBlockID u32`,
///   `blockSize u32`, `pathCount u32`, `isPathInternal u8`.
/// - Each node block: header of `isLeaf u16`, `count u16`, `forwardLink u32`,
///   `backwardLink u32`, followed by `count` entries of `{ valueBlockID u32, keyBlockID u32 }`.
///
/// Entries that don't fit in one block are split across several leaves, linked
/// in order, under a root node. The root's entries are `{ childBlockID u32,
/// keyBlockID u32 }`, where the key is the last one in that child, and one
/// more child ID after them for the last leaf. CoreUI aborts on opening a
/// catalog with a leaf that has more entries than its block size allows.
///
/// Two levels hold 260,000 entries at the usual block size, so there's no
/// support for more.
struct BOMTree {
    struct Entry {
        var key: Data
        var value: Data
    }

    /// Entry whose key is stored INLINE in the leaf (as a u32) instead of
    /// pointing to a separate key block. Used by trees with
    /// `isPathInternal = true` -- notably `BITMAPKEYS`.
    struct InlineKeyEntry {
        var key: UInt32
        var value: Data
    }

    static let treeMagic: UInt32 = 0x74726565 // 'tree'

    /// Inserts the tree into the BOM writer and returns the block ID of the tree header.
    @discardableResult
    static func insert(
        into bom: inout BOMWriter,
        entries: [Entry]
    ) -> UInt32 {
        // Sort by lexicographic byte order; BOM trees use byte-wise comparison
        // and CoreUI does binary search on rendition keys.
        let sorted = entries.sorted { lhs, rhs in
            byteCompare(lhs.key, rhs.key) < 0
        }

        var keyBlockIDs: [UInt32] = []
        var valueBlockIDs: [UInt32] = []
        for entry in sorted {
            // actool / CoreUI convention: value block is allocated BEFORE
            // its corresponding key block, so the value block has the lower
            // ID. UIImage(named:) lookup quietly returns nil when this
            // ordering is reversed (the catalog still parses with assetutil
            // but iOS's runtime walks the leaf assuming value-first IDs).
            valueBlockIDs.append(bom.addBlock(entry.value))
            keyBlockIDs.append(bom.addBlock(entry.key))
        }

        // BOM trees whose keys all have the same length store them inline too:
        // the header gives that length and the nodes hold a copy of their
        // keys (see `node`). With keys of different lengths (image names in
        // FACETKEYS, appearance names), the header says 0xFFFFFFFF and there
        // is no copy. App Store Connect reads keys through this copy when the
        // length is fixed: without it, or with a fixed length on keys that
        // differ, it reports the app icon as missing (ITMS-90022, 90023,
        // 91111).
        let keyLengths = Set(sorted.map(\.key.count))
        let fixedKeyLength: Int? = keyLengths.count == 1 ? keyLengths.first : nil
        let blockSize: UInt32 = 4096
        let rootID = insertNodes(
            into: &bom,
            entries: sorted.indices.map { i in
                NodeEntry(
                    pointer: valueBlockIDs[i],
                    key: keyBlockIDs[i],
                    inlineKey: fixedKeyLength != nil ? sorted[i].key : nil
                )
            },
            blockSize: Int(blockSize)
        )

        // Tree header block, 29 bytes like actool's. After the fixed fields
        // actool writes the key length as a big-endian u32 when all keys
        // have the same length (18 or 20 for RENDITIONS, 7 for a FACETKEYS
        // tree holding only "AppIcon"), 0xFFFFFFFF when they differ, then 4
        // zero bytes. App Store Connect never finishes processing a build
        // whose catalog leaves it at 0: the upload stays in PROCESSING with
        // no error.
        var header = ByteWriter()
        header.writeBE(treeMagic)
        header.writeBE(UInt32(1))                   // version
        header.writeBE(rootID)                      // childBlockID
        header.writeBE(blockSize)
        header.writeBE(UInt32(sorted.count))        // pathCount
        header.write(byte: 0)                       // isPathInternal
        header.writeBE(fixedKeyLength.map { UInt32($0) } ?? 0xFFFF_FFFF) // key length
        header.writeZeros(4)                        // reserved
        return bom.addBlock(header.data)
    }

    /// Inserts a tree whose leaf entries carry an inline u32 key (the
    /// `isPathInternal = true` form). The leaf still stores `(valueBlockID,
    /// keyValue)` per entry, but `keyValue` is an inline u32 (typically a
    /// NameIdentifier) rather than a pointer to a key block.
    @discardableResult
    static func insertInlineKey(
        into bom: inout BOMWriter,
        entries: [InlineKeyEntry],
        blockSize: UInt32
    ) -> UInt32 {
        // Sort by key value; CoreUI binary-searches on the inline u32.
        let sorted = entries.sorted { $0.key < $1.key }

        var valueBlockIDs: [UInt32] = []
        for entry in sorted {
            valueBlockIDs.append(bom.addBlock(entry.value))
        }

        let rootID = insertNodes(
            into: &bom,
            entries: zip(valueBlockIDs, sorted).map { NodeEntry(pointer: $0, key: $1.key) },
            blockSize: Int(blockSize)
        )

        // Tree header block (29 bytes including 8 trailing reserved).
        var header = ByteWriter()
        header.writeBE(treeMagic)
        header.writeBE(UInt32(1))                   // version
        header.writeBE(rootID)                      // childBlockID
        header.writeBE(blockSize)
        header.writeBE(UInt32(sorted.count))        // pathCount
        header.write(byte: 1)                       // isPathInternal = true
        header.writeZeros(8)                        // trailing reserved
        return bom.addBlock(header.data)
    }

    private struct NodeEntry {
        /// The value's block ID in a leaf, or the child's in the root.
        var pointer: UInt32
        /// The key's block ID, or the key itself in a path-internal tree.
        var key: UInt32
        /// The key's bytes, if all keys in the tree have the same length.
        var inlineKey: Data?
    }

    /// Adds the tree's nodes and returns the root's block ID.
    private static func insertNodes(into bom: inout BOMWriter, entries: [NodeEntry], blockSize: Int) -> UInt32 {
        // What's left after the header and the 4 bytes after the entries.
        let capacity = (blockSize - 16) / 8
        guard entries.count > capacity else {
            return bom.addBlock(node(isLeaf: true, entries: entries, blockSize: blockSize))
        }

        let leafCount = (entries.count + capacity - 1) / capacity
        precondition(leafCount <= capacity + 1, "too many entries for a BOM tree with two levels")
        // Even out the leaves, so that none ends up nearly empty.
        let leaves = (0..<leafCount).map { i in
            Array(entries[(entries.count * i / leafCount)..<(entries.count * (i + 1) / leafCount)])
        }
        let firstID = bom.nextBlockID
        for (i, leaf) in leaves.enumerated() {
            let id = firstID + UInt32(i)
            bom.addBlock(node(
                isLeaf: true,
                forwardLink: i == leafCount - 1 ? 0 : id + 1,
                backwardLink: i == 0 ? 0 : id - 1,
                entries: leaf,
                blockSize: blockSize
            ))
        }
        let separators = leaves.dropLast().enumerated().map { i, leaf in
            NodeEntry(pointer: firstID + UInt32(i), key: leaf[leaf.count - 1].key, inlineKey: leaf[leaf.count - 1].inlineKey)
        }
        return bom.addBlock(node(
            isLeaf: false,
            entries: separators,
            lastChild: firstID + UInt32(leafCount - 1),
            blockSize: blockSize
        ))
    }

    /// Like actool, follows the entries with the last child's ID (or 4 zero
    /// bytes in a leaf) and a copy of every fixed-length key, sizing the node
    /// `blockSize` + the total length of those keys.
    ///
    /// The padding matters: macOS 26.4+'s assetutil reads a node as a
    /// `blockSize`-sized stream, and faults with `BOMStreamGetDataPointer
    /// buffer overflow` if the block is shorter.
    private static func node(
        isLeaf: Bool,
        forwardLink: UInt32 = 0,
        backwardLink: UInt32 = 0,
        entries: [NodeEntry],
        lastChild: UInt32 = 0,
        blockSize: Int
    ) -> Data {
        var w = ByteWriter()
        w.writeBE(UInt16(isLeaf ? 1 : 0))
        w.writeBE(UInt16(entries.count))
        w.writeBE(forwardLink)
        w.writeBE(backwardLink)
        for entry in entries {
            w.writeBE(entry.pointer)
            w.writeBE(entry.key)
        }
        w.writeBE(lastChild)
        var size = blockSize
        for entry in entries {
            guard let key = entry.inlineKey else { continue }
            w.write(key)
            size += key.count
        }
        w.writeZeros(size - w.offset)
        return w.data
    }

    static func byteCompare(_ a: Data, _ b: Data) -> Int {
        let count = min(a.count, b.count)
        for i in 0..<count {
            let av = a[a.index(a.startIndex, offsetBy: i)]
            let bv = b[b.index(b.startIndex, offsetBy: i)]
            if av != bv { return av < bv ? -1 : 1 }
        }
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        return 0
    }
}
