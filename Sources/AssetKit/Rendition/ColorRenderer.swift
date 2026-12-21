import Foundation

enum ColorRenderer {
    static func renditions(for set: LoadedColorSet) throws -> [Rendition] {
        var out: [Rendition] = []
        for entry in set.contents.colors {
            guard let color = entry.color else { continue }
            let appearance = Appearance.keyValue(entry.appearances)
            let body: ColorBody
            if let systemName = color.reference {
                // A system color is stored by name, after a fallback color.
                // The fallback is gray: black, or white for dark variants.
                let white: Double = appearance == 1 || appearance == 3 ? 1 : 0
                body = ColorBody(components: [white, 1], colorSpaceID: 0x102, systemName: systemName)
            } else {
                body = ColorBody(components: try color.values(), colorSpaceID: try color.colorSpaceID())
            }
            out.append(Rendition(
                name: set.name,
                idiom: entry.idiom,
                scale: nil,
                appearance: appearance,
                gamut: entry.displayGamut,
                body: .color(body)
            ))
        }
        return out
    }
}
