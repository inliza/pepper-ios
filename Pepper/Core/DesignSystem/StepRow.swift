import SwiftUI

/// Something a card still needs, with the button that adds it.
struct StepRow<Icon: View>: View {
  let title: String
  let detail: String
  let action: String
  /// The colour of a quieter button, for what is optional.
  var quiet: Color?
  let perform: () -> Void
  @ViewBuilder let icon: () -> Icon
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    Button(action: perform) {
      let layout = size.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 11))
      layout {
        icon().frame(width: 38, height: 38).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
          Text(detail).font(.footnote).foregroundStyle(Color.welcomeCaption)
        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        Text(action).font(.subheadline.weight(.semibold)).lineLimit(1)
          .foregroundStyle(quiet == nil ? .white : quiet == .pepperSandStrong ? Color.ink : .pepper)
          .fixedSize().padding(.horizontal, 16).frame(minHeight: 40)
          .background(quiet ?? .pepperGreen, in: Capsule())
      }.frame(minHeight: 48).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

/// The way to add a rate from the green card.
struct HeroAdd: View {
  let title: String
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "plus").font(.footnote.weight(.semibold))
      Text(title).font(.subheadline)
    }
    .padding(.horizontal, 14).frame(minHeight: 36).background(.white.opacity(0.13), in: Capsule())
    .frame(minHeight: 44).contentShape(Rectangle())
  }
}
