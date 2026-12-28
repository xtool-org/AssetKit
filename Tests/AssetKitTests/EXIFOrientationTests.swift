import Foundation
import Testing
@testable import AssetKit

@Suite("EXIF orientation")
struct EXIFOrientationTests {
    @Test("Reads the orientation tag in either byte order", arguments: [true, false])
    func byteOrder(littleEndian: Bool) {
        #expect(EXIFOrientation.read(tiff: tiff(orientation: 6, littleEndian: littleEndian)[...]) == 6)
    }

    @Test("Falls back to upright without a valid orientation")
    func fallback() {
        #expect(EXIFOrientation.read(tiff: tiff(orientation: nil)[...]) == 1)
        #expect(EXIFOrientation.read(tiff: tiff(orientation: 9)[...]) == 1)
        #expect(EXIFOrientation.read(tiff: [0x49, 0x49, 0x2A, 0x00, 0xFF, 0, 0, 0][...]) == 1)
        #expect(EXIFOrientation.read(tiff: Array("not a tiff".utf8)[...]) == 1)
    }

    @Test("Reads a JPEG's orientation from its Exif segment")
    func jpeg() throws {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/Test.xcassets/Jpg.imageset/Jpg@2x", withExtension: "jpg"))
        let jpeg = [UInt8](try Data(contentsOf: url))
        let payload = Array("Exif".utf8) + [0, 0] + tiff(orientation: 8)
        let app1 = [0xFF, 0xE1] + u16(UInt16(payload.count + 2)) + payload
        let rotated = Data(jpeg.prefix(2) + app1 + jpeg.dropFirst(2))
        #expect(try JPEGSource.Info.read(rotated) == JPEGSource.Info(width: 120, height: 120, orientation: 8))
        #expect(try JPEGSource.Info.read(Data(jpeg)).orientation == 1)
    }

    @Test("Records a PNG's orientation from its eXIf chunk in the rendition")
    func png() throws {
        let png = [UInt8](try TestCatalog.png(size: 4))
        // The signature, then IHDR (8 + 13 + 4 bytes).
        let afterIHDR = 8 + 25
        let rotated = Data(png.prefix(afterIHDR) + chunk("eXIf", tiff(orientation: 5)) + png.dropFirst(afterIHDR))
        let context = PNGSource.Context(
            assetName: "Rotated", idiom: .universal, scale: .x1, appearance: 0,
            gamut: .sRGB, filename: "rotated.png", kind: .image
        )
        let rendition = try #require(try PNGSource.renditions(bytes: rotated, context: context).first)
        guard case .bitmap(let body) = rendition.body else {
            Issue.record("Expected a bitmap, got \(rendition.body)")
            return
        }
        #expect(body.orientation == 5)
        #expect(body.width == 4 && body.height == 4)
        let csi = [UInt8](CSIWriter.bitmap(name: "Rotated", body: body, scaleFactor: 100, flags: .automatic))
        let orientationTVL: [UInt8] = [0xEE, 0x03, 0, 0, 4, 0, 0, 0, 5, 0, 0, 0]
        #expect(csi.contains(orientationTVL))

        let upright = try PNGSource.renditions(bytes: Data(png), context: context).first
        guard case .bitmap(let body)? = upright?.body else { return }
        #expect(body.orientation == 1)
    }

    // MARK: - Helpers

    /// A TIFF header and an IFD with an orientation tag (or a different tag
    /// when `orientation` is nil).
    private func tiff(orientation: UInt16?, littleEndian: Bool = false) -> [UInt8] {
        func u16(_ v: UInt16) -> [UInt8] { littleEndian ? [UInt8(v & 0xFF), UInt8(v >> 8)] : [UInt8(v >> 8), UInt8(v & 0xFF)] }
        func u32(_ v: UInt32) -> [UInt8] {
            let (high, low) = (u16(UInt16(v >> 16)), u16(UInt16(v & 0xFFFF)))
            return littleEndian ? low + high : high + low
        }
        let header = (littleEndian ? Array("II".utf8) : Array("MM".utf8)) + u16(42) + u32(8)
        let tag: UInt16 = orientation == nil ? 0x0110 : 0x0112
        let entry = u16(tag) + u16(3) + u32(1) + u16(orientation ?? 1) + u16(0)
        return header + u16(1) + entry + u32(0)
    }

    private func u16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }

    private func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
        let body = Array(type.utf8) + data
        let length = UInt32(data.count)
        return [UInt8(length >> 24), UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)]
            + body + withUnsafeBytes(of: crc32(body).bigEndian, Array.init)
    }

    private func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}
