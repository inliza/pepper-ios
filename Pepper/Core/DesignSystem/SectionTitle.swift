import SwiftUI

/// Names a group of rows. It sits outside the card, quieter than what it names, as in iOS Settings.
///
/// The app has one type scale: large title for the screen, bold large title for its main figure, this
/// for sections, body for names and amounts, and footnote for details.
struct SectionTitle: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.welcomeCaption)
      .accessibilityAddTraits(.isHeader)
  }
}

extension View {
  /// A card that holds rows.
  func pepperCard(_ color: Color = .pepperSoft) -> some View {
    padding(.horizontal, 16).padding(.vertical, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(color, in: RoundedRectangle(cornerRadius: 24))
  }
}

/// A name and its amount: side by side, or one above the other with very large text.
struct AdaptiveRow<Name: View, Value: View>: View {
  @ViewBuilder let name: () -> Name
  @ViewBuilder let value: () -> Value
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    if size.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 2) {
        name()
        value()
      }.frame(maxWidth: .infinity, alignment: .leading)
    } else {
      HStack(alignment: .firstTextBaseline) {
        name()
        Spacer(minLength: 8)
        value()
      }
    }
  }
}

/// Standard lists keep their grouped look; in dark mode they sit on the same background as the rest.
private struct PepperListBackground: ViewModifier {
  @Environment(\.colorScheme) private var mode

  func body(content: Content) -> some View {
    content.scrollContentBackground(mode == .dark ? .hidden : .automatic)
      .background(mode == .dark ? Color.pepperHomeSurface : .clear)
  }
}

extension View {
  func pepperList() -> some View { modifier(PepperListBackground()) }
}
