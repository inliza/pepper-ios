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
        PepperThinking()
      }
    }.frame(width: 38, height: 38).animation(
      reduced ? nil : .easeInOut(duration: 0.2), value: thinking
    ).accessibilityHidden(true)
  }
}

/// The coin hops on the pepper for as long as it thinks, starting from its place.
private struct PepperThinking: View {
  @State private var start = Date.now

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 60)) { time in
      Canvas { context, size in
        let scale = min(size.width, size.height) / 100
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -4.3, y: 3.2)
        PepperChile.draw(in: &context)
        let y = 37.5 - 24 * PepperBeat.height(at: time.date.timeIntervalSince(start))
        context.fill(
          Path(ellipseIn: CGRect(x: 53, y: y - 11, width: 22, height: 22)),
          with: .color(.pepperGold))
      }
    }
  }
}

/// A high hop, a lower one and a rest, over and over. The height goes from 0 to 1.
enum PepperBeat {
  static let length = 1.0
  static func height(at seconds: Double) -> Double {
    let t = max(0, seconds).truncatingRemainder(dividingBy: length)
    if t < 0.4 { return sin(t / 0.4 * .pi) }
    if t < 0.74 { return 0.6 * sin((t - 0.4) / 0.34 * .pi) }
    return 0
  }
}

/// Pepper without its coin, for the places where the coin moves. It uses the units of the artwork.
struct PepperChile: View {
  var color = Color.pepper
  var body: some View {
    Canvas { context, size in
      let scale = min(size.width, size.height) / 100
      context.scaleBy(x: scale, y: scale)
      context.translateBy(x: -4.3, y: 3.2)
      Self.draw(in: &context, color: color)
    }
  }
  static func draw(in context: inout GraphicsContext, color: Color = .pepper) {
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
    context.fill(body, with: .color(color))
    context.stroke(
      body, with: .color(color), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
    let stem = Path { path in
      path.move(to: CGPoint(x: 36, y: 31))
      path.addCurve(
        to: CGPoint(x: 43, y: 16), control1: CGPoint(x: 36, y: 23),
        control2: CGPoint(x: 38, y: 19))
    }
    context.stroke(
      stem, with: .color(color), style: StrokeStyle(lineWidth: 6, lineCap: .round))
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
  func floatingPotts(
    presented: Bool, greeting: Binding<Bool>, open: @escaping () -> Void
  ) -> some View {
    modifier(PottsLauncher(presented: presented, greeting: greeting, open: open))
  }
}

/// Pepper's button. It greets once when the app opens, folds to its drawing, and steps aside while
/// the user scrolls down.
private struct PottsLauncher: ViewModifier {
  let presented: Bool
  @Binding var greeting: Bool
  let open: () -> Void
  @State private var hidden = false
  @State private var keyboard = false
  @State private var away = false
  @State private var height: CGFloat = 0
  @Environment(\.menuSpace) private var menuSpace
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @Environment(\.dynamicTypeSize) private var size

  func body(content: Content) -> some View {
    content.environment(\.menuSpace, menuSpace + height)
      .onPreferenceChange(HidePotts.self) { hidden = $0 }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
      ) { _ in keyboard = true }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
      ) { _ in keyboard = false }
      .background {
        ScrollDirection { down in
          guard !presented && !hidden else { return }
          greeting = false
          away = down && !voiceOver
        }.accessibilityHidden(true)
      }
      .onAppear { away = false }
      .overlay(alignment: .bottom) {
        if !hidden && !keyboard && !presented {
          HStack {
            Spacer()
            button
          }
          .padding(.trailing, 18).padding(.vertical, 10)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
          .padding(.bottom, menuSpace)
          .offset(y: away ? 130 : 0).opacity(away ? 0 : 1)
          .animation(reduceMotion ? nil : .spring(duration: 0.32), value: away)
          .animation(reduceMotion ? nil : .spring(duration: 0.5), value: greeting)
        }
      }
  }

  private var button: some View {
    let speaking = greeting && !size.isAccessibilitySize
    return Button {
      greeting = false
      open()
    } label: {
      HStack(spacing: 6) {
        Image("pepper-asistente-blanco").resizable().scaledToFit().frame(width: 40, height: 40)
          .frame(width: 50, height: 50).background(Color.pepperGreen, in: Circle())
          .scaleEffect(speaking ? 0.8 : 1)
        if speaking {
          Text("Pregúntale a Pepper").font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.ink).fixedSize().padding(.trailing, 18)
            .transition(.opacity)
        }
      }
      .background(speaking ? Color.pepperMintStrong : Color.pepperGreen, in: Capsule())
      .clipShape(Capsule()).contentShape(Capsule())
      .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    }
    .buttonStyle(.plain).accessibilityLabel("Abrir Pepper")
  }
}

/// Reports whether a list scrolls down or up in any screen of a tab. It listens in the window,
/// because a recognizer outside a navigation stack does not see the touches its scroll views take.
private struct ScrollDirection: UIViewRepresentable {
  let changed: (Bool) -> Void

  func makeUIView(context: Context) -> Listener { Listener() }
  func updateUIView(_ view: Listener, context: Context) { view.changed = changed }

  /// Follows the list that was touched, not the finger: a quick flick on a busy phone can move the
  /// list without the finger's path being reported.
  final class Listener: UIView, UIGestureRecognizerDelegate {
    var changed: (Bool) -> Void = { _ in }
    private var last = CGFloat.zero
    private var moves: NSKeyValueObservation?
    private lazy var touches: UIPanGestureRecognizer = {
      let pan = UIPanGestureRecognizer()
      pan.cancelsTouchesInView = false
      pan.delaysTouchesEnded = false
      pan.delegate = self
      return pan
    }()

    /// Only the selected tab is in the window.
    override func didMoveToWindow() {
      super.didMoveToWindow()
      moves = nil
      touches.view?.removeGestureRecognizer(touches)
      window?.addGestureRecognizer(touches)
    }

    private func follow(_ list: UIScrollView) {
      last = Self.position(list)
      moves = list.observe(\.contentOffset) { [weak self] list, _ in
        MainActor.assumeIsolated {
          guard let self, list.isDragging || list.isDecelerating else { return }
          let now = Self.position(list)
          guard abs(now - self.last) > 10 else { return }
          let down = now > self.last
          self.last = now
          self.changed(down)
        }
      }
    }

    /// Without the bounce at either end, which moves the other way.
    private static func position(_ list: UIScrollView) -> CGFloat {
      let top = -list.adjustedContentInset.top
      let end = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
      return min(max(list.contentOffset.y, top), max(top, end))
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
      var view = touch.view
      while let current = view {
        if let list = current as? UIScrollView, list.contentSize.height > list.bounds.height {
          follow(list)
          break
        }
        view = current.superview
      }
      return true
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
  }
}
