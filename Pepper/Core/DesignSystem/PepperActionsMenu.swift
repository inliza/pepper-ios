import SwiftUI

/// Secondary actions of an existing item. Use it at the trailing edge of a detail's navigation bar
/// or of a list row, and confirm destructive actions before running them.
struct PepperActionsMenu<Actions: View>: View {
  var label = "Más opciones"
  /// Rows need their own touch target. The navigation bar already provides one.
  var row = false
  @ViewBuilder var actions: () -> Actions

  var body: some View {
    Menu {
      actions()
    } label: {
      if row {
        Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      } else {
        Image(systemName: "ellipsis")
      }
    }.accessibilityLabel(label)
  }
}

/// "Detener" entry shared by every recurring item.
struct PepperStopAction: View {
  let action: () -> Void
  var body: some View {
    Button(role: .destructive, action: action) {
      Label("Detener", systemImage: "stop.circle")
    }.tint(Color.pepperError)
  }
}
