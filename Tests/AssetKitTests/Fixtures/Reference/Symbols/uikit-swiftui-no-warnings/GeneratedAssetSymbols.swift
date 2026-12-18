import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(SwiftUI)
import SwiftUI
#endif
#if canImport(DeveloperToolsSupport)
import DeveloperToolsSupport
#endif

#if SWIFT_PACKAGE
private let resourceBundle = Foundation.Bundle.module
#else
private class ResourceBundleClass {}
private let resourceBundle = Foundation.Bundle(for: ResourceBundleClass.self)
#endif

// MARK: - Color Symbols -

@available(iOS 11.0, macOS 10.13, tvOS 11.0, *)
extension ColorResource {

    /// The "1stColor" asset catalog color resource.
    static let _1St = ColorResource(name: "1stColor", bundle: resourceBundle)

    /// The "Accent Color" asset catalog color resource.
    static let accent = ColorResource(name: "Accent Color", bundle: resourceBundle)

    /// The "Brand" asset catalog resource namespace.
    enum Brand {

        /// The "Brand/Dark" asset catalog resource namespace.
        enum Dark {

            /// The "Brand/Dark/Shadow" asset catalog color resource.
            static let shadow = ColorResource(name: "Brand/Dark/Shadow", bundle: resourceBundle)

        }

        /// The "Brand/Inner" asset catalog color resource.
        static let inner = ColorResource(name: "Brand/Inner", bundle: resourceBundle)

        /// The "Brand/Primary" asset catalog color resource.
        static let primary = ColorResource(name: "Brand/Primary", bundle: resourceBundle)

    }

    /// The "Gray" asset catalog color resource.
    static let gray = ColorResource(name: "Gray", bundle: resourceBundle)

    /// The "Red Color" asset catalog color resource.
    static let red = ColorResource(name: "Red Color", bundle: resourceBundle)

    /// The "Sys" asset catalog color resource.
    static let sys = ColorResource(name: "Sys", bundle: resourceBundle)

    /// The "default" asset catalog color resource.
    static let `default` = ColorResource(name: "default", bundle: resourceBundle)

    /// The "label" asset catalog color resource.
    static let label = ColorResource(name: "label", bundle: resourceBundle)

    /// The "my_color" asset catalog color resource.
    static let my = ColorResource(name: "my_color", bundle: resourceBundle)

}

// MARK: - Image Symbols -

@available(iOS 11.0, macOS 10.7, tvOS 11.0, *)
extension ImageResource {

    /// The "HTTPServer Image" asset catalog image resource.
    static let httpServer = ImageResource(name: "HTTPServer Image", bundle: resourceBundle)

    /// The "Icons" asset catalog resource namespace.
    enum Icons {

        /// The "Icons/Star" asset catalog image resource.
        static let star = ImageResource(name: "Icons/Star", bundle: resourceBundle)

    }

    /// The "Logo" asset catalog image resource.
    static let logo = ImageResource(name: "Logo", bundle: resourceBundle)

    /// The "checkmark" asset catalog image resource.
    static let checkmark = ImageResource(name: "checkmark", bundle: resourceBundle)

}

// MARK: - Backwards Deployment Support -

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