import Foundation
import Testing
@testable import AssetKit

/// The expectations here are what actool 27.3 does with the same image sets.
@Suite("Vector sources")
struct VectorSourceTests {
    @Test("A PDF without preserves-vector-representation keeps the file at scale 0, next to the bitmaps")
    func plain() async throws {
        let renditions = try await compile([.init("a.pdf", pdf())])
        #expect(renditions.map(Summary.init) == [
            Summary(part: .image, scale: 0, flags: 0x4, file: "a.pdf"),
            Summary(part: .image, scale: 1, flags: 0x14, size: [20, 10], file: "a.pdf"),
            Summary(part: .image, scale: 2, flags: 0x14, size: [40, 20], file: "a.pdf"),
            Summary(part: .image, scale: 3, flags: 0x14, size: [60, 30], file: "a.pdf"),
        ])
    }

    @Test("With preserves-vector-representation, every file is kept in the vector part at its scale")
    func preserved() async throws {
        let files = [File("a.pdf", pdf(), scale: 1), File("b.pdf", pdf(40, 20), scale: 2)]
        let renditions = try await compile(files, properties: #""preserves-vector-representation": true"#)
        #expect(renditions.map(Summary.init) == [
            Summary(part: .vectorSource, scale: 1, flags: 0x4, file: "a.pdf"),
            Summary(part: .vectorSource, scale: 2, flags: 0x4, file: "b.pdf"),
            Summary(part: .image, scale: 1, flags: 0x114, size: [20, 10], file: "a.pdf"),
            Summary(part: .image, scale: 2, flags: 0x114, size: [40, 20], file: "b.pdf"),
            Summary(part: .image, scale: 3, flags: 0x114, size: [60, 30], file: "a.pdf"),
        ])
    }

    @Test("Scales without a file use the 1x one, or else the highest", arguments: [
        ([1, 3], ["c.pdf", "a.pdf", "a.pdf", "c.pdf"]),
        ([2, 3], ["c.pdf", "c.pdf", "b.pdf", "c.pdf"]),
        ([2], ["b.pdf", "b.pdf", "b.pdf", "b.pdf"]),
    ])
    func missingScales(scales: [Int], expected: [String]) async throws {
        let files = scales.map { File(["a.pdf", "b.pdf", "c.pdf"][$0 - 1], pdf(20 * $0, 10 * $0), scale: $0) }
        let summaries = try await compile(files).map(Summary.init)
        #expect(summaries.map(\.file) == expected)
        // A PDF's page is as large as its scale says.
        #expect(summaries.dropFirst().map(\.size) == [[20, 10], [40, 20], [60, 30]])
    }

    @Test("Other files replace the bitmaps at their scale")
    func mixed() async throws {
        let png = try Data(contentsOf: iconFixture)
        let renditions = try await compile(
            [.init("a.pdf", pdf()), .init("b.png", png, scale: 2)],
            properties: #""preserves-vector-representation": true"#
        )
        #expect(renditions.map(Summary.init) == [
            // Also flagged, though it isn't from the vector.
            Summary(part: .image, scale: 2, flags: 0x110, size: [120, 120], file: "b.png"),
            Summary(part: .vectorSource, scale: 1, flags: 0x4, file: "a.pdf"),
            Summary(part: .image, scale: 1, flags: 0x114, size: [20, 10], file: "a.pdf"),
            Summary(part: .image, scale: 3, flags: 0x114, size: [60, 30], file: "a.pdf"),
        ])
    }

    @Test("Each appearance has its own files")
    func appearances() async throws {
        let dark = #""appearances": [{ "appearance": "luminosity", "value": "dark" }]"#
        let renditions = try await compile([.init("a.pdf", pdf()), .init("b.pdf", pdf(), extra: dark)])
        #expect(renditions.map(\.appearance) == [0, 0, 0, 0, 1, 1, 1, 1])
        #expect(renditions.map { Summary($0).file } == ["a.pdf", "a.pdf", "a.pdf", "a.pdf", "b.pdf", "b.pdf", "b.pdf", "b.pdf"])
    }

    @Test("The rendering intent is set on images, not on vector files", arguments: [
        ("template", 0x8), ("original", 0), ("automatic", 0x10),
    ] as [(String, UInt32)])
    func renderingIntent(intent: String, flag: UInt32) async throws {
        let renditions = try await compile([.init("a.pdf", pdf())], properties: #""template-rendering-intent": "\#(intent)""#)
        #expect(renditions.map(\.flags.rawValue) == [0x4, 0x4 | flag, 0x4 | flag, 0x4 | flag])
    }

    @Test("PDF sizes round to the nearest pixel, SVG sizes round up")
    func fractionalSizes() async throws {
        let pdfSizes = try await compile([.init("a.pdf", pdf(10.5, 7.3))]).compactMap { Summary($0).size }
        #expect(pdfSizes == [[11, 7], [21, 15], [32, 22]])
        let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="10.5" height="7.3"/>"#.utf8)
        let svgSizes = try await compile([.init("a.svg", svg)]).compactMap { Summary($0).size }
        #expect(svgSizes == [[11, 8], [21, 15], [32, 22]])
    }

    @Test("A declared scale doesn't divide an SVG's size")
    func scaledSVG() async throws {
        let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"/>"#.utf8)
        let sizes = try await compile([.init("a.svg", svg, scale: 2)]).compactMap { Summary($0).size }
        #expect(sizes == [[20, 10], [40, 20], [60, 30]])
    }

    @Test("PDFs are drawn as premultiplied BGRA")
    func pixels() async throws {
        let renditions = try await compile([.init("a.pdf", pdf())])
        guard case .bitmap(let body) = renditions[1].body else { return #expect(Bool(false)) }
        // The left half is red, the rest is empty.
        #expect(Array(body.pixelsBGRA[0..<4]) == [0, 0, 255, 255])
        #expect(Array(body.pixelsBGRA[(19 * 4)..<(20 * 4)]) == [0, 0, 0, 0])
        #expect(body.colorSpaceID == Gamut.sRGB.colorSpaceID)
    }

    @Test("PDF failures name the asset", arguments: [Data("not a PDF".utf8), pdf(70000, 10)])
    func failures(file: Data) async throws {
        await #expect {
            try await compile([.init("a.pdf", file)])
        } throws: { error in
            guard case XCAssetCompilerError.pdfRasterizationFailed("Icon", "a.pdf", _) = error else { return false }
            return true
        }
    }

    // MARK: - Helpers

    /// A 120x120 PNG.
    private var iconFixture: URL {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)!
            .appendingPathComponent("Test.xcassets/AppIcon.appiconset/icon@2x.png")
    }

    struct File {
        var name: String
        var data: Data
        var scale: Int?
        var extra: String?

        init(_ name: String, _ data: Data, scale: Int? = nil, extra: String? = nil) {
            self.name = name
            self.data = data
            self.scale = scale
            self.extra = extra
        }
    }

    struct Summary: Equatable {
        var part: UInt16
        var scale: UInt16
        var flags: UInt32
        var size: [UInt32]?
        var file: String

        init(part: RenditionKey.Part, scale: UInt16, flags: UInt32, size: [UInt32]? = nil, file: String) {
            self.part = part.rawValue
            self.scale = scale
            self.flags = flags
            self.size = size
            self.file = file
        }

        init(_ rendition: Rendition) {
            let key = RenditionKey(rendition: rendition, identifier: 7)
            part = key.part
            scale = key.scale
            flags = rendition.flags.rawValue
            switch rendition.body {
            case .bitmap(let body):
                size = [body.width, body.height]
                file = body.renditionName
            case .preservedSource(let body):
                file = body.renditionName
            case .color, .multiSize:
                file = ""
            }
        }
    }

    /// The renditions of an image set named `Icon` with `files`.
    private func compile(_ files: [File], properties: String = "") async throws -> [Rendition] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("vector-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in files {
            try file.data.write(to: directory.appendingPathComponent(file.name))
        }
        let images = files.map { file in
            let fields = [
                #""idiom": "universal", "filename": "\#(file.name)""#,
                file.scale.map { #""scale": "\#($0)x""# },
                file.extra,
            ]
            return "{ \(fields.compactMap { $0 }.joined(separator: ", ")) }"
        }.joined(separator: ", ")
        let json = """
        { "images": [\(images)], "info": { "version": 1, "author": "xcode" }, "properties": { \(properties) } }
        """
        let contents = try JSONDecoder().decode(ImageSetContents.self, from: Data(json.utf8))
        let set = LoadedImageSet(name: "Icon", directory: directory, contents: contents)
        return try await ImageRenderer.renditions(for: set, svgRasterizer: StubSVGRasterizer())
    }
}

/// A one-page PDF with a red left half.
private func pdf(_ width: Double = 20, _ height: Double = 10) -> Data {
    let content = "1 0 0 rg 0 0 \(width / 2) \(height) re f"
    let objects = [
        "<</Type/Catalog/Pages 2 0 R>>",
        "<</Type/Pages/Kids[3 0 R]/Count 1>>",
        "<</Type/Page/Parent 2 0 R/MediaBox[0 0 \(width) \(height)]/Contents 4 0 R>>",
        "<</Length \(content.utf8.count)>>stream\n\(content)\nendstream",
    ]
    var file = "%PDF-1.4\n"
    var xref = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
    for (i, object) in objects.enumerated() {
        xref += String(format: "%010d 00000 n \n", file.utf8.count)
        file += "\(i + 1) 0 obj\(object)endobj\n"
    }
    let start = file.utf8.count
    file += "\(xref)trailer<</Size \(objects.count + 1)/Root 1 0 R>>\nstartxref\n\(start)\n%%EOF"
    return Data(file.utf8)
}

private func pdf(_ width: Int, _ height: Int) -> Data {
    pdf(Double(width), Double(height))
}
