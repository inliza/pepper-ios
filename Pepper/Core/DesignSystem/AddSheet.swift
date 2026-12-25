import SwiftUI

/// One thing that can be added from the + of a tab.
struct AddOption<Choice> {
  let choice: Choice
  let title: String
  var detail: String?
  let symbol: String
}

extension View {
  /// The options of a tab's +, always with a way to ask Pepper instead.
  func addSheet<Choice>(
    _ title: String, isPresented: Binding<Bool>, options: [AddOption<Choice>], phrase: String,
    ask: @escaping (String) -> Void, choose: @escaping (Choice) -> Void
  ) -> some View {
    modifier(
      AddSheet(
        isPresented: isPresented, title: title, options: options, phrase: phrase, ask: ask,
        choose: choose))
  }
}

private struct AddSheet<Choice>: ViewModifier {
  @Binding var isPresented: Bool
  let title: String
  let options: [AddOption<Choice>]
  let phrase: String
  let ask: (String) -> Void
  let choose: (Choice) -> Void
  /// Runs once this sheet is gone: only one can be shown at a time.
  @State private var next: (() -> Void)?

  func body(content: Content) -> some View {
    content.sheet(
      isPresented: $isPresented,
      onDismiss: {
        let action = next
        next = nil
        action?()
      }
    ) {
      PepperSheet(title: title) {
        VStack(spacing: 8) {
          ForEach(options.indices, id: \.self) { i in
            let option = options[i]
            Button { close { choose(option.choice) } } label: {
              OptionRow(option.title, detail: option.detail, symbol: option.symbol)
            }.buttonStyle(.plain)
          }
          Button { close { ask(phrase) } } label: {
            OptionRow(pepper: "Pedírselo a Pepper", detail: "«" + phrase + "»")
          }.buttonStyle(.plain)
        }
      }
      .presentationDetents([.height(CGFloat(options.count + 1) * 80 + 120), .large])
    }
  }

  private func close(then action: @escaping () -> Void) {
    next = action
    isPresented = false
  }
}
