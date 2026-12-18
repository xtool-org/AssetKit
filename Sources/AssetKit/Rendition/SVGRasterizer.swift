import Foundation
import Subprocess
#if canImport(System)
import System
#else
import SystemPackage
#endif

/// Produces PNG bytes from an SVG source at a requested pixel size.
///
/// xcasset-compiler does not ship its own SVG renderer. SVG is a large spec
/// (gradients, masks, filters, CSS, embedded raster images, text) and any
/// vendored renderer would either re-implement a substantial chunk of it or
/// drop support for constructs real asset catalogs use. Pushing the choice
/// to the caller via this protocol keeps the library dependency-light and
/// lets sophisticated consumers (xtool, app-specific tooling) supply
/// whichever rasteriser fits their platform footprint.
///
/// The default implementation is `RsvgConvertRasterizer`, which shells out
/// to `rsvg-convert` from the `librsvg2-tools` package. It works on every
/// host that ships librsvg (essentially every Linux distro and macOS via
/// Homebrew). Replace it by passing a different `SVGRasterizer` to
/// `XCAssetCompiler.init`.
public protocol SVGRasterizer: Sendable {
    /// Rasterises `svgData` to a PNG image of exactly `pixelWidth × pixelHeight`
    /// pixels. Throws if rasterisation fails for any reason; the caller wraps
    /// the underlying error into `XCAssetCompilerError.svgRasterizationFailed`
    /// before surfacing it to the user.
    func rasterize(svgData: Data, pixelWidth: UInt32, pixelHeight: UInt32) async throws -> Data
}

/// Default `SVGRasterizer` implementation: shells out to `rsvg-convert`.
///
/// `rsvg-convert` ships with librsvg, which is available on essentially
/// every mainstream platform (`apt install librsvg2-tools`, `dnf install
/// librsvg2-tools`, `brew install librsvg`). librsvg has full SVG support
/// including gradients, masks, filters, and CSS, so the rasterised output
/// is faithful to what designers produce in tools like Sketch or Figma.
///
/// Output bytes are deterministic per librsvg version on a given host. The
/// resulting compiled `Assets.car` is NOT byte-equal across hosts running
/// different librsvg versions for SVG-bearing catalogs; the vector
/// rendition (DWAR-wrapped XML) remains byte-equal regardless.
public struct RsvgConvertRasterizer: SVGRasterizer {
    /// Absolute path to the `rsvg-convert` binary. Defaults to letting
    /// `/usr/bin/env` resolve it from `PATH`; override if your install
    /// puts the binary somewhere `PATH` does not cover.
    public var executablePath: String

    public init(executablePath: String = "/usr/bin/env") {
        self.executablePath = executablePath
    }

    public func rasterize(svgData: Data, pixelWidth: UInt32, pixelHeight: UInt32) async throws -> Data {
        // When executablePath is /usr/bin/env, prepend "rsvg-convert" so env
        // resolves it from PATH; otherwise the caller has already given us
        // the full path and we just pass the format/size flags.
        var arguments: [String] = []
        if (executablePath as NSString).lastPathComponent == "env" {
            arguments.append("rsvg-convert")
        }
        arguments.append(contentsOf: [
            "--format=png",
            "--width=\(pixelWidth)",
            "--height=\(pixelHeight)",
        ])
        // We always pass both --width and --height matching the SVG's
        // intrinsic aspect ratio (pixel dims = intrinsic × scale factor),
        // so rsvg-convert produces exactly the requested pixel grid. No
        // aspect-ratio flag is needed; passing one would also be version-
        // sensitive across librsvg releases.

        let result: ExecutionResult<Void, DataOutput, StringOutput<UTF8>>
        do {
            result = try await Subprocess.run(
                .path(FilePath(executablePath)),
                arguments: Arguments(arguments),
                input: .data(svgData),
                output: .data(limit: .max),
                error: .string(limit: .max)
            )
        } catch let error as SubprocessError where error.code == .spawnFailed || error.code == .executableNotFound {
            throw RasterizationError(
                "Could not launch rsvg-convert via \(executablePath); "
                + "install librsvg2-tools (Linux) or `brew install librsvg` (macOS), "
                + "or supply an alternative SVGRasterizer. Underlying error: \(error)"
            )
        } catch {
            throw RasterizationError("Failed to run rsvg-convert: \(error)")
        }

        guard result.terminationStatus.isSuccess else {
            throw RasterizationError("rsvg-convert \(result.terminationStatus): \(result.standardError)")
        }
        return result.standardOutput
    }

    /// Internal error type thrown by rasteriser steps. The catalog compiler
    /// catches anything thrown by a `SVGRasterizer.rasterize` call and wraps
    /// the description into `XCAssetCompilerError.svgRasterizationFailed`,
    /// so the specific shape of this type is implementation detail.
    private struct RasterizationError: Error, CustomStringConvertible {
        var description: String
        init(_ description: String) { self.description = description }
    }
}
