import SwiftUI

extension Color {
  /// Quiet text on the green card.
  static let heroCaption = Color(red: 0.875, green: 0.961, blue: 0.925)
}

extension View {
  /// The green card with the main figure of a screen.
  func heroCard() -> some View {
    padding(18).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
      .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 30))
  }
  func heroFigure() -> some View { modifier(HeroFigure()) }
}

private struct HeroFigure: ViewModifier {
  @ScaledMetric(relativeTo: .largeTitle) private var points = 40.0
  func body(content: Content) -> some View {
    content.font(.system(size: points, weight: .bold)).tracking(-0.8).monospacedDigit()
      // A figure never breaks between its digits: with large text it shrinks instead.
      .lineLimit(1).minimumScaleFactor(0.45)
  }
}

/// What the figure is, and the eye that hides every amount of home.
struct HeroTitle: View {
  let title: String
  @Binding var hidden: Bool

  var body: some View {
    Button { hidden.toggle() } label: {
      HStack(spacing: 7) {
        Text(title).font(.subheadline)
        Image(systemName: hidden ? "eye.slash" : "eye").font(.footnote).opacity(0.85)
      }.foregroundStyle(Color.heroCaption).frame(minHeight: 24)
        .contentShape(Rectangle().inset(by: -10))
    }.buttonStyle(.plain).accessibilityLabel(hidden ? "Mostrar saldo" : "Ocultar saldo")
  }
}

/// The coin of home. It hops when the figure changes.
struct HeroCoin: View {
  let value: Decimal
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Circle().fill(Color.pepperGold).frame(width: 34, height: 34)
      .keyframeAnimator(initialValue: CGFloat.zero, trigger: reduceMotion ? 0 : value) {
        $0.offset(y: $1)
      } keyframes: { _ in
        SpringKeyframe(-18, duration: 0.22)
        SpringKeyframe(0, duration: 0.4, spring: .bouncy)
      }
      .padding(.trailing, 4).allowsHitTesting(false).accessibilityHidden(true)
  }
}

/// A smaller figure inside the green card that opens its screen.
struct HeroChip: View {
  let title: String
  let amounts: [String]
  var note: String?
  let action: () -> Void
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.footnote).foregroundStyle(Color.heroCaption)
        ForEach(amounts, id: \.self) {
          Text($0).font(.body.weight(.semibold)).monospacedDigit()
            .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.6)
        }
        if let note { Text(note).font(.footnote).foregroundStyle(Color.heroCaption) }
      }
      .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .leading)
      .padding(.horizontal, 12).padding(.vertical, 7)
      .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
      .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

/// The two chips, side by side or stacked with very large text.
struct HeroChips<Content: View>: View {
  @ViewBuilder let content: () -> Content
  @Environment(\.dynamicTypeSize) private var size
  var body: some View {
    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
      : AnyLayout(HStackLayout(spacing: 10))
    layout { content() }.fixedSize(horizontal: false, vertical: true)
  }
}
