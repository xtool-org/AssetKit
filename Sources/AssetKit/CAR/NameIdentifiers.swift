import Foundation

/// The 16-bit identifiers that stand for asset names in rendition keys,
/// FACETKEYS and BITMAPKEYS. CoreUI gets an asset's identifier from
/// FACETKEYS, so all that matters is that no two assets share one. If they
/// do, looking up one can return the other.
///
/// An identifier is the name's truncated CRC-32, unless another name in the
/// catalog already has that one. It's then the next free number.
struct NameIdentifiers {
    private var identifiers: [String: UInt16] = [:]

    init(names: some Collection<String>) throws {
        guard names.count <= Int(UInt16.max) else {
            throw XCAssetCompilerError.tooManyAssets(count: names.count)
        }
        // 0 is left out, as that's the value of unset attributes in a key.
        var used: Set<UInt16> = [0]
        var colliding: [String] = []
        // Sorted, so that the result only depends on the names.
        for name in names.sorted() {
            let identifier = Self.preferredIdentifier(for: name)
            if used.insert(identifier).inserted {
                identifiers[name] = identifier
            } else {
                colliding.append(name)
            }
        }
        // Once all others have theirs, so that a collision affects one name only.
        for name in colliding {
            var identifier = Self.preferredIdentifier(for: name)
            repeat { identifier &+= 1 } while !used.insert(identifier).inserted
            identifiers[name] = identifier
        }
    }

    /// The identifier of one of the names this was created with.
    subscript(name: String) -> UInt16 {
        guard let identifier = identifiers[name] else { preconditionFailure("no identifier for '\(name)'") }
        return identifier
    }

    static func preferredIdentifier(for name: String) -> UInt16 {
        UInt16(truncatingIfNeeded: nameHash(name))
    }

    /// CRC-32 (IEEE) of the name.
    private static func nameHash(_ name: String) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in name.utf8 {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                if crc & 1 != 0 {
                    crc = (crc >> 1) ^ 0xEDB88320
                } else {
                    crc >>= 1
                }
            }
        }
        return crc ^ 0xFFFFFFFF
    }
}
