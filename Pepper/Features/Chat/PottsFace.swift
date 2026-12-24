import SwiftUI

struct PottsFace: View {
  let thinking: Bool
  var still = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.scenePhase) private var phase
  var body: some View {
    Group {
      if !thinking || reduced || still || phase != .active {
        Image("pepper-asistente").resizable().scaledToFit()
      } else {
        // The coin bounces on the pepper.
        TimelineView(.animation(minimumInterval: 1 / 60)) { time in
          Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -4.3, y: 3.2)
            PepperChile.draw(in: &context)
            let turn =
              time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8
            let y = 40 - 20 * sin(turn * .pi)
            context.fill(
              Path(ellipseIn: CGRect(x: 53, y: y - 11, width: 22, height: 22)),
              with: .color(.pepperGold))
          }
        }
      }
    }.frame(width: 38, height: 38).animation(
      reduced ? nil : .easeInOut(duration: 0.2), value: thinking
    ).accessibilityHidden(true)
  }
}

/// Pepper without its coin, for the places where the coin moves. It uses the units of the artwork.
struct PepperChile: View {
  var body: some View {
    Canvas { context, size in
      let scale = min(size.width, size.height) / 100
      context.scaleBy(x: scale, y: scale)
      context.translateBy(x: -4.3, y: 3.2)
      Self.draw(in: &context)
    }
  }
  static func draw(in context: inout GraphicsContext) {
    let body = Path { path in
      path.move(to: CGPoint(x: 28, y: 38))
      path.addArc(
        center: CGPoint(x: 36, y: 38), radius: 8, startAngle: .degrees(180),
        endAngle: .degrees(360), clockwise: false)
      path.addLine(to: CGPoint(x: 44, y: 50))
      path.addCurve(
        to: CGPoint(x: 57, y: 63), control1: CGPoint(x: 44, y: 59),
        control2: CGPoint(x: 49, y: 63))
      path.addCurve(
        to: CGPoint(x: 80.5, y: 48), control1: CGPoint(x: 66, y: 63),
        control2: CGPoint(x: 73, y: 58))
      path.addCurve(
        to: CGPoint(x: 50, y: 79), control1: CGPoint(x: 77, y: 68),
        control2: CGPoint(x: 67, y: 79))
      path.addCurve(
        to: CGPoint(x: 28, y: 57), control1: CGPoint(x: 37, y: 79),
        control2: CGPoint(x: 28, y: 71))
      path.closeSubpath()
    }
    context.fill(body, with: .color(.pepper))
    context.stroke(
      body, with: .color(.pepper), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
    let stem = Path { path in
      path.move(to: CGPoint(x: 36, y: 31))
      path.addCurve(
        to: CGPoint(x: 43, y: 16), control1: CGPoint(x: 36, y: 23),
        control2: CGPoint(x: 38, y: 19))
    }
    context.stroke(
      stem, with: .color(.pepper), style: StrokeStyle(lineWidth: 6, lineCap: .round))
  }
}

struct HidePotts: PreferenceKey {
  static var defaultValue: Bool { false }
  static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
extension View {
  func hidePotts(_ hidden: Bool = true) -> some View {
    preference(key: HidePotts.self, value: hidden)
  }
  func floatingPotts(presented: Bool, open: @escaping () -> Void) -> some View {
    modifier(PottsLauncher(presented: presented, open: open))
  }
}
private struct PottsLauncher: ViewModifier {
  let presented: Bool
  let open: () -> Void
  @State private var hidden = false
  @State private var keyboard = false
  func body(content: Content) -> some View {
    content.onPreferenceChange(HidePotts.self) { hidden = $0 }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
      ) { _ in keyboard = true }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
      ) { _ in keyboard = false }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if !hidden && !keyboard && !presented {
          HStack {
            Spacer()
            Button(action: open) {
              Image("pepper-asistente-blanco").resizable().scaledToFit().frame(width: 50, height: 50)
                .frame(width: 58, height: 58).background(Color.pepperGreen, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
            }.buttonStyle(.plain).accessibilityLabel("Abrir Pepper").padding(.trailing, 20).padding(
              .vertical, 10)
          }
        }
      }
  }
}
