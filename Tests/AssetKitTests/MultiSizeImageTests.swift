import Foundation
import Testing
@testable import AssetKit

@Suite("MultiSized Image")
struct MultiSizeImageTests {
    /// The record actool (Xcode 26.6) wrote for an appiconset named "AppIcon"
    /// holding one 1024x1024 image.
    private static let reference = """
    495354430100000000000000000000000000000000000000000000000000000000000000f203000041707049636f6e00\
    000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000\
    000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000\
    0000000000000000000000000000000000000000000000001c000000010000000000000018000000ec03000008000000\
    0000000000000000ee03000004000000010000005349534d0100000001000000000400000004000001000000
    """

    @Test("matches actool byte for byte")
    func matchesActool() {
        let body = MultiSizeBody(sizes: [.init(width: 1024, height: 1024, iconIndex: 1)])
        let data = CSIWriter.multiSize(name: "AppIcon", body: body)
        #expect(data.map { String(format: "%02x", $0) }.joined() == Self.reference)
    }
}
