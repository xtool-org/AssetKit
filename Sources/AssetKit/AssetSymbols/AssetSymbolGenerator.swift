import Foundation

/// Generates the asset symbol files Xcode builds alongside an asset catalog:
/// `GeneratedAssetSymbols.swift` (`ColorResource`/`ImageResource` members,
/// plus optional UIKit/AppKit/SwiftUI conveniences),
/// `GeneratedAssetSymbols.h` (Objective-C name constants) and
/// `GeneratedAssetSymbols-Index.plist` (used by Xcode's indexer).
///
/// The output matches actool 27.3 byte for byte, including its naming rules
/// and the `#warning`s it emits for names that don't make usable symbols.
struct AssetSymbolGenerator: Sendable {
    enum Framework: String, CaseIterable, Sendable {
        case appKit = "AppKit"
        case uiKit = "UIKit"
        case swiftUI = "SwiftUI"
    }

    struct Options: Sendable {
        /// Written to the header as `ACBundleID`.
        var bundleIdentifier = ""
        /// Frameworks to generate conveniences (and imports) for.
        var frameworks: [Framework] = Framework.allCases
        /// Whether to generate UIKit/AppKit/SwiftUI conveniences in Swift.
        var generatesExtensions = true
        /// Whether to declare `ColorResource`/`ImageResource` in the
        /// generated file, for deployment targets older than iOS 17.
        var backwardsDeployment = false
        /// Whether to emit `#warning`s for names that can't be used.
        var emitsWarnings = true
    }

    enum Kind: Sendable {
        case color, image

        var word: String {
            switch self {
            case .color: "color"
            case .image: "image"
            }
        }
    }

    struct Asset: Sendable {
        /// The name, including namespaces, like "Icons/Star".
        var name: String
        var catalog: URL
        /// The asset's path relative to the catalog, like "./Icons/Star.imageset".
        var relativePath: String

        var leaf: String {
            name.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? name
        }
    }

    var options: Options
    private let colors: [Asset]
    private let images: [Asset]

    /// Assets with the same name in several catalogs are merged, the first
    /// one winning.
    init(catalogs: [LoadedCatalog], options: Options) {
        func unique(_ assets: [Asset]) -> [Asset] {
            var seen: Set<String> = []
            return assets.filter { seen.insert($0.name).inserted }
        }
        colors = unique(catalogs.flatMap { catalog in
            catalog.colorSets.map { Asset(name: $0.name, catalog: catalog.url, relativePath: "./" + $0.relativePath) }
        })
        images = unique(catalogs.flatMap { catalog in
            catalog.imageSets.map { Asset(name: $0.name, catalog: catalog.url, relativePath: "./" + $0.relativePath) }
        })
        self.options = options
    }

    private func assets(_ kind: Kind) -> [Asset] {
        switch kind {
        case .color: colors
        case .image: images
        }
    }

    // MARK: - Objective-C and index

    /// The order of the header and the index: by the last name component,
    /// ignoring diacritics.
    private func sortedForIndex(_ kind: Kind) -> [Asset] {
        assets(kind)
            .map { (key: $0.leaf.folding(options: .diacriticInsensitive, locale: nil), asset: $0) }
            .sorted { lhs, rhs in
                if lhs.key != rhs.key { return lhs.key < rhs.key }
                if lhs.asset.leaf != rhs.asset.leaf { return lhs.asset.leaf < rhs.asset.leaf }
                return lhs.asset.name < rhs.asset.name
            }
            .map(\.asset)
    }

    private static func objcPrefix(_ kind: Kind) -> String {
        switch kind {
        case .color: "ACColorName"
        case .image: "ACImageName"
        }
    }

    func objcHeader() -> String {
        var out = """
            #import <Foundation/Foundation.h>

            #if __has_attribute(swift_private)
            #define AC_SWIFT_PRIVATE __attribute__((swift_private))
            #else
            #define AC_SWIFT_PRIVATE
            #endif


            """
        // actool only writes the bundle ID when there are colors.
        if !colors.isEmpty {
            out += """
                /// The resource bundle ID.
                static NSString * const ACBundleID AC_SWIFT_PRIVATE = @"\(Self.escaped(options.bundleIdentifier))";


                """
        }
        for kind in [Kind.color, .image] {
            var seen: Set<String> = []
            for asset in sortedForIndex(kind) {
                let symbol = Self.objcPrefix(kind) + AssetSymbolNaming.objcSymbol(asset.name)
                let warning: String
                if symbol == Self.objcPrefix(kind) {
                    warning = "resolves to an empty symbol"
                } else if !seen.insert(symbol).inserted {
                    warning = "resolves to the symbol \"\(symbol)\" which already exists"
                } else {
                    out += """
                        /// The "\(Self.escaped(asset.name))" asset catalog \(kind.word) resource.
                        static NSString * const \(symbol) AC_SWIFT_PRIVATE = @"\(Self.escaped(asset.name))";


                        """
                    continue
                }
                if options.emitsWarnings {
                    out += """
                        #warning The "\(Self.escaped(asset.name))" \(kind.word) asset name \(warning). Try renaming the asset.


                        """
                }
            }
        }
        out += "#undef AC_SWIFT_PRIVATE\n"
        return out
    }

