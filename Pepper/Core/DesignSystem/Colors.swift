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
    /// Fills the bar of a card with little left. Text uses pepperError, which reads better.
    static let pepperRed = adaptive(0xD13438, 0xF0484E)
    static let pepperMint = adaptive(0xE6FAF2, 0x202C28)
    static let pepperHomeSurface = adaptive(0xFFFFFF, 0x121917)
    static let pepperChartSurface = adaptive(0xE6FAF2, 0x202C28)
    static let pepperChartBar = adaptive(0x8CCDB2, 0x3B8468)
    static let pepperCardPaper = adaptive(0xFFFFFF, 0x30403A)
    static let pepperSand = adaptive(0xFDF1D6, 0x2F2919)
    static let pepperSandStrong = adaptive(0xF9DFA6, 0x5C4A1E)
    static let pepperMintStrong = adaptive(0xCDEFE0, 0x30403A)
    static let pepperSoft = adaptive(0xF3F8F5, 0x1B2522)
    /// Parts of the month, together with pepperGreen and pepperGold.
    static let budgetDebts = adaptive(0x10A878, 0x10A878)
    static let budgetDaily = adaptive(0x8CCDB2, 0x8CCDB2)
    static let pepperLine = adaptive(0xDFEAE5, 0x30403A)
    static let menuSurface = adaptive(0xFFFFFF, 0x222E2A)
    static let ink = adaptive(0x10261E, 0xF3F8F6)
    static let welcomeBackground = adaptive(0xE6FAF2, 0x121917)
    static let welcomeCaption = adaptive(0x4E665D, 0xABBBB5)
    // Google's neutral button: the same in light and dark, without a border.
    static let googleSurface = adaptive(0xF2F2F2, 0xF2F2F2)
    static let googleText = adaptive(0x1F1F1F, 0x1F1F1F)
    static let pepperError = adaptive(0xA3123A, 0xFF9FB6)
}
