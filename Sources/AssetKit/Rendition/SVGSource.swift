import Foundation

/// Reads what the SVG path in ``VectorSource`` needs from the file itself.
enum SVGSource {
    /// The size of an SVG, as actool 27.3 reads it from the root `<svg>`.
    ///
    /// The width and height each come from the attribute of that name, or
    /// else from the `viewBox` (also for percentages). `in`, `cm` and `mm`
    /// are converted at 72 units per inch. Any other unit is ignored, so
    /// `12pt` is the same as `12`.
    ///
    /// SVGs without either have no definite size, and are rejected.
    enum Dimensions {
        static func read(_ data: Data, asset: String, filename: String) throws -> (width: Double, height: Double) {
            // Attribute names are lowercased in `attributes`.
            let attributes = String(data: data, encoding: .utf8).map(svgRootAttributes) ?? [:]
            let viewBox = attributes["viewbox"]?
                .split(whereSeparator: { $0.isWhitespace || $0 == "," })
                .map { Double($0) } ?? []
            func fromViewBox(_ index: Int) -> Double? {
                guard viewBox.count == 4, let length = viewBox[index], length > 0 else { return nil }
                return length
            }
            guard let width = attributes["width"].flatMap(absoluteLength) ?? fromViewBox(2),
                  let height = attributes["height"].flatMap(absoluteLength) ?? fromViewBox(3) else {
                throw XCAssetCompilerError.svgDimensionsMissing(asset: asset, filename: filename)
            }
            return (width, height)
        }

        /// Parses the attributes on the root `<svg>` element. Skips XML
        /// declarations, comments, and doctypes that may sit before the root.
        /// Returns a dictionary of attribute-name to attribute-value strings.
        ///
        /// Limitations of this byte-walking parser, all of which are
        /// violations of the SVG-as-XML spec and don't appear in output
        /// from mainstream editors (Sketch, Figma, Adobe Illustrator,
        /// Inkscape):
        /// - Attribute values must be quoted (the spec requires this anyway).
        /// - Bare boolean attributes (`<svg disabled>`) terminate parsing
        ///   of subsequent attributes on the same tag.
        /// If we need stricter handling we'd swap in Foundation's
        /// `XMLParser` (cross-platform via swift-corelibs-foundation on
        /// Linux).
        private static func svgRootAttributes(_ text: String) -> [String: String] {
            // Locate the root `<svg` ensuring the next char is one of
            // space/>/`/`:` so we don't match `<svgfoo>` or `<svg` inside
            // a comment that happens to share the prefix. Iterate matches
            // in case the first is a comment-bound false positive.
            var searchRange = text.startIndex..<text.endIndex
            var openEnd: String.Index?
            while let candidate = text.range(of: "<svg", options: [.caseInsensitive], range: searchRange) {
                if candidate.upperBound == text.endIndex {
                    break
                }
                let next = text[candidate.upperBound]
                if next.isWhitespace || next == ">" || next == "/" || next == ":" {
                    openEnd = candidate.upperBound
                    break
                }
                searchRange = candidate.upperBound..<text.endIndex
            }
            guard let openEnd else { return [:] }
            // Tag body runs from openEnd to the next ">". Within that range
            // we extract key="value" pairs.
            let tail = text[openEnd...]
            guard let closeIndex = tail.firstIndex(of: ">") else { return [:] }
            let body = tail[..<closeIndex]
            var out: [String: String] = [:]
            var i = body.startIndex
            while i < body.endIndex {
                while i < body.endIndex, body[i].isWhitespace { i = body.index(after: i) }
                let nameStart = i
                while i < body.endIndex, body[i] != "=", !body[i].isWhitespace { i = body.index(after: i) }
                let name = String(body[nameStart..<i]).lowercased()
                while i < body.endIndex, body[i] != "\"", body[i] != "'" { i = body.index(after: i) }
                guard i < body.endIndex else { break }
                let quote = body[i]
                i = body.index(after: i)
                let valueStart = i
                while i < body.endIndex, body[i] != quote { i = body.index(after: i) }
                guard i < body.endIndex else { break }
                let value = String(body[valueStart..<i])
                i = body.index(after: i)
                if !name.isEmpty { out[name] = value }
            }
            return out
        }

        /// Parses a number with an optional unit. Returns `nil` for
        /// percentages and anything that isn't a positive length.
        private static func absoluteLength(_ raw: String) -> Double? {
            let length = raw.trimmingCharacters(in: .whitespaces).lowercased()
            let unit = String(length.reversed().prefix(while: \.isLetter).reversed())
            guard let number = Double(length.dropLast(unit.count)), number > 0, number.isFinite else { return nil }
            switch unit {
            case "in": return number * 72
            case "cm": return number * 72 / 2.54
            case "mm": return number * 72 / 25.4
            default: return number
            }
        }
    }
}
