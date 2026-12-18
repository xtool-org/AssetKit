// Name lists derived by observing actool 27.3.

enum AssetSymbolNames {
    /// Identifiers actool escapes with backticks.
    static let keywords: Set<String> = [
        "Any", "Protocol", "Self", "Type", "as", "associatedtype", "break", "case", "catch",
        "class", "continue", "default", "defer", "deinit", "do", "else", "enum", "extension",
        "fallthrough", "false", "fileprivate", "for", "func", "guard", "if", "import", "in", "init",
        "inout", "internal", "is", "let", "nil", "operator", "precedencegroup", "private",
        "protocol", "public", "repeat", "rethrows", "return", "self", "static", "struct",
        "subscript", "super", "switch", "throw", "throws", "true", "try", "typealias", "var",
        "where", "while",
    ]

    /// `NSColor` class members that a color extension property would clash with.
    static let nsColorConflicts: Set<String> = [
        "alternateSelectedControlColor", "alternateSelectedControlTextColor",
        "alternatingContentBackgroundColors", "black", "blue", "brown", "clear",
        "controlAccentColor", "controlAlternatingRowBackgroundColors", "controlBackgroundColor",
        "controlColor", "controlDarkShadowColor", "controlHighlightColor",
        "controlLightHighlightColor", "controlShadowColor", "controlTextColor",
        "currentControlTint", "cyan", "darkGray", "disabledControlTextColor", "findHighlightColor",
        "gray", "green", "gridColor", "headerColor", "headerTextColor", "highlightColor",
        "ignoresAlpha", "keyboardFocusIndicatorColor", "knobColor", "labelColor", "lightGray",
        "linkColor", "magenta", "orange", "placeholderTextColor", "purple", "quaternaryLabelColor",
        "red", "scrollBarColor", "scrubberTexturedBackground", "secondaryLabelColor",
        "secondarySelectedControlColor", "selectedContentBackgroundColor", "selectedControlColor",
        "selectedControlTextColor", "selectedKnobColor", "selectedMenuItemColor",
        "selectedMenuItemTextColor", "selectedTextBackgroundColor", "selectedTextColor",
        "separatorColor", "shadowColor", "systemBlue", "systemBrown",
        "systemColorsDidChangeNotification", "systemCyan", "systemGray", "systemGreen",
        "systemIndigo", "systemMint", "systemOrange", "systemPink", "systemPurple", "systemRed",
        "systemTeal", "systemYellow", "tertiaryLabelColor", "textBackgroundColor", "textColor",
        "underPageBackgroundColor", "unemphasizedSelectedContentBackgroundColor",
        "unemphasizedSelectedTextBackgroundColor", "unemphasizedSelectedTextColor", "white",
        "windowBackgroundColor", "windowFrameColor", "windowFrameTextColor", "yellow",
    ]

    /// `UIColor` class members that a color extension property would clash with.
    static let uiColorConflicts: Set<String> = [
        "black", "blue", "brown", "buttonFontSize", "clear", "cyan", "darkGray", "darkText", "gray",
        "green", "groupTableViewBackground", "label", "labelFontSize", "lightGray", "lightText",
        "link", "magenta", "opaqueSeparator", "orange", "placeholderText", "purple",
        "quaternaryLabel", "quaternarySystemFill", "red", "secondaryLabel",
        "secondarySystemBackground", "secondarySystemFill", "secondarySystemGroupedBackground",
        "separator", "smallSystemFontSize", "systemBackground", "systemBlue", "systemBrown",
        "systemCyan", "systemFill", "systemFontSize", "systemGray", "systemGray2", "systemGray3",
        "systemGray4", "systemGray5", "systemGray6", "systemGreen", "systemGroupedBackground",
        "systemIndigo", "systemMint", "systemOrange", "systemPink", "systemPurple", "systemRed",
        "systemTeal", "systemYellow", "tertiaryLabel", "tertiarySystemBackground",
        "tertiarySystemFill", "tertiarySystemGroupedBackground", "tintColor", "white", "yellow",
    ]

    /// SwiftUI `Color` members that a color extension property would clash with.
    static let colorConflicts: Set<String> = [
        "accentColor", "black", "blue", "brown", "clear", "cyan", "gray", "green", "indigo", "mint",
        "orange", "pink", "primary", "purple", "red", "secondary", "teal", "transferRepresentation",
        "white", "yellow",
    ]

