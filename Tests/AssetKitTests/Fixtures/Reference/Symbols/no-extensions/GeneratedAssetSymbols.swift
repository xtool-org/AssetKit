import Foundation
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

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension DeveloperToolsSupport.ColorResource {

    #warning("The \"+\" color asset name resolves to an empty symbol. Try renaming the asset.")

    #warning("The \"---\" namespace resolves to an empty symbol. Try renaming the namespace.")

    /// The "1stColor" asset catalog color resource.
    static let _1St = DeveloperToolsSupport.ColorResource(name: "1stColor", bundle: resourceBundle)

    /// The "Accent Color" asset catalog color resource.
    static let accent = DeveloperToolsSupport.ColorResource(name: "Accent Color", bundle: resourceBundle)

    /// The "Brand" asset catalog resource namespace.
    enum Brand {

        /// The "Brand/Dark" asset catalog resource namespace.
        enum Dark {

            /// The "Brand/Dark/Shadow" asset catalog color resource.
            static let shadow = DeveloperToolsSupport.ColorResource(name: "Brand/Dark/Shadow", bundle: resourceBundle)

        }

        /// The "Brand/Inner" asset catalog color resource.
        static let inner = DeveloperToolsSupport.ColorResource(name: "Brand/Inner", bundle: resourceBundle)

        /// The "Brand/Primary" asset catalog color resource.
        static let primary = DeveloperToolsSupport.ColorResource(name: "Brand/Primary", bundle: resourceBundle)

    }

    /// The "Gray" asset catalog color resource.
    static let gray = DeveloperToolsSupport.ColorResource(name: "Gray", bundle: resourceBundle)

    /// The "Red Color" asset catalog color resource.
    static let red = DeveloperToolsSupport.ColorResource(name: "Red Color", bundle: resourceBundle)

    #warning("The \"RedColor\" color asset name resolves to the symbol \"red\" which already exists. Try renaming the asset.")

    /// The "Sys" asset catalog color resource.
    static let sys = DeveloperToolsSupport.ColorResource(name: "Sys", bundle: resourceBundle)

    /// The "default" asset catalog color resource.
    static let `default` = DeveloperToolsSupport.ColorResource(name: "default", bundle: resourceBundle)

    /// The "label" asset catalog color resource.
    static let label = DeveloperToolsSupport.ColorResource(name: "label", bundle: resourceBundle)

    /// The "my_color" asset catalog color resource.
    static let my = DeveloperToolsSupport.ColorResource(name: "my_color", bundle: resourceBundle)

}

// MARK: - Image Symbols -

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension DeveloperToolsSupport.ImageResource {

    /// The "HTTPServer Image" asset catalog image resource.
    static let httpServer = DeveloperToolsSupport.ImageResource(name: "HTTPServer Image", bundle: resourceBundle)

    /// The "Icons" asset catalog resource namespace.
    enum Icons {

        /// The "Icons/Star" asset catalog image resource.
        static let star = DeveloperToolsSupport.ImageResource(name: "Icons/Star", bundle: resourceBundle)

    }

    /// The "Logo" asset catalog image resource.
    static let logo = DeveloperToolsSupport.ImageResource(name: "Logo", bundle: resourceBundle)

    /// The "checkmark" asset catalog image resource.
    static let checkmark = DeveloperToolsSupport.ImageResource(name: "checkmark", bundle: resourceBundle)

}

