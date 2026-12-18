#import <Foundation/Foundation.h>

#if __has_attribute(swift_private)
#define AC_SWIFT_PRIVATE __attribute__((swift_private))
#else
#define AC_SWIFT_PRIVATE
#endif

/// The resource bundle ID.
static NSString * const ACBundleID AC_SWIFT_PRIVATE = @"com.example.app";

#warning The "+" color asset name resolves to an empty symbol. Try renaming the asset.

/// The "1stColor" asset catalog color resource.
static NSString * const ACColorName1StColor AC_SWIFT_PRIVATE = @"1stColor";

/// The "Accent Color" asset catalog color resource.
static NSString * const ACColorNameAccentColor AC_SWIFT_PRIVATE = @"Accent Color";

/// The "Gray" asset catalog color resource.
static NSString * const ACColorNameGray AC_SWIFT_PRIVATE = @"Gray";

/// The "Brand/Inner" asset catalog color resource.
static NSString * const ACColorNameBrandInner AC_SWIFT_PRIVATE = @"Brand/Inner";

/// The "---/Lost" asset catalog color resource.
static NSString * const ACColorNameLost AC_SWIFT_PRIVATE = @"---/Lost";

/// The "Brand/Primary" asset catalog color resource.
static NSString * const ACColorNameBrandPrimary AC_SWIFT_PRIVATE = @"Brand/Primary";

/// The "Red Color" asset catalog color resource.
static NSString * const ACColorNameRedColor AC_SWIFT_PRIVATE = @"Red Color";

#warning The "RedColor" color asset name resolves to the symbol "ACColorNameRedColor" which already exists. Try renaming the asset.

/// The "Brand/Dark/Shadow" asset catalog color resource.
static NSString * const ACColorNameBrandDarkShadow AC_SWIFT_PRIVATE = @"Brand/Dark/Shadow";

/// The "Sys" asset catalog color resource.
static NSString * const ACColorNameSys AC_SWIFT_PRIVATE = @"Sys";

/// The "default" asset catalog color resource.
static NSString * const ACColorNameDefault AC_SWIFT_PRIVATE = @"default";

/// The "label" asset catalog color resource.
static NSString * const ACColorNameLabel AC_SWIFT_PRIVATE = @"label";

/// The "my_color" asset catalog color resource.
static NSString * const ACColorNameMyColor AC_SWIFT_PRIVATE = @"my_color";

/// The "HTTPServer Image" asset catalog image resource.
static NSString * const ACImageNameHTTPServerImage AC_SWIFT_PRIVATE = @"HTTPServer Image";

/// The "Logo" asset catalog image resource.
static NSString * const ACImageNameLogo AC_SWIFT_PRIVATE = @"Logo";

/// The "Icons/Star" asset catalog image resource.
static NSString * const ACImageNameIconsStar AC_SWIFT_PRIVATE = @"Icons/Star";

/// The "checkmark" asset catalog image resource.
static NSString * const ACImageNameCheckmark AC_SWIFT_PRIVATE = @"checkmark";

#undef AC_SWIFT_PRIVATE
