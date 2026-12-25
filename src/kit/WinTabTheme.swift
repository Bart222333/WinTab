import Cocoa

/// WinTab's single accent family, taken from the app icon's own ramp so the icon, the settings
/// chrome and the switcher panel read as one product. Filled selection backgrounds (white text on
/// top) use the icon body's deep forest step; highlights and borders drawn on the switcher's dark
/// glass use the icon's pale front-panel step for contrast.
enum WinTabTheme {
    static let accent = NSColor(srgbRed: 0x15 / 255.0, green: 0x54 / 255.0, blue: 0x3A / 255.0, alpha: 1)
    static let accentOnDark = NSColor(srgbRed: 0x93 / 255.0, green: 0xBD / 255.0, blue: 0x9C / 255.0, alpha: 1)
    /// The app icon's pale front-panel step (the icon's inner square), used as the settings-sidebar
    /// selection fill on light surfaces: dark accent text on top mirrors the icon's own
    /// dark-body-on-pale-panel contrast.
    static let selectionFill = NSColor(srgbRed: 0xA2 / 255.0, green: 0xC7 / 255.0, blue: 0xAC / 255.0, alpha: 1)
}
