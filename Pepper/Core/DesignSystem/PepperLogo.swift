import SwiftUI

struct PepperLogo: View {
    let width: CGFloat

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if width >= 80 {
                Image("PepperLogo").resizable().scaledToFit()
                    .frame(width: width)
                    .padding(width * 0.13)
                    .accessibilityLabel("Pepper")
            }
            PepperSymbol(size: min(width, 48))
        }
    }
}

struct PepperSymbol: View {
    let size: CGFloat

    var body: some View {
        Image("PepperSymbol").resizable().scaledToFit()
            .frame(width: size, height: size)
            .padding(size * 0.6)
            .accessibilityLabel("Pepper")
    }
}
