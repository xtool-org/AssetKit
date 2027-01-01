import Foundation
import PNG

/// Builds small `.xcassets` catalogs on disk for tests.
enum TestCatalog {
    static func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TestCatalog-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Writes a catalog with an sRGB color set per name in `colors`, and an
    /// app icon set (a single iPhone 60x60@2x icon) per name in `appIcons`.
    static func make(at url: URL, colors: [String], appIcons: [String] = []) throws {
        let fm = FileManager.default
        let info = #"{ "info": { "version": 1, "author": "xcode" } }"#
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(info.utf8).write(to: url.appendingPathComponent("Contents.json"))

        for name in colors {
            let dir = url.appendingPathComponent("\(name).colorset")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let json = """
            {
              "colors": [{
                "idiom": "universal",
                "color": {
                  "color-space": "srgb",
                  "components": { "red": "0.5", "green": "0.25", "blue": "1.000", "alpha": "1.000" }
                }
              }],
              "info": { "version": 1, "author": "xcode" }
            }
            """
            try Data(json.utf8).write(to: dir.appendingPathComponent("Contents.json"))
        }

        for name in appIcons {
            let dir = url.appendingPathComponent("\(name).appiconset")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try png(size: 120).write(to: dir.appendingPathComponent("Icon-60@2x.png"))
            let json = """
            {
              "images": [
                { "idiom": "iphone", "size": "60x60", "scale": "2x", "filename": "Icon-60@2x.png" }
              ],
              "info": { "version": 1, "author": "xcode" }
            }
            """
            try Data(json.utf8).write(to: dir.appendingPathComponent("Contents.json"))
        }
    }

    struct IconEntry {
        /// The entry's Contents.json keys, other than its file name.
        var json: String
        var pixels: Int
    }

    /// Adds an app icon set named "AppIcon" to the catalog at `url`, with a
    /// solid icon per entry.
    static func makeAppIcon(in url: URL, entries: [IconEntry]) throws {
        let dir = url.appendingPathComponent("AppIcon.appiconset")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var images: [String] = []
        for (index, entry) in entries.enumerated() {
            try png(size: entry.pixels).write(to: dir.appendingPathComponent("\(index).png"))
            images.append(#"{ "filename": "\#(index).png", \#(entry.json) }"#)
        }
        let json = #"{ "images": [\#(images.joined(separator: ","))], "info": { "version": 1, "author": "xcode" } }"#
        try Data(json.utf8).write(to: dir.appendingPathComponent("Contents.json"))
    }

    /// A solid, opaque square PNG.
    static func png(size: Int) throws -> Data {
        let pixel = PNG.RGBA<UInt8>(10, 20, 30, 255)
        let image = PNG.Image(
            packing: [PNG.RGBA<UInt8>](repeating: pixel, count: size * size),
            size: (x: size, y: size),
            layout: PNG.Layout(format: .rgba8(palette: [], fill: nil))
        )
        var stream = MemoryBytestreamDestination()
        try image.compress(stream: &stream)
        return Data(stream.bytes)
    }
}
