import SwiftUI

struct PepperSheet<Content: View>: View {
  let title: String
  var action: String? = nil
  var saving = false
  var disabled = false
  var message: String? = nil
  var submit: () -> Void = {}
  /// One quiet line over the action.
  var note: String? = nil
  /// Secondary actions, shown opposite the close button.
  var menu: AnyView? = nil
  @ViewBuilder var content: () -> Content
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var mode

  var body: some View {
    VStack(spacing: 0) {
      Text(title).font(.headline).multilineTextAlignment(.center)
        .padding(.horizontal, 46).frame(maxWidth: .infinity, minHeight: 48)
        .overlay(alignment: .leading) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "xmark").font(.body.weight(.medium)).frame(width: 44, height: 44)
          }.accessibilityLabel("Cerrar").foregroundStyle(Color.ink)
        }
        .overlay(alignment: .trailing) { menu }.padding(.top, 18)
      ScrollView {
        VStack(spacing: 0) { content() }.padding(.vertical, 14).padding(.horizontal, 24)
      }
      // Scroll edge to edge so controls that draw past their frame, such as switches, are not clipped.
      .scrollDismissesKeyboard(.interactively).padding(.horizontal, -24)
      if let message {
        Text(message).foregroundStyle(Color.pepperError).font(.footnote).padding(.vertical, 8)
      }
      if let note {
        Text(note).font(.footnote).foregroundStyle(Color.welcomeCaption)
          .multilineTextAlignment(.center).padding(.top, 4).padding(.bottom, 10)
      }
      if let action {
        Button(action, action: submit)
          .buttonStyle(PepperPrimaryButton())
          .disabled(disabled || saving).opacity(disabled ? 0.55 : 1)
          .padding(.bottom, 12)
      }
    }
    .padding(.horizontal, 24).foregroundStyle(Color.ink)
    .background((mode == .dark ? Color.welcomeBackground : Color.white).ignoresSafeArea())
    .presentationDragIndicator(.visible).presentationCornerRadius(34)
    .interactiveDismissDisabled(saving).disabled(saving)
  }
}

struct PepperPrimaryButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 54)
      .foregroundStyle(Color.white)
      .background(Color.pepperGreen, in: Capsule()).opacity(configuration.isPressed ? 0.7 : 1)
  }
}

struct PepperRow<Field: View>: View {
  let label: String
  @ViewBuilder var field: () -> Field
  @Environment(\.dynamicTypeSize) private var size
  var body: some View {
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    layout {
      Text(label).foregroundStyle(Color.welcomeCaption)
        .fixedSize(horizontal: !size.isAccessibilitySize, vertical: true)
      Spacer(minLength: 6)
      field().multilineTextAlignment(.trailing).tint(.pepper)
    }.padding(.vertical, 5).frame(minHeight: 54)
    Divider()
  }
}

struct PepperAmount: View {
  let label: String
  let currency: String
  @Binding var amount: String
  /// Selects a suggested amount when tapped, so typing replaces it.
  var suggested = false
  /// Shown instead of the label, which still names the field.
  var caption: String? = nil
  var body: some View {
    VStack(spacing: 4) {
      Text(caption ?? label).font(.subheadline).foregroundStyle(Color.welcomeCaption)
      HStack(spacing: 5) {
        Text(currency == "DOP" ? "RD$" : currency == "USD" ? "US$" : currency)
          .font(.title2.bold()).foregroundStyle(Color.welcomeCaption)
        PepperNumericField(text: $amount, title: label, large: true, suggested: suggested)
      }
    }.frame(maxWidth: .infinity).padding(.top, 8)
  }
}

struct PepperNumericField: View {
  @Binding var text: String
  let title: String
  var rate = false
  var large = false
  var suggested = false
  var placeholder = "Requerido"
  @FocusState private var editing: Bool
  private var display: String {
    guard !editing, !rate, let raw = ProductDraft.decimal(text),
      let value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))
    else { return text }
    return value.formatted(
      .number.locale(Locale(identifier: "es_DO")).precision(.fractionLength(0...2)))
  }
  var body: some View {
    let placeholder = large ? "0" : placeholder
    Text(display.isEmpty ? placeholder : display)
      .lineLimit(1)
      .hidden()
      .overlay {
        TextField(placeholder, text: Binding(get: { display }, set: { text = $0 }))
          .focused($editing).keyboardType(.decimalPad).accessibilityLabel(title)
          .multilineTextAlignment(large ? .center : .trailing)
          .onReceive(
            NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)
          ) { note in
            guard suggested, let field = note.object as? UITextField else { return }
            // Focus, and the raw text it shows, settle on the next turn.
            Task { @MainActor in if editing { field.selectAll(nil) } }
          }
      }
      .font(large ? .system(size: 48, weight: .bold) : .body)
      .padding(.horizontal, 2)
      .frame(minHeight: 44)
  }
}
