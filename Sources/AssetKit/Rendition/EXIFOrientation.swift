/// Reads the EXIF orientation (TIFF tag 0x0112) that JPEG `APP1` segments and
/// PNG `eXIf` chunks carry. actool records it in the rendition (TVL 1006) and
/// leaves the pixels as stored, so UIKit applies it at draw time.
enum EXIFOrientation {
    /// The orientation in `tiff`, a TIFF header and its IFDs. 1 (upright)
    /// when there isn't a valid one: a broken EXIF block shouldn't stop the
    /// image from compiling.
    static func read(tiff: ArraySlice<UInt8>) -> UInt32 {
        let start = tiff.startIndex
        guard tiff.count >= 8 else { return 1 }
        let littleEndian: Bool
        switch (tiff[start], tiff[start + 1]) {
        case (0x49, 0x49): littleEndian = true
        case (0x4D, 0x4D): littleEndian = false
        default: return 1
        }
        func read(_ offset: Int, _ count: Int) -> Int? {
            guard offset >= 0, offset + count <= tiff.count else { return nil }
            let bytes = tiff[(start + offset)..<(start + offset + count)]
            return (littleEndian ? bytes.reversed() : Array(bytes)).reduce(0) { $0 << 8 | Int($1) }
        }
        guard read(2, 2) == 42, let ifd = read(4, 4), let entries = read(ifd, 2) else { return 1 }
        for index in 0..<entries {
            let entry = ifd + 2 + index * 12
            // Orientation is a single SHORT (type 3), stored in the value field.
            guard read(entry, 2) == 0x0112 else { continue }
            guard read(entry + 2, 2) == 3, let value = read(entry + 8, 2), (1...8).contains(value) else { return 1 }
            return UInt32(value)
        }
        return 1
    }
}