    func index() throws -> Data {
        func entries(_ kind: Kind) -> [[String: String]] {
            sortedForIndex(kind).compactMap { asset in
                let swiftSymbol = AssetSymbolNaming.swiftSymbol(leaf: asset.leaf)
                guard !swiftSymbol.isEmpty else { return nil }
                var entry = [
                    "catalogPath": asset.catalog.path,
                    "relativePath": asset.relativePath,
                    "swiftSymbol": swiftSymbol,
                ]
                let objcSymbol = AssetSymbolNaming.objcSymbol(asset.leaf)
                if !objcSymbol.isEmpty {
                    entry["objcSymbol"] = Self.objcPrefix(kind) + objcSymbol
                }
                return entry
            }
        }
        let plist: [String: Any] = [
            "colors": entries(.color),
            "images": entries(.image),
            "symbols": [Any](),
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    // MARK: - Symbol tree

    /// Names are escaped for string literals: actool escapes them even in
    /// comments.
    private enum Node {
        case asset(name: String, symbol: String)
        case namespace(name: String, symbol: String, children: [Node])
        case warning(String)
        /// Unlike asset warnings, these are repeated in each extension.
        case namespaceWarning(String)
    }

    private final class Folder {
        var assets: [String: Asset] = [:]
        var folders: [String: Folder] = [:]
    }

    /// Lays out one kind's Swift symbols, in actool's order, with the
    /// warnings for names that don't work.
    private func tree(_ kind: Kind) -> [Node] {
        let root = Folder()
        for asset in assets(kind) {
            var folder = root
            let components = asset.name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            for component in components.dropLast() {
                if let existing = folder.folders[component] {
                    folder = existing
                } else {
                    let new = Folder()
                    folder.folders[component] = new
                    folder = new
                }
            }
            folder.assets[components[components.count - 1]] = asset
        }

        func nodes(_ folder: Folder, path: String) -> [Node] {
            enum Entry {
                case asset(Asset)
                case folder(String, Folder)
            }
            // An asset with the same name as a namespace is left out.
            let entries: [(key: String, entry: Entry)] =
                folder.assets.filter { folder.folders[$0.key] == nil }.map { ($0.key, .asset($0.value)) }
                + folder.folders.map { ($0.key, .folder($0.key, $0.value)) }

            var symbols: Set<String> = []
            var namespaceSymbols: Set<String> = []
            var result: [Node] = []
            for (key, entry) in entries.sorted(by: { $0.key < $1.key }) {
                switch entry {
                case .asset(let asset):
                    let name = Self.escaped(asset.name)
                    let symbol = AssetSymbolNaming.swiftSymbol(leaf: key)
                    if symbol.isEmpty {
                        result.append(.warning(
                            "The \\\"\(name)\\\" \(kind.word) asset name resolves to an empty symbol. "
                                + "Try renaming the asset."
                        ))
                    } else if !symbols.insert(symbol).inserted {
                        result.append(.warning(
                            "The \\\"\(name)\\\" \(kind.word) asset name resolves to the symbol "
                                + "\\\"\(AssetSymbolNaming.unescaped(symbol))\\\" which already exists. "
                                + "Try renaming the asset."
                        ))
                    } else {
                        result.append(.asset(name: name, symbol: symbol))
                    }
                case .folder(let name, let child):
                    let fullName = path + name
                    let literal = Self.escaped(fullName)
                    let symbol = AssetSymbolNaming.namespaceSymbol(name)
                    if symbol.isEmpty {
                        result.append(.namespaceWarning(
                            "The \\\"\(literal)\\\" namespace resolves to an empty symbol. "
                                + "Try renaming the namespace."
                        ))
                    } else if !namespaceSymbols.insert(symbol).inserted {
                        result.append(.namespaceWarning(
                            "The \\\"\(literal)\\\" namespace resolves to the symbol "
                                + "\\\"\(AssetSymbolNaming.unescaped(symbol))\\\" which already exists. "
                                + "Try renaming the namespace."
                        ))
                    } else {
                        result.append(.namespace(
                            name: literal,
                            symbol: symbol,
                            children: nodes(child, path: fullName + "/")
                        ))
                    }
                }
            }
            return result
        }
        return nodes(root, path: "")
    }

    // MARK: - Swift

    /// The generated Swift source.
    func swiftSource() -> String {
        var out = SwiftWriter()
        let backwards = options.backwardsDeployment
        let frameworks = Framework.allCases.filter(options.frameworks.contains)
        let colorTree = tree(.color)
        let imageTree = tree(.image)

        out.line("import Foundation")
        if options.generatesExtensions || backwards {
            for framework in frameworks {
                out.line("#if canImport(\(framework.rawValue))")
                out.line("import \(framework.rawValue)")
                out.line("#endif")
            }
        }
        out.line("#if canImport(DeveloperToolsSupport)")
        out.line("import DeveloperToolsSupport")
        out.line("#endif")
        out.line()
        out.line("#if SWIFT_PACKAGE")
        out.line("private let resourceBundle = Foundation.Bundle.module")
        out.line("#else")
        out.line("private class ResourceBundleClass {}")
        out.line("private let resourceBundle = Foundation.Bundle(for: ResourceBundleClass.self)")
        out.line("#endif")
        out.line()

        for (kind, tree) in [(Kind.color, colorTree), (.image, imageTree)] {
            let type = resourceType(kind)
            out.line("// MARK: - \(kind == .color ? "Color" : "Image") Symbols -")
            out.line()
            out.line("@available(\(resourceAvailability(kind)))")
            out.line("extension \(type) {")
            out.line()
            writeResources(tree, kind: kind, type: type, indent: 1, to: &out)
            out.line("}")
            out.line()
        }

        if options.generatesExtensions {
            writeExtensions(colors: colorTree, images: imageTree, frameworks: frameworks, to: &out)
            writeThinnableSupport(frameworks: frameworks, to: &out)
        }

        if backwards {
            writeBackwardsDeploymentSupport(frameworks: frameworks, to: &out)
        }
        return out.text
    }

    private func resourceType(_ kind: Kind) -> String {
        let name = kind == .color ? "ColorResource" : "ImageResource"
        return options.backwardsDeployment ? name : "DeveloperToolsSupport.\(name)"
    }

    private func resourceAvailability(_ kind: Kind) -> String {
        guard options.backwardsDeployment else { return "iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *" }
        return kind == .color ? "iOS 11.0, macOS 10.13, tvOS 11.0, *" : "iOS 11.0, macOS 10.7, tvOS 11.0, *"
    }

    private func availability(_ framework: Framework, _ kind: Kind) -> String {
        let backwards = options.backwardsDeployment
        switch framework {
        case .appKit:
            guard backwards else { return "macOS 14.0, *" }
            return kind == .color ? "macOS 10.13, *" : "macOS 10.7, *"
        case .uiKit:
            return backwards ? "iOS 11.0, tvOS 11.0, *" : "iOS 17.0, tvOS 17.0, *"
        case .swiftUI:
            return backwards
                ? "iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *"
                : "iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *"
        }
    }

    private func writeWarning(_ message: String, indent: Int, to out: inout SwiftWriter) {
        guard options.emitsWarnings else { return }
        out.line("#warning(\"\(message)\")", indent: indent)
        out.line()
    }

    private func writeResources(_ nodes: [Node], kind: Kind, type: String, indent: Int, to out: inout SwiftWriter) {
        for node in nodes {
            switch node {
            case .asset(let name, let symbol):
                out.line("/// The \"\(name)\" asset catalog \(kind.word) resource.", indent: indent)
                out.line(
                    "static let \(symbol) = \(type)(name: \"\(name)\", bundle: resourceBundle)",
                    indent: indent
                )
                out.line()
            case .namespace(let name, let symbol, let children):
                out.line("/// The \"\(name)\" asset catalog resource namespace.", indent: indent)
                out.line("enum \(symbol) {", indent: indent)
                out.line()
                writeResources(children, kind: kind, type: type, indent: indent + 1, to: &out)
                out.line("}", indent: indent)
                out.line()
            case .warning(let message), .namespaceWarning(let message):
                writeWarning(message, indent: indent, to: &out)
            }
        }
    }

    // MARK: Extensions

    private struct ExtensionStyle {
        /// The extended type, like "UIKit.UIColor".
        var type: String
        /// The name used in conflict warnings, like "UIColor".
        var conflictName: String
        var conflicts: Set<String>
        /// The `#if` guarding the initializer call, if any.
        var condition: String?
    }

    private func extensionStyle(_ framework: Framework, _ kind: Kind) -> ExtensionStyle {
        switch (framework, kind) {
        case (.appKit, .color):
            ExtensionStyle(
                type: "AppKit.NSColor", conflictName: "NSColor",
                conflicts: AssetSymbolNames.nsColorConflicts, condition: "!targetEnvironment(macCatalyst)"
            )
        case (.appKit, .image):
            ExtensionStyle(
                type: "AppKit.NSImage", conflictName: "NSImage",
                conflicts: AssetSymbolNames.nsImageConflicts, condition: "!targetEnvironment(macCatalyst)"
            )
        case (.uiKit, .color):
            ExtensionStyle(
                type: "UIKit.UIColor", conflictName: "UIColor",
                conflicts: AssetSymbolNames.uiColorConflicts, condition: "!os(watchOS)"
            )
        case (.uiKit, .image):
            ExtensionStyle(
                type: "UIKit.UIImage", conflictName: "UIImage",
                conflicts: AssetSymbolNames.uiImageConflicts, condition: "!os(watchOS)"
            )
        case (.swiftUI, _):
            ExtensionStyle(
                type: "SwiftUI.Color", conflictName: "Color",
                conflicts: AssetSymbolNames.colorConflicts, condition: nil
            )
        }
    }

    private func frameworkAttributes(_ framework: Framework, _ kind: Kind) -> [String] {
        switch framework {
        case .appKit: ["@available(\(availability(framework, kind)))", "@available(macCatalyst, unavailable)"]
        case .uiKit: ["@available(\(availability(framework, kind)))", "@available(watchOS, unavailable)"]
        case .swiftUI: ["@available(\(availability(framework, kind)))"]
        }
    }

    private func writeExtensions(colors: [Node], images: [Node], frameworks: [Framework], to out: inout SwiftWriter) {
        for (kind, tree) in [(Kind.color, colors), (.image, images)] {
            out.line("// MARK: - \(kind == .color ? "Color" : "Image") Symbol Extensions -")
            out.line()
            for framework in frameworks {
                // SwiftUI has no image conveniences: `Image(.name)` already works.
                if framework == .swiftUI, kind == .image { continue }
                let style = extensionStyle(framework, kind)
                out.line("#if canImport(\(framework.rawValue))")
                for attribute in frameworkAttributes(framework, kind) { out.line(attribute) }
                out.line("extension \(style.type) {")
                out.line()
                writeExtensionMembers(tree, kind: kind, style: style, path: [], warnConflicts: true, to: &out)
                out.line("}")
                if framework == .swiftUI {
                    // Lets `.foregroundStyle(.name)` work for top-level colors.
                    let topLevel = tree.filter {
                        if case .asset = $0 { return true } else { return false }
                    }
                    out.line()
                    for attribute in frameworkAttributes(framework, kind) { out.line(attribute) }
                    out.line("extension SwiftUI.ShapeStyle where Self == SwiftUI.Color {")
                    out.line()
                    writeExtensionMembers(topLevel, kind: kind, style: style, path: [], warnConflicts: false, to: &out)
                    out.line("}")
                }
                out.line("#endif")
                out.line()
            }
        }
    }

    private func writeExtensionMembers(
        _ nodes: [Node],
        kind: Kind,
        style: ExtensionStyle,
        path: [String],
        warnConflicts: Bool,
        to out: inout SwiftWriter
    ) {
        let indent = path.count + 1
        for node in nodes {
            switch node {
            case .asset(let name, let symbol):
                if path.isEmpty, style.conflicts.contains(AssetSymbolNaming.unescaped(symbol)) {
                    if warnConflicts {
                        writeWarning(
                            "The \\\"\(name)\\\" \(kind.word) asset name resolves to a conflicting "
                                + "\(style.conflictName) symbol \\\"\(AssetSymbolNaming.unescaped(symbol))\\\". "
                                + "Try renaming the asset.",
                            indent: indent,
                            to: &out
                        )
                    }
                    continue
                }
                let reference = "." + (path + [symbol]).joined(separator: ".")
                out.line("/// The \"\(name)\" asset catalog \(kind.word).", indent: indent)
                if let condition = style.condition {
                    out.line("static var \(symbol): \(style.type) {", indent: indent)
                    out.line("#if \(condition)")
                    out.line(".init(resource: \(reference))", indent: indent + 1)
                    out.line("#else")
                    out.line(".init()", indent: indent + 1)
                    out.line("#endif")
                    out.line("}", indent: indent)
                } else {
                    out.line("static var \(symbol): \(style.type) { .init(\(reference)) }", indent: indent)
                }
                out.line()
            case .namespace(let name, let symbol, let children):
                out.line("/// The \"\(name)\" asset catalog resource namespace.", indent: indent)
                out.line("enum \(symbol) {", indent: indent)
                out.line()
                writeExtensionMembers(
                    children, kind: kind, style: style, path: path + [symbol], warnConflicts: warnConflicts, to: &out
                )
                out.line("}", indent: indent)
                out.line()
            case .namespaceWarning(let message):
                writeWarning(message, indent: indent, to: &out)
            case .warning:
                // Asset warnings are only reported in the resource section.
                break
            }
        }
    }

    // MARK: Thinnable asset support

    private func writeThinnableSupport(frameworks: [Framework], to out: inout SwiftWriter) {
        out.line("// MARK: - Thinnable Asset Support -")
        out.line()
        for kind in [Kind.color, .image] {
            let type = resourceType(kind)
            out.line("@available(\(resourceAvailability(kind)))")
            out.line("@available(watchOS, unavailable)")
            out.line("extension \(type) {")
            out.line()
            out.line("private init?(thinnableName: Swift.String, bundle: Foundation.Bundle) {", indent: 1)
            let checks: [(condition: String, check: String)] = frameworks.compactMap { framework in
                switch (framework, kind) {
                case (.appKit, .color):
                    ("canImport(AppKit) && os(macOS)",
                     "AppKit.NSColor(named: NSColor.Name(thinnableName), bundle: bundle) != nil")
                case (.appKit, .image):
                    ("canImport(AppKit) && os(macOS)", "bundle.image(forResource: NSImage.Name(thinnableName)) != nil")
                case (.uiKit, .color):
                    ("canImport(UIKit) && !os(watchOS)",
                     "UIKit.UIColor(named: thinnableName, in: bundle, compatibleWith: nil) != nil")
                case (.uiKit, .image):
                    ("canImport(UIKit) && !os(watchOS)",
                     "UIKit.UIImage(named: thinnableName, in: bundle, compatibleWith: nil) != nil")
                case (.swiftUI, _):
                    nil
                }
            }
            for (i, check) in checks.enumerated() {
                out.line("#\(i == 0 ? "if" : "elseif") \(check.condition)")
                out.line("if \(check.check) {", indent: 2)
                out.line("self.init(name: thinnableName, bundle: bundle)", indent: 3)
                out.line("} else {", indent: 2)
                out.line("return nil", indent: 3)
                out.line("}", indent: 2)
            }
            if !checks.isEmpty { out.line("#else") }
            out.line("return nil", indent: 2)
            if !checks.isEmpty { out.line("#endif") }
            out.line("}", indent: 1)
            out.line()
            out.line("}")
            out.line()

            for framework in frameworks {
                if framework == .swiftUI, kind == .image { continue }
                // actool leaves the AppKit one out when there are no assets of this kind.
                if framework == .appKit, assets(kind).isEmpty { continue }
                let style = extensionStyle(framework, kind)
                out.line("#if canImport(\(framework.rawValue))")
                let types = framework == .swiftUI
                    ? [style.type, "SwiftUI.ShapeStyle where Self == SwiftUI.Color"]
                    : [style.type]
                for (i, extendedType) in types.enumerated() {
                    if i > 0 { out.line() }
                    for attribute in frameworkAttributes(framework, kind) { out.line(attribute) }
                    out.line("extension \(extendedType) {")
                    out.line()
                    if let condition = style.condition {
                        out.line("private convenience init?(thinnableResource: \(type)?) {", indent: 1)
                        out.line("#if \(condition)")
                        writeThinnableBody(initializer: "self.init(resource: resource)", to: &out)
                        out.line("#else")
                        out.line("return nil", indent: 2)
                        out.line("#endif")
                    } else {
                        out.line("private init?(thinnableResource: \(type)?) {", indent: 1)
                        writeThinnableBody(initializer: "self.init(resource)", to: &out)
                    }
                    out.line("}", indent: 1)
                    out.line()
                    out.line("}")
                }
                out.line("#endif")
                out.line()
            }
        }
    }

    private func writeThinnableBody(initializer: String, to out: inout SwiftWriter) {
        out.line("if let resource = thinnableResource {", indent: 2)
        out.line(initializer, indent: 3)
        out.line("} else {", indent: 2)
        out.line("return nil", indent: 3)
        out.line("}", indent: 2)
    }

    // MARK: Backwards deployment

    private func writeBackwardsDeploymentSupport(frameworks: [Framework], to out: inout SwiftWriter) {
        var blocks = [
            """
            // MARK: - Backwards Deployment Support -
            """,
            """
            /// A color resource.
            struct ColorResource: Swift.Hashable, Swift.Sendable {

                /// An asset catalog color resource name.
                fileprivate let name: Swift.String

                /// An asset catalog color resource bundle.
                fileprivate let bundle: Foundation.Bundle

                /// Initialize a `ColorResource` with `name` and `bundle`.
                init(name: Swift.String, bundle: Foundation.Bundle) {
                    self.name = name
                    self.bundle = bundle
                }

            }
            """,
            """
            /// An image resource.
            struct ImageResource: Swift.Hashable, Swift.Sendable {

                /// An asset catalog image resource name.
                fileprivate let name: Swift.String

                /// An asset catalog image resource bundle.
                fileprivate let bundle: Foundation.Bundle

                /// Initialize an `ImageResource` with `name` and `bundle`.
                init(name: Swift.String, bundle: Foundation.Bundle) {
                    self.name = name
                    self.bundle = bundle
                }

            }
            """,
        ]
        for framework in frameworks {
            switch framework {
            case .appKit:
                blocks.append("""
                    #if canImport(AppKit)
                    @available(macOS 10.13, *)
                    @available(macCatalyst, unavailable)
                    extension AppKit.NSColor {

                        /// Initialize a `NSColor` with a color resource.
                        convenience init(resource: ColorResource) {
                            self.init(named: NSColor.Name(resource.name), bundle: resource.bundle)!
                        }

                    }

                    protocol _ACResourceInitProtocol {}
                    extension AppKit.NSImage: _ACResourceInitProtocol {}

                    @available(macOS 10.7, *)
                    @available(macCatalyst, unavailable)
                    extension _ACResourceInitProtocol {

                        /// Initialize a `NSImage` with an image resource.
                        init(resource: ImageResource) {
                            self = resource.bundle.image(forResource: NSImage.Name(resource.name))! as! Self
                        }

                    }
                    #endif
                    """)
            case .uiKit:
                blocks.append("""
                    #if canImport(UIKit)
                    @available(iOS 11.0, tvOS 11.0, *)
                    @available(watchOS, unavailable)
                    extension UIKit.UIColor {

                        /// Initialize a `UIColor` with a color resource.
                        convenience init(resource: ColorResource) {
                    #if !os(watchOS)
                            self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!
                    #else
                            self.init()
                    #endif
                        }

                    }

                    @available(iOS 11.0, tvOS 11.0, *)
                    @available(watchOS, unavailable)
                    extension UIKit.UIImage {

                        /// Initialize a `UIImage` with an image resource.
                        convenience init(resource: ImageResource) {
                    #if !os(watchOS)
                            self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!
                    #else
                            self.init()
                    #endif
                        }

                    }
                    #endif
                    """)
            case .swiftUI:
                blocks.append("""
                    #if canImport(SwiftUI)
                    @available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
                    extension SwiftUI.Color {

                        /// Initialize a `Color` with a color resource.
                        init(_ resource: ColorResource) {
                            self.init(resource.name, bundle: resource.bundle)
                        }

                    }

                    @available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
                    extension SwiftUI.Image {

                        /// Initialize an `Image` with an image resource.
                        init(_ resource: ImageResource) {
                            self.init(resource.name, bundle: resource.bundle)
                        }

                    }
                    #endif
                    """)
            }
        }
        // Unlike the rest of the file, this section has no trailing newline.
        out.text += blocks.joined(separator: "\n\n")
    }

    // MARK: - Escaping

    /// Escapes a string for a Swift or Objective-C string literal.
    private static func escaped(_ string: String) -> String {
        string.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

private struct SwiftWriter {
    var text = ""

    mutating func line(_ line: String = "", indent: Int = 0) {
        if !line.isEmpty {
            text += String(repeating: "    ", count: indent) + line
        }
        text += "\n"
    }
}
