import Foundation

/// How actool turns asset and namespace names into Swift and Objective-C
/// identifiers.
enum AssetSymbolNaming {
    /// Splits a name into words. Anything other than letters and digits
    /// separates words; within a run, words also break at lower→upper
    /// ("myColor"), before the last capital of an acronym followed by a
    /// lowercase letter ("HTTPServer" → HTTP, Server), and between letters
    /// and digits ("ABC123" → ABC, 123).
    static func words(_ name: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []
        let chars = Array(name)
        func flush() {
            if !current.isEmpty { words.append(String(current)) }
            current = []
        }
        for (i, c) in chars.enumerated() {
            guard c.isLetter || c.isNumber else {
                flush()
                continue
            }
            if let prev = current.last {
                let next = i + 1 < chars.count ? chars[i + 1] : nil
                let breaks =
                    (prev.isLowercase && c.isUppercase)
                    || (prev.isUppercase && c.isUppercase && next?.isLowercase == true)
                    || (prev.isLetter && c.isNumber)
                    || (prev.isNumber && c.isLetter)
                if breaks { flush() }
            }
            current.append(c)
        }
        flush()
        return words
    }

    /// The Swift identifier for an asset, from the last component of its name.
    /// Empty if the name has no letters or digits.
    static func swiftSymbol(leaf: String) -> String {
        let words = strippingSuffix(words(leaf))
        guard !words.isEmpty else { return "" }
        let symbol: String
        if words.allSatisfy(isUncased) {
            symbol = words.joined(separator: "_")
        } else {
            let first = isUncased(words[0]) ? words[0].lowercased() : lowercasingFirst(words[0])
            symbol = first + words.dropFirst().map(uppercasingFirst).joined()
        }
        return escape(prefixingDigit(symbol))
    }

    /// The Swift enum name for a namespace folder. Empty if the name has no
    /// letters or digits.
    static func namespaceSymbol(_ name: String) -> String {
        let words = strippingSuffix(words(name))
        guard !words.isEmpty else { return "" }
        let symbol: String
        if words.allSatisfy(isUncased) {
            symbol = words.joined(separator: "_")
        } else {
            symbol = words.map(uppercasingFirst).joined()
        }
        return escape(prefixingDigit(symbol))
    }

    /// The Objective-C identifier suffix (after `ACColorName`/`ACImageName`)
    /// for a name, which may include namespace components. Non-ASCII
    /// characters are dropped, so this may be empty.
    static func objcSymbol(_ name: String) -> String {
        let words = name.split(separator: "/", omittingEmptySubsequences: false).flatMap { words(String($0)) }
        let symbol: String
        if words.count > 1, words.allSatisfy(isUncased) {
            symbol = "_" + words.joined(separator: "_")
        } else {
            symbol = words.map(uppercasingFirst).joined()
        }
        return String(String.UnicodeScalarView(symbol.unicodeScalars.filter(\.isASCII)))
    }

    /// Drops trailing "Color"/"Image" words, keeping at least one word.
    private static func strippingSuffix(_ words: [String]) -> [String] {
        var words = words
        while words.count > 1, ["color", "image"].contains(words[words.count - 1].lowercased()) {
            words.removeLast()
        }
        return words
    }

    private static func isUncased(_ word: String) -> Bool {
        !word.contains(where: \.isLowercase)
    }

    private static func lowercasingFirst(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.lowercased() + word.dropFirst()
    }

    private static func uppercasingFirst(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }

    private static func prefixingDigit(_ symbol: String) -> String {
        symbol.first?.isNumber == true ? "_" + symbol : symbol
    }

    private static func escape(_ symbol: String) -> String {
        AssetSymbolNames.keywords.contains(symbol) ? "`\(symbol)`" : symbol
    }

    /// The identifier without backticks.
    static func unescaped(_ symbol: String) -> String {
        symbol.hasPrefix("`") ? String(symbol.dropFirst().dropLast()) : symbol
    }
}
