import Foundation
import PNG
@testable import AssetKit

/// Deterministic test-only `SVGRasterizer`. Produces a solid image of
/// exactly the requested dimensions and records every call so tests can
/// assert the compiler made the right requests.
///
/// Lives in `Tests/.../Helpers/` so multiple test files can inject the
/// same shared fake without depending on how the real one draws.
final class StubSVGRasterizer: SVGRasterizer, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [(width: UInt32, height: UInt32)] = []

    var callsRecorded: [(width: UInt32, height: UInt32)] {
        lock.lock(); defer { lock.unlock() }
        return _calls
    }

    func rasterize(svgData: Data, pixelWidth: UInt32, pixelHeight: UInt32) async throws -> [UInt8] {
        lock.withLock { _calls.append((pixelWidth, pixelHeight)) }
        let pixelCount = Int(pixelWidth) * Int(pixelHeight)
        // Solid magenta — distinctive so a misrouted pixel buffer is
        // visually obvious in any downstream diagnostic.
        return Array(repeatElement([255, 0, 255, 255], count: pixelCount).joined())
    }
}

struct MemoryBytestreamDestination: PNG.BytestreamDestination {
    var bytes: [UInt8] = []
    mutating func write(_ data: [UInt8]) -> Void? {
        bytes.append(contentsOf: data)
        return ()
    }
}
