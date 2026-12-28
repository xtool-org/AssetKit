import Foundation
import Testing
@testable import AssetKit

@Suite("CSI writer")
struct CSIWriterTests {
    @Test("Bitmap CSI header is 184 bytes with reference field layout (risk-vector-flag)")
    func bitmapHeader() {
        let body = BitmapBody(
            width: 60, height: 60,
            pixelsBGRA: [UInt8](repeating: 0, count: 60 * 60 * 4),
            colorSpaceID: 1,
            kind: .appIcon,
            renditionName: "icon@2x.png"
        )
        let data = CSIWriter.bitmap(name: "AppIcon", body: body, scaleFactor: 200, flags: [])
        let bytes = [UInt8](data)
        // tag 'CTSI' written as LE multi-char constant -> file bytes 'I','S','T','C'
        #expect(bytes[0] == 0x49)
        #expect(bytes[1] == 0x53)
        #expect(bytes[2] == 0x54)
        #expect(bytes[3] == 0x43)
        // version u32 LE = 1
        #expect(bytes[4] == 0x01)
        // renditionFlags u32 LE = 0 -> bit 1 (vector) cleared
        #expect(bytes[8] == 0)
        #expect(bytes[9] == 0)
        #expect(bytes[10] == 0)
        #expect(bytes[11] == 0)
        // scaleFactor u32 LE = 200 (= scale*100 for 2x)
        #expect(bytes[0x14] == 0xc8)
        #expect(bytes[0x15] == 0x00)
        #expect(bytes[0x16] == 0x00)
        #expect(bytes[0x17] == 0x00)
        // pixelFormat 'ARGB' LE: bytes 'B','G','R','A'
        #expect(bytes[0x18] == 0x42)
        #expect(bytes[0x19] == 0x47)
        #expect(bytes[0x1A] == 0x52)
        #expect(bytes[0x1B] == 0x41)
        // colorSpace u32 LE = 1
        #expect(bytes[0x1C] == 0x01)
        // layout u16 LE = 12 (bitmapIcon)
        #expect(bytes[0x24] == 0x0c)
        #expect(bytes[0x25] == 0x00)
        // name field (128 bytes from offset 0x28) starts with "icon@2x.png"
        let nameStart = 0x28
        let nameBytes = Array(bytes[nameStart..<(nameStart + 11)])
        #expect(nameBytes == Array("icon@2x.png".utf8))
        // bitmap CSI header alone is 184 bytes; body follows
        #expect(data.count >= 184)
    }

    @Test("Color CSI matches actool 27.3: zero scale, 1004 + 1006 TVL, version 1 COLR record")
    func colorBody() {
        // gray-gamma-22, white 0.5, alpha 1, as actool 27.3 writes it
        let data = CSIWriter.color(name: "Gray", body: ColorBody(components: [0.5, 1], colorSpaceID: 2))
        #expect(u32(data, 0x14) == 0)           // scaleFactor
        #expect(u32(data, 0x1C) == 0)           // colorSpace
        #expect(u32(data, 0xA8) == 28)          // TVL length
        #expect(hex(data.dropFirst(184)) ==
            "ec030000080000000000000000000000ee0300000400000001000000"
            + "524c4f43010000000200000002000000000000000000e03f000000000000f03f")
    }

    @Test("A system color's COLR record is followed by one holding its name")
    func systemColorBody() {
        let body = ColorBody(components: [0, 1], colorSpaceID: 0x102, systemName: "systemBlueColor")
        let data = CSIWriter.color(name: "Sys", body: body)
        #expect(hex(data.dropFirst(184 + 28)) ==
            "524c4f43010000000201000002000000" + "0000000000000000000000000000f03f"
            + "524c4f43010000000f00000073797374656d426c7565436f6c6f72")
    }

    private func u32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(littleEndian: data.subdata(in: offset..<offset + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
    }

    private func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    @Test("MLEC flags mark a bitmap opaque only when every pixel's alpha is 255")
    func mlecOpacity() {
        func flags(_ alphas: [UInt8]) -> UInt32 {
            let pixels: [UInt8] = alphas.flatMap { alpha -> [UInt8] in [0, 0, 0, alpha] }
            let data = MLECBody.encode(width: UInt32(alphas.count), height: 1, pixelsBGRA: pixels)
            return UInt32(littleEndian: data.subdata(in: 4..<8).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        }
        #expect(flags([255, 255]) == 3)
        #expect(flags([255, 128]) == 1)
        #expect(flags([0, 0]) == 1)
    }
}
