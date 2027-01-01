import Foundation

/// Builds the per-rendition CSI ("CTSI") record CoreUI binary-searches at
/// runtime: 184-byte header + TVL metadata block + body bytes.
///
/// Three orchestrators, one per rendition body kind. Each composes a header
/// (`CSIHeader`), a list of TVL entries (`TVLEntry` + `CSITVL`), and a body
/// (`MLECBody` for bitmaps, `DWAREnvelope` for preserved-source, an inline
/// COLR block for color).
enum CSIWriter {
    static func bitmap(name: String, body: BitmapBody, scaleFactor: UInt32, flags: RenditionFlags) -> Data {
        let tvl = CSITVL.encode([
            .bitmapDescriptor(width: body.width, height: body.height),
            .destRect(width: body.width, height: body.height),
            .sliceScale,
            .orientation(body.orientation),
            .bytesPerRow(width: body.width),
        ])
        let payload = MLECBody.encode(width: body.width, height: body.height, pixelsBGRA: body.pixelsBGRA)

        let header = CSIHeader.encode(
            renditionFlags: flags.rawValue,
            width: body.width,
            height: body.height,
            scaleFactor: scaleFactor,
            pixelFormat: CSIHeader.pixelFormatARGB,
            colorSpace: UInt32(body.colorSpaceID),
            layout: .bitmapIcon,
            name: body.renditionName,
            tvlLength: UInt32(tvl.count),
            bitmapCount: 1,
            renditionLength: UInt32(payload.count)
        )
        return header + tvl + payload
    }

    /// Preserved-source rendition for `.svg`, `.pdf`, `.jpg` and `.heic`. The CSI
    /// header is the same shape as for bitmaps (184 bytes) but several fields
    /// encode "not a decoded bitmap": dimensions, scaleFactor (for vector
    /// files), and colorSpace are all zero. The body is a DWAR envelope
    /// wrapping the original source bytes, with LZFSE compression for SVG and
    /// raw passthrough for the others. Layout, pixelFormat, and TVL shape all
    /// differ by source format.
    static func preservedSource(body: PreservedSourceBody, scaleFactor: UInt32, flags: RenditionFlags) -> Data {
        let layout: CSIHeader.Layout
        let pixelFormat: UInt32
        let tvl: Data
        let envelope: Data
        switch body.format {
        case .vector(let format, _):
            layout = .vector
            // Trimmed TVL for vector renditions: only slice/scale and the
            // orientation. Width, height, and bytes-per-row are not
            // meaningful for a scale-free vector source.
            tvl = CSITVL.encode([.sliceScale, .orientation(1)])
            switch format {
            case .svg:
                pixelFormat = CSIHeader.pixelFormatSVG
                envelope = DWAREnvelope.encode(flags: 1, payload: LZFSE.encode([UInt8](body.sourceData)))
            case .pdf:
                // actool rewrites the PDF with Quartz, keeping only the first
                // page. CoreUI draws the original's first page just the same.
                pixelFormat = CSIHeader.pixelFormatPDF
                envelope = DWAREnvelope.encode(flags: 0, payload: [UInt8](body.sourceData))
            }
        case .jpeg(let width, let height, let orientation):
            layout = .bitmapIcon
            pixelFormat = CSIHeader.pixelFormatJPEG
            // JPG TVL is the bitmap shape with bytes-per-row omitted: stride
            // is a strided-bitmap concept that has no analogue in a JPEG
            // bitstream (CoreUI consumes the JPG by decoding the SOS markers
            // itself).
            tvl = CSITVL.encode([
                .bitmapDescriptor(width: width, height: height),
                .destRect(width: width, height: height),
                .sliceScale,
                .orientation(orientation),
            ])
            envelope = DWAREnvelope.encode(flags: 0, payload: [UInt8](body.sourceData))
        case .heif(let width, let height, let orientation):
            // Laid out like JPG, as actool 27.3 does. actool re-muxes the HEIF container; we keep the original,
            // which CoreUI's decoder reads the same way.
            layout = .bitmapIcon
            pixelFormat = CSIHeader.pixelFormatHEIF
            tvl = CSITVL.encode([
                .bitmapDescriptor(width: width, height: height),
                .destRect(width: width, height: height),
                .sliceScale,
                .orientation(orientation),
            ])
            envelope = DWAREnvelope.encode(flags: 0, payload: [UInt8](body.sourceData))
        }
        let header = CSIHeader.encode(
            renditionFlags: flags.rawValue,
            // Width / height live in TVL 1001 for JPG; the CSI header carries
            // zeros for both preserved-source variants in the reference.
            width: 0,
            height: 0,
            scaleFactor: scaleFactor,
            pixelFormat: pixelFormat,
            colorSpace: 0,
            layout: layout,
            name: body.renditionName,
            tvlLength: UInt32(tvl.count),
            bitmapCount: 1,
            renditionLength: UInt32(envelope.count)
        )
        return header + tvl + envelope
    }

    /// Named color, laid out like actool's: header scale, pixel format and
    /// color space all zero, a TVL of 1004 (zeros) and 1006 (1), then a COLR
    /// record.
    static func color(name: String, body: ColorBody) -> Data {
        let tvl = CSITVL.encode([.colorSlice, .orientation(1)])
        let payload = colorBody(body: body)
        let header = CSIHeader.encode(
            renditionFlags: 0,
            width: 0,
            height: 0,
            scaleFactor: 0,
            pixelFormat: 0,
            colorSpace: 0,
            layout: .namedColor,
            name: name,
            tvlLength: UInt32(tvl.count),
            bitmapCount: 1,
            renditionLength: UInt32(payload.count)
        )
        return header + tvl + payload
    }

    /// The sizes of an app icon on one device: 'MSIS' (file bytes SISM),
    /// version 1, count, then the width, height and icon index of each. The
    /// header and the TVL are the same as for a color.
    static func iconSizes(name: String, sizes: [IconSize]) -> Data {
        let tvl = CSITVL.encode([.colorSlice, .orientation(1)])
        var payload = ByteWriter()
        payload.writeFourCC("SISM")
        payload.writeLE(UInt32(1))
        payload.writeLE(UInt32(sizes.count))
        for size in sizes {
            payload.writeLE(size.points)
            payload.writeLE(size.points)
            payload.writeLE(UInt32(size.index))
        }
        let header = CSIHeader.encode(
            renditionFlags: 0,
            width: 0,
            height: 0,
            scaleFactor: 0,
            pixelFormat: 0,
            colorSpace: 0,
            layout: .multisizeImage,
            name: name,
            tvlLength: UInt32(tvl.count),
            bitmapCount: 1,
            renditionLength: UInt32(payload.data.count)
        )
        return header + tvl + payload.data
    }

    /// 'COLR' (file bytes RLOC), version 1, color space ID, component count,
    /// then the components as Float64. A system color follows that with a
    /// second record holding its name (length, then UTF-8).
    private static func colorBody(body: ColorBody) -> Data {
        var w = ByteWriter()
        w.writeFourCC("RLOC")
        w.writeLE(UInt32(1))                    // version
        w.writeLE(body.colorSpaceID)
        w.writeLE(UInt32(body.components.count))
        for component in body.components {
            w.writeLE(component.bitPattern)
        }
        if let name = body.systemName {
            w.writeFourCC("RLOC")
            w.writeLE(UInt32(1))
            w.writeLE(UInt32(name.utf8.count))
            w.write(Array(name.utf8))
        }
        return w.data
    }
}
