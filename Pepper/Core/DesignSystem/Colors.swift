import SwiftUI

extension Color {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255,
                           green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let pepper = adaptive(0x0F7F56, 0x2FD39B)
    static let pepperGreen = adaptive(0x0F7F56, 0x0F7F56)
    static let pepperGold = adaptive(0xF5B83D, 0xF5B83D)
    static let pepperMint = adaptive(0xE6FAF2, 0x10261E)
    static let ink = adaptive(0x10261E, 0xF2FBF7)
    static let welcomeBackground = adaptive(0xE6FAF2, 0x0B2B22)
    static let welcomeCaption = adaptive(0x4E665D, 0xAEC7BD)
    static let googleSurface = adaptive(0xFFFFFF, 0x131314)
    static let googleBorder = adaptive(0x747775, 0x8E918F)
    static let googleText = adaptive(0x1F1F1F, 0xE3E3E3)
    static let pepperError = adaptive(0xA3123A, 0xFF9FB6)
}
