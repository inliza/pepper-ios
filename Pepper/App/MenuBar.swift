import SwiftUI

extension PepperTab {
  static let menu: [(tab: PepperTab, title: String)] = [
    (.home, "Inicio"), (.budget, "Presupuesto"), (.movements, "Movimientos"),
    (.products, "Productos"),
  ]
}

extension View {
  /// Popps' own menu in place of the system's, whose colours cannot be changed.
  func menuBar(_ tab: Binding<PepperTab>) -> some View { modifier(MenuBarInset(tab: tab)) }
}

private struct MenuSpaceKey: EnvironmentKey { static var defaultValue: CGFloat { 0 } }
extension EnvironmentValues {
  /// What the menu and Pepper's button cover at the bottom of a tab.
  var menuSpace: CGFloat {
    get { self[MenuSpaceKey.self] }
    set { self[MenuSpaceKey.self] = newValue }
  }
}

extension View {
  /// For every screen of a tab, its first one included. The menu floats over them: a safe area set
  /// outside a navigation stack may not reach its scroll views, which would leave the end of the
  /// screen under the menu.
  func clearsMenu() -> some View { modifier(ClearsMenu()) }
}

private struct ClearsMenu: ViewModifier {
  @Environment(\.menuSpace) private var space
  func body(content: Content) -> some View { content.safeAreaPadding(.bottom, space) }
}

private struct MenuBarInset: ViewModifier {
  @Binding var tab: PepperTab
  @State private var keyboard = false
  @State private var height: CGFloat = 0

  func body(content: Content) -> some View {
    content
      .environment(\.menuSpace, height)
      .toolbar(.hidden, for: .tabBar)
      .overlay(alignment: .bottom) {
        if !keyboard {
          MenuBar(tab: $tab).onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
      }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
      ) { _ in keyboard = true }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
      ) { _ in keyboard = false }
  }
}

private struct MenuBar: View {
  @Binding var tab: PepperTab

  var body: some View {
    HStack(spacing: 0) {
      ForEach(PepperTab.menu, id: \.tab) { item in
        let active = item.tab == tab
        Button {
          if active { Self.popToRoot() } else { tab = item.tab }
        } label: {
          VStack(spacing: 3) {
            Image("PepperMenu-" + item.title.lowercased()).resizable().frame(width: 23, height: 23)
            Text(item.title).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
              .minimumScaleFactor(0.8)
          }
          .foregroundStyle(active ? Color.pepper : Color.ink)
          .frame(maxWidth: .infinity, minHeight: 54)
          .background(active ? Color.pepperMint : .clear, in: RoundedRectangle(cornerRadius: 24))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title).accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
          Label(item.title, image: "PepperMenu-" + item.title.lowercased())
        }
      }
    }
    .padding(5)
    .background {
      RoundedRectangle(cornerRadius: 30).fill(Color.menuSurface)
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
    .overlay { RoundedRectangle(cornerRadius: 30).strokeBorder(Color.pepperLine) }
    .padding(.horizontal, 12).padding(.bottom, -12)
    .accessibilityElement(children: .contain).accessibilityAddTraits(.isTabBar)
    .accessibilityIdentifier("menu")
  }

  /// Tapping the open tab goes back to its first screen, as in any iPhone menu.
  private static func popToRoot() {
    let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    func visible(_ controller: UIViewController?) -> UINavigationController? {
      guard let controller, controller.viewIfLoaded?.window != nil else { return nil }
      if let stack = controller as? UINavigationController { return stack }
      return controller.children.lazy.compactMap(visible).first
    }
    visible(window?.rootViewController)?.popToRootViewController(animated: true)
  }
}
