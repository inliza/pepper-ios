import SwiftUI

/// How Popps looks at one moment. At rest it is exactly the logo.
struct PoppsPose: Equatable {
  /// 0 with the left eye open, 1 winking.
  var wink = 1.0
  /// Lowers the open eye, for a blink.
  var lid = 1.0
  var smile = CGSize(width: 1, height: 1)
  /// The coin is the other eye.
  var coin = true

  static let rest = PoppsPose()
}

/// The face of the logo, drawn in its units so its eyes and mouth can move.
struct PoppsFace: View {
  var pose = PoppsPose.rest
  let size: CGFloat

  /// Where the coin sits and its width, as parts of the size.
  static let eye = CGPoint(x: 0.7211, y: 0.2753)
  static let coinWidth = 0.3045

  var body: some View {
    Canvas { context, box in
      let scale = min(box.width, box.height) / 100
      context.scaleBy(x: scale, y: scale)
      context.translateBy(x: 50, y: 50)
      context.scaleBy(x: 1.45, y: 1.45)
      context.translateBy(x: -48.75, y: -53.5)
      if pose.wink < 1 {
        let height = 14 * pose.lid * (1 - pose.wink)
        context.fill(
          Path(ellipseIn: CGRect(x: 27.5, y: 39 - height / 2, width: 14, height: height)),
          with: .color(.pepper))
      }
      if pose.wink > 0 {
        Self.scaled(&context, around: CGPoint(x: 34.5, y: 38.6), by: CGSize(width: 1, height: pose.wink)) {
          $0.stroke(Self.lash, with: .color(.pepper), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        }
      }
      if pose.coin {
        context.fill(
          Path(ellipseIn: CGRect(x: 53.5, y: 27.5, width: 21, height: 21)), with: .color(.pepperGold))
      }
      Self.scaled(&context, around: CGPoint(x: 53.5, y: 66), by: pose.smile) {
        $0.fill(Self.mouth, with: .color(.pepper))
        $0.stroke(Self.mouth, with: .color(.pepper), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
      }
    }
    .frame(width: size, height: size).accessibilityHidden(true)
  }

  private static func scaled(
    _ context: inout GraphicsContext, around center: CGPoint, by scale: CGSize,
    draw: (GraphicsContext) -> Void
  ) {
    var part = context
    part.translateBy(x: center.x, y: center.y)
    part.scaleBy(x: scale.width, y: scale.height)
    part.translateBy(x: -center.x, y: -center.y)
    draw(part)
  }

  private static let lash = Path {
    $0.move(to: CGPoint(x: 26, y: 42))
    $0.addCurve(
      to: CGPoint(x: 43, y: 42), control1: CGPoint(x: 30, y: 33), control2: CGPoint(x: 39, y: 33))
  }
  private static let mouth = Path {
    $0.move(to: CGPoint(x: 33, y: 58))
    $0.addCurve(
      to: CGPoint(x: 74, y: 53), control1: CGPoint(x: 43, y: 67), control2: CGPoint(x: 58, y: 66))
    $0.addCurve(
      to: CGPoint(x: 51, y: 78), control1: CGPoint(x: 73, y: 69), control2: CGPoint(x: 63, y: 78))
    $0.addCurve(
      to: CGPoint(x: 33, y: 58), control1: CGPoint(x: 41, y: 78), control2: CGPoint(x: 34, y: 70))
    $0.closeSubpath()
  }
}

/// A value that moves smoothly through points in time and stays at the last one.
struct Curve {
  let points: [(at: Double, value: Double)]
  init(_ points: (Double, Double)...) { self.points = points.map { (at: $0.0, value: $0.1) } }

  func callAsFunction(_ time: Double) -> Double {
    guard let first = points.first, let last = points.last else { return 0 }
    if time <= first.at { return first.value }
    if time >= last.at { return last.value }
    let next = points.firstIndex { $0.at > time } ?? points.count - 1
    let (a, b) = (points[next - 1], points[next])
    let part = (time - a.at) / (b.at - a.at)
    return a.value + (b.value - a.value) * part * part * (3 - 2 * part)
  }
}

/// Popps confirms something small: it opens its eyes, winks once and rests.
struct PoppsWink: View {
  let size: CGFloat
  @State private var start: Date?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let wink = Curve((0.45, 0), (0.62, 1.2), (0.76, 1))
  private static let smile = Curve((0.45, 0.8), (0.66, 1.1), (0.82, 1))
  static let length = 0.9

  var body: some View {
    TimelineView(.animation(paused: start == nil)) { time in
      let now = start.map { time.date.timeIntervalSince($0) } ?? Self.length
      PoppsFace(
        pose: PoppsPose(
          wink: Self.wink(now), smile: CGSize(width: Self.smile(now), height: Self.smile(now))),
        size: size)
    }
    .task {
      guard !reduceMotion else { return }
      start = .now
      try? await Task.sleep(for: .seconds(Self.length))
      start = nil
    }
  }
}
