import SwiftUI

/// The top of every tab: its title and, on the same line, what can be done there.
struct ScreenHeader<Actions: View>: View {
  let title: String
  @ViewBuilder let actions: () -> Actions

  var body: some View {
    HStack(spacing: 8) {
      Text(title).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("screenTitle-" + title)
      Spacer(minLength: 8)
      actions()
    }.frame(minHeight: 44).padding(.bottom, -6)
  }
}

/// A round button of a header.
struct HeaderIcon: View {
  let symbol: String
  var quiet = false
  init(_ symbol: String, quiet: Bool = false) {
    self.symbol = symbol
    self.quiet = quiet
  }

  var body: some View {
    // The circle keeps its size with large text, so the title still fits beside it.
    Image(systemName: symbol).font(.system(size: 20, weight: .medium))
      .foregroundStyle(quiet ? Color.ink : Color.pepper)
      .frame(width: 44, height: 44)
      .background(quiet ? Color.pepperSoft : Color.pepperMintStrong, in: Circle())
      .contentShape(Circle())
  }
}

/// The name of a section, aligned with the rows of its card.
struct SectionHeader: View {
  let title: String
  var detail: String?
  var opens = false

  var body: some View {
    HStack(spacing: 6) {
      AdaptiveRow {
        SectionTitle(title)
      } value: {
        if let detail {
          Text(detail).font(.subheadline).monospacedDigit().foregroundStyle(Color.welcomeCaption)
        }
      }
      if opens {
        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
          .accessibilityHidden(true)
      }
    }.frame(minHeight: opens ? 30 : nil).contentShape(Rectangle()).padding(.horizontal, 16)
  }
}

/// A titled card of rows.
struct CardSection<Content: View>: View {
  let title: String
  var detail: String?
  var color = Color.pepperSoft
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      SectionHeader(title: title, detail: detail)
      VStack(alignment: .leading, spacing: 6) { content() }.pepperCard(color)
    }
  }
}

/// Something that can be done or opened, on its own card.
struct OptionRow<Icon: View>: View {
  let title: String
  var detail: String?
  @ViewBuilder let icon: () -> Icon

  var body: some View {
    HStack(spacing: 11) {
      icon().frame(width: 38, height: 38)
        .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: 13))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).foregroundStyle(Color.ink)
        if let detail { Text(detail).font(.footnote).foregroundStyle(Color.welcomeCaption) }
      }
      Spacer(minLength: 4)
      Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
        .accessibilityHidden(true)
    }.frame(minHeight: 48).multilineTextAlignment(.leading).pepperCard().contentShape(Rectangle())
  }
}

extension OptionRow where Icon == OptionSymbol {
  init(_ title: String, detail: String? = nil, symbol: String) {
    self.init(title: title, detail: detail) { OptionSymbol(symbol: symbol) }
  }
}

extension OptionRow where Icon == OptionPepper {
  /// A phrase for the assistant.
  init(pepper title: String, detail: String? = nil) {
    self.init(title: title, detail: detail) { OptionPepper() }
  }
}

struct OptionSymbol: View {
  let symbol: String
  var body: some View {
    Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(Color.pepper)
  }
}

struct OptionPepper: View {
  var body: some View { Image("pepper-asistente").resizable().scaledToFit().padding(3) }
}

extension View {
  /// A tab draws its own header. The title stays for the back button of what it opens.
  func ownHeader(_ title: String) -> some View {
    navigationTitle(title).toolbar(.hidden, for: .navigationBar)
  }

  /// Long names take more lines before they are cut.
  func rowName(lines: Int = 2) -> some View { modifier(RowName(lines: lines)) }
}

private struct RowName: ViewModifier {
  let lines: Int
  @Environment(\.dynamicTypeSize) private var size
  func body(content: Content) -> some View {
    content.lineLimit(size.isAccessibilitySize ? nil : lines)
  }
}