    /// `NSImage` class members that an image extension property would clash with.
    static let nsImageConflicts: Set<String> = [
        "actionTemplateName", "addTemplateName", "advancedName", "applicationIconName",
        "bluetoothTemplateName", "bonjourName", "bookmarksTemplateName", "cautionName",
        "colorPanelName", "columnViewTemplateName", "computerName", "enterFullScreenTemplateName",
        "everyoneName", "exitFullScreenTemplateName", "flowViewTemplateName", "folderBurnableName",
        "folderName", "folderSmartName", "followLinkFreestandingTemplateName", "fontPanelName",
        "goBackTemplateName", "goForwardTemplateName", "goLeftTemplateName", "goRightTemplateName",
        "homeTemplateName", "iChatTheaterTemplateName", "iconViewTemplateName", "imageTypes",
        "imageUnfilteredTypes", "infoName", "invalidDataFreestandingTemplateName",
        "leftFacingTriangleTemplateName", "listViewTemplateName", "lockLockedTemplateName",
        "lockUnlockedTemplateName", "menuMixedStateTemplateName", "menuOnStateTemplateName",
        "mobileMeName", "multipleDocumentsName", "networkName", "pathTemplateName",
        "preferencesGeneralName", "quickLookTemplateName", "refreshFreestandingTemplateName",
        "refreshTemplateName", "removeTemplateName", "revealFreestandingTemplateName",
        "rightFacingTriangleTemplateName", "shareTemplateName", "slideshowTemplateName",
        "smartBadgeTemplateName", "statusAvailableName", "statusNoneName",
        "statusPartiallyAvailableName", "statusUnavailableName",
        "stopProgressFreestandingTemplateName", "stopProgressTemplateName",
        "touchBarAddDetailTemplateName", "touchBarAddTemplateName", "touchBarAlarmTemplateName",
        "touchBarAudioInputMuteTemplateName", "touchBarAudioInputTemplateName",
        "touchBarAudioOutputMuteTemplateName", "touchBarAudioOutputVolumeHighTemplateName",
        "touchBarAudioOutputVolumeLowTemplateName", "touchBarAudioOutputVolumeMediumTemplateName",
        "touchBarAudioOutputVolumeOffTemplateName", "touchBarBookmarksTemplateName",
        "touchBarColorPickerFillName", "touchBarColorPickerFontName",
        "touchBarColorPickerStrokeName", "touchBarCommunicationAudioTemplateName",
        "touchBarCommunicationVideoTemplateName", "touchBarComposeTemplateName",
        "touchBarDeleteTemplateName", "touchBarDownloadTemplateName",
        "touchBarEnterFullScreenTemplateName", "touchBarExitFullScreenTemplateName",
        "touchBarFastForwardTemplateName", "touchBarFolderCopyToTemplateName",
        "touchBarFolderMoveToTemplateName", "touchBarFolderTemplateName",
        "touchBarGetInfoTemplateName", "touchBarGoBackTemplateName", "touchBarGoDownTemplateName",
        "touchBarGoForwardTemplateName", "touchBarGoUpTemplateName", "touchBarHistoryTemplateName",
        "touchBarIconViewTemplateName", "touchBarListViewTemplateName", "touchBarMailTemplateName",
        "touchBarNewFolderTemplateName", "touchBarNewMessageTemplateName",
        "touchBarOpenInBrowserTemplateName", "touchBarPauseTemplateName",
        "touchBarPlayPauseTemplateName", "touchBarPlayTemplateName", "touchBarPlayheadTemplateName",
        "touchBarQuickLookTemplateName", "touchBarRecordStartTemplateName",
        "touchBarRecordStopTemplateName", "touchBarRefreshTemplateName",
        "touchBarRemoveTemplateName", "touchBarRewindTemplateName",
        "touchBarRotateLeftTemplateName", "touchBarRotateRightTemplateName",
        "touchBarSearchTemplateName", "touchBarShareTemplateName", "touchBarSidebarTemplateName",
        "touchBarSkipAhead15SecondsTemplateName", "touchBarSkipAhead30SecondsTemplateName",
        "touchBarSkipAheadTemplateName", "touchBarSkipBack15SecondsTemplateName",
        "touchBarSkipBack30SecondsTemplateName", "touchBarSkipBackTemplateName",
        "touchBarSkipToEndTemplateName", "touchBarSkipToStartTemplateName",
        "touchBarSlideshowTemplateName", "touchBarTagIconTemplateName",
        "touchBarTextBoldTemplateName", "touchBarTextBoxTemplateName",
        "touchBarTextCenterAlignTemplateName", "touchBarTextItalicTemplateName",
        "touchBarTextJustifiedAlignTemplateName", "touchBarTextLeftAlignTemplateName",
        "touchBarTextListTemplateName", "touchBarTextRightAlignTemplateName",
        "touchBarTextStrikethroughTemplateName", "touchBarTextUnderlineTemplateName",
        "touchBarUserAddTemplateName", "touchBarUserGroupTemplateName", "touchBarUserTemplateName",
        "touchBarVolumeDownTemplateName", "touchBarVolumeUpTemplateName", "trashEmptyName",
        "trashFullName", "userAccountsName", "userGroupName", "userGuestName", "userName",
    ]

    /// `UIImage` class members that an image extension property would clash with.
    static let uiImageConflicts: Set<String> = [
        "actions", "add", "checkmark", "remove", "strokedCheckmark",
    ]
}
