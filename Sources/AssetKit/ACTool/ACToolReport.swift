import Foundation

/// What actool prints to stdout: a sequence of `com.apple.actool.*` sections,
/// rendered either as a property list or as human-readable text.
struct ACToolReport: Sendable {
    enum Severity: Sendable {
        case error, warning, notice
    }

    struct Diagnostic: Sendable {
        var severity: Severity
        var message: String
        /// Where the diagnostic is, like actool's
        /// `/path/Assets.xcassets:./Icons/Star.imageset` for one asset.
        /// Defaults to ``ACToolReport/diagnosticLocation``.
        var location: String?
    }

    var diagnostics: [Diagnostic] = []
    /// Absolute paths of the files written, or `nil` if nothing was compiled.
    var outputFiles: [String]?
    var version: (bundleVersion: String, shortBundleVersion: String)?
    var assetTagCombinations: [[String]]?
    /// Path that human-readable diagnostics without their own location are
    /// attributed to (the first input catalog).
    var diagnosticLocation: String?

    var hasErrors: Bool {
        diagnostics.contains { $0.severity == .error }
    }

    mutating func error(_ message: String, location: String? = nil) {
        diagnostics.append(Diagnostic(severity: .error, message: message, location: location))
    }

    /// Reports `error`, at its asset if it's an ``AssetError``.
    mutating func error(_ error: any Error) {
        if let error = error as? AssetError {
            self.error(error.description, location: error.location)
        } else {
            self.error(String(describing: error))
        }
    }

    mutating func warning(_ message: String, location: String? = nil) {
        diagnostics.append(Diagnostic(severity: .warning, message: message, location: location))
    }

    mutating func notice(_ message: String) {
        diagnostics.append(Diagnostic(severity: .notice, message: message))
    }

    func render(_ format: ACToolOutputFormat) -> Data {
        switch format {
        case .humanReadableText:
            return Data(text().utf8)
        case .xml1:
            return plist(format: .xml)
        case .binary1:
            return plist(format: .binary)
        }
    }

    private static let sections: [(Severity, String)] = [
        (.error, "com.apple.actool.errors"),
        (.warning, "com.apple.actool.warnings"),
        (.notice, "com.apple.actool.notices"),
    ]

    private func plist(format: PropertyListSerialization.PropertyListFormat) -> Data {
        var root: [String: Any] = [:]
        if let version {
            root["com.apple.actool.version"] = [
                "bundle-version": version.bundleVersion,
                "short-bundle-version": version.shortBundleVersion,
            ]
        }
        if let assetTagCombinations {
            root["com.apple.actool.asset-tag-combinations"] = assetTagCombinations
        }
        for (severity, key) in Self.sections {
            let messages = diagnostics.filter { $0.severity == severity }.map { ["description": $0.message] }
            if !messages.isEmpty { root[key] = messages }
        }
        if let outputFiles {
            root["com.apple.actool.compilation-results"] = ["output-files": outputFiles]
        }
        // Encoding a dictionary of strings and arrays cannot fail.
        return (try? PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)) ?? Data()
    }

    private func text() -> String {
        var out = ""
        if let version {
            out += "/* com.apple.actool.version */\n"
            out += "bundle-version: \(version.bundleVersion)\n"
            out += "short-bundle-version: \(version.shortBundleVersion)\n"
        }
        if let assetTagCombinations {
            out += "/* com.apple.actool.asset-tag-combinations */\n"
            for tags in assetTagCombinations {
                out += tags.joined(separator: ", ") + "\n"
            }
            out += "\n"
        }
        for (severity, key) in Self.sections {
            let matching = diagnostics.filter { $0.severity == severity }
            guard !matching.isEmpty else { continue }
            out += "/* \(key) */\n"
            let label = switch severity {
            case .error: "error"
            case .warning: "warning"
            case .notice: "note"
            }
            for diagnostic in matching {
                let prefix = (diagnostic.location ?? diagnosticLocation).map { "\($0): " } ?? ""
                // One line per diagnostic, so build systems can parse them.
                let message = diagnostic.message.split(whereSeparator: \.isNewline).joined(separator: " ")
                out += "\(prefix)\(label): \(message)\n"
            }
        }
        if let outputFiles {
            out += "/* com.apple.actool.compilation-results */\n"
            for file in outputFiles {
                out += file + "\n"
            }
            out += "\n"
        }
        return out
    }
}
