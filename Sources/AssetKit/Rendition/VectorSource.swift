import Foundation
import XToolRaster

/// Handles the vector files (SVG and PDF) of an image set. Each variant of the
/// image gets bitmaps at the platform's scales, which is what `UIImage(named:)` reads,
/// and keeps the vector files themselves for CoreUI's vector lookups.
///
/// Which file ends up where follows actool 27.3, see
/// docs/coreui-970-format.md §7.
enum VectorSource {
    /// What tells apart the images in a set, other than their scale.
    struct Variant: Hashable {
        var idiom: Idiom
        var watchSize: WatchSize?
        var appearance: UInt16
        var gamut: Gamut
    }

    struct File {
        var format: VectorFormat
        var data: Data
        var filename: String
        /// The scale the entry declares, if any.
        var scale: Scale?
    }

    /// - Parameters:
    ///   - files: The variant's vector files.
    ///   - otherScales: The scales the variant has other files (like PNGs) for.
    ///     Those are used as they are, so they get no bitmap from a vector file.
    ///   - scales: The scales to make bitmaps for.
    ///   - preserved: The set's `preserves-vector-representation`.
    static func renditions(
        asset: String,
        variant: Variant,
        files: [File],
        otherScales: Set<Scale>,
        scales: [Scale],
        preserved: Bool,
        svgRasterizer: any SVGRasterizer
    ) async throws -> [Rendition] {
        // An entry without a scale stands for 1x, unless there's one for 1x too.
        var byScale: [Scale: File] = [:]
        for file in files where file.scale == nil { byScale[.x1] = file }
        for file in files { if let scale = file.scale { byScale[scale] = file } }
        guard let highest = Scale.allCases.last(where: { byScale[$0] != nil }) else { return [] }

        func rendition(scale: Scale?, body: Rendition.Body) -> Rendition {
            Rendition(
                name: asset,
                idiom: variant.idiom,
                watchSize: variant.watchSize,
                scale: scale,
                appearance: variant.appearance,
                gamut: variant.gamut,
                flags: .vector,
                body: body
            )
        }
        func source(_ file: File) -> Rendition.Body {
            .preservedSource(PreservedSourceBody(
                format: .vector(file.format, preserved: preserved),
                sourceData: file.data,
                renditionName: file.filename
            ))
        }

        var out: [Rendition] = []
        if preserved {
            for scale in Scale.allCases {
                if let file = byScale[scale] { out.append(rendition(scale: scale, body: source(file))) }
            }
        } else if let file = byScale[highest] {
            out.append(rendition(scale: nil, body: source(file)))
        }

        for scale in scales where !otherScales.contains(scale) {
            let fileScale = [scale, .x1, highest].first { byScale[$0] != nil } ?? highest
            guard let file = byScale[fileScale] else { continue }
            let bitmap = try await rasterize(
                file, declaredScale: fileScale, at: scale, asset: asset, svgRasterizer: svgRasterizer
            )
            out.append(rendition(scale: scale, body: .bitmap(bitmap)))
        }
        return out
    }

    private static func rasterize(
        _ file: File,
        declaredScale: Scale,
        at scale: Scale,
        asset: String,
        svgRasterizer: any SVGRasterizer
    ) async throws -> BitmapBody {
        func failure(_ reason: String) -> XCAssetCompilerError {
            switch file.format {
            case .svg: .svgRasterizationFailed(asset: asset, filename: file.filename, underlying: reason)
            case .pdf: .pdfRasterizationFailed(asset: asset, filename: file.filename, underlying: reason)
            }
        }
        /// The renderers don't go beyond 16 bits either.
        func pixels(_ size: Double) throws -> UInt32 {
            guard size >= 1, size <= Double(UInt16.max) else { throw failure("invalid size at \(scale.rawValue)") }
            return UInt32(size)
        }

        let factor = Double(scale.factor)
        let width, height: UInt32
        let bgra: [UInt8]
        do {
            switch file.format {
            case .svg:
                // actool doesn't take the declared scale into account for SVGs,
                // and rounds them up.
                let size = try SVGSource.Dimensions.read(file.data, asset: asset, filename: file.filename)
                width = try pixels((size.width * factor).rounded(.up))
                height = try pixels((size.height * factor).rounded(.up))
                bgra = try await svgRasterizer.rasterize(svgData: file.data, pixelWidth: width, pixelHeight: height)
            case .pdf:
                let size = try PDFRenderer.pageSize(of: file.data)
                let declared = Double(declaredScale.factor)
                width = try pixels((size.width * factor / declared).rounded())
                height = try pixels((size.height * factor / declared).rounded())
                bgra = try PDFRenderer.render(file.data, width: Int(width), height: Int(height)).pixels
            }
        } catch let error as XCAssetCompilerError {
            throw error
        } catch {
            throw failure(String(describing: error))
        }
        let expectedCount = Int(width) * Int(height) * 4
        guard bgra.count == expectedCount else {
            throw failure("rasteriser returned \(bgra.count) bytes instead of \(expectedCount)")
        }
        return BitmapBody(
            width: width,
            height: height,
            pixelsBGRA: bgra,
            // The renderers produce sRGB pixels, whichever gamut the entry is for.
            colorSpaceID: Gamut.sRGB.colorSpaceID,
            kind: .image,
            renditionName: file.filename
        )
    }
}
