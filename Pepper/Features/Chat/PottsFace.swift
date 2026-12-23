import SwiftUI

struct PottsFace: View {
  let thinking: Bool
  var still = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.scenePhase) private var phase
  var body: some View {
    ZStack {
      if !thinking {
        Image("potts-guino").resizable().scaledToFit()
      } else if reduced || still || phase != .active {
        Image("potts-pensando").resizable().scaledToFit()
      } else {
        TimelineView(.animation(minimumInterval: 1 / 60)) { time in
          Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            context.scaleBy(x: scale, y: scale)
            var face = Path()
            face.move(to: CGPoint(x: 33, y: 34))
            face.addLine(to: CGPoint(x: 33, y: 44))
            context.stroke(
              face, with: .color(.pepper), style: StrokeStyle(lineWidth: 10.5, lineCap: .round))
            var mouth = Path()
            mouth.move(to: CGPoint(x: 38, y: 67))
            mouth.addCurve(
              to: CGPoint(x: 61, y: 67), control1: CGPoint(x: 44, y: 73),
              control2: CGPoint(x: 54, y: 73))
            context.stroke(
              mouth, with: .color(.pepper), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            context.fill(
              Path(ellipseIn: CGRect(x: 56.5, y: 31.5, width: 15, height: 15)),
              with: .color(Color(red: 245 / 255, green: 184 / 255, blue: 61 / 255)))
            let angle =
              time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) * 300
            var ring = Path()
            ring.addArc(
              center: CGPoint(x: 64, y: 39), radius: 14.5, startAngle: .degrees(angle - 90),
              endAngle: .degrees(angle + 180), clockwise: false)
            context.stroke(
              ring, with: .color(.pepper), style: StrokeStyle(lineWidth: 5, lineCap: .round))
          }
        }
      }
    }.frame(width: 38, height: 38).animation(
      reduced ? nil : .easeInOut(duration: 0.2), value: thinking
    ).accessibilityHidden(true)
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
              Image("potts-guino-blanco").resizable().scaledToFit().frame(width: 50, height: 50)
                .frame(width: 58, height: 58).background(Color.pepperGreen, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
            }.buttonStyle(.plain).accessibilityLabel("Abrir Potts").padding(.trailing, 20).padding(
              .vertical, 10)
          }
        }
      }
  }
}
