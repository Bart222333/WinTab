import Cocoa

/// WinTab's brand palette, derived from the app icon's jade-green and deep-indigo gradient so
/// the icon, settings chrome, Dock preview, and switcher panel read as one product.
enum WinTabTheme {
    /// Light-surface primary brand jade (#2F6F64).
    static let accent = NSColor(srgbRed: 0x2F / 255.0, green: 0x6F / 255.0, blue: 0x64 / 255.0, alpha: 1)
    /// Dark-glass highlight jade (#6CC2B2) for contrast on dark translucent surfaces.
    static let accentOnDark = NSColor(srgbRed: 0x6C / 255.0, green: 0xC2 / 255.0, blue: 0xB2 / 255.0, alpha: 1)
    /// Light-surface soft jade selection fill (#CBE8E1).
    static let selectionFill = NSColor(srgbRed: 0xCB / 255.0, green: 0xE8 / 255.0, blue: 0xE1 / 255.0, alpha: 1)
    /// Deep indigo secondary accent (#343268), echoing the icon's indigo depth.
    static let secondaryAccent = NSColor(srgbRed: 0x34 / 255.0, green: 0x32 / 255.0, blue: 0x68 / 255.0, alpha: 1)
}
