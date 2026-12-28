import Foundation
import XToolRaster

/// Renders an SVG source at a requested pixel size.
public protocol SVGRasterizer: Sendable {
    /// Rasterises `svgData` at exactly `pixelWidth × pixelHeight` pixels.
    ///
    /// - Returns: Premultiplied BGRA pixels in sRGB, from top to bottom
    ///   without row padding.
    /// - Throws: If rasterisation fails for any reason. The caller wraps the
    ///   error into `XCAssetCompilerError.svgRasterizationFailed`.
    func rasterize(svgData: Data, pixelWidth: UInt32, pixelHeight: UInt32) async throws -> [UInt8]
}

/// Default `SVGRasterizer` implementation, using a bundled copy of resvg.
///
/// Text is rendered with the fonts installed on this machine, so SVGs with
/// live text may look different across machines.
public struct ResvgRasterizer: SVGRasterizer {
    public init() {}

    public func rasterize(svgData: Data, pixelWidth: UInt32, pixelHeight: UInt32) async throws -> [UInt8] {
        try SVGRenderer.render(svgData, width: Int(pixelWidth), height: Int(pixelHeight)).pixels
    }
}
