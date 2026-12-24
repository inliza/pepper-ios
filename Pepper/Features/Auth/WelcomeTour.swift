import SwiftUI

/// What Popps does, told by the coin of its logo: it hops from one scene to the next.
struct WelcomeTour: View {
  static let pages: [(title: String, text: String)] = [
    ("Ponle orden a tu dinero", "Tus cuentas y tarjetas en un solo lugar"),
    ("Tu presupuesto, al día", "Mira cuánto te queda por categoría"),
    ("Pregúntale a Pepper", "Tu asistente con IA para tu dinero"),
    ("Llega a tus metas", "Paso a paso y con un plan claro"),
    ("Tu banco avisa, tú decides", "Confirma cada movimiento con un toque"),
  ]
  private struct Beat: Equatable {
    let page: Int
    let playing: Bool
  }

  let width: CGFloat
  @State private var page = 0
  @State private var drag = 0.0
  @State private var dragging = false
  @State private var intro = 0.0
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @Environment(\.scenePhase) private var phase

  private var current: Int { WelcomeStage.wrap(page) }

  var body: some View {
    VStack(spacing: 0) {
      Group {
        if reduced {
          WelcomeStage(position: Double(page), intro: 1, still: true).id(page).transition(.opacity)
        } else {
          WelcomeStage(position: Double(page) - drag, intro: intro, still: phase != .active)
        }
      }
      .scaleEffect(width / WelcomeStage.size.width, anchor: .topLeading)
      .frame(
        width: width, height: WelcomeStage.size.height * width / WelcomeStage.size.width,
        alignment: .topLeading
      )
      .accessibilityElement(children: .ignore).accessibilityLabel("Popps")
      captions.padding(.top, 18)
      dots.padding(.top, 20)
    }
    .contentShape(Rectangle())
    .gesture(swipe)
    .onAppear {
      withAnimation(.timingCurve(0.45, 0, 0.2, 1, duration: 1.5).delay(0.25)) { intro = 1 }
    }
    // Any change of page, by hand or not, starts the wait again.
    .task(id: Beat(page: page, playing: !dragging && !voiceOver && phase == .active)) {
      guard !dragging, !voiceOver, phase == .active else { return }
      try? await Task.sleep(for: .seconds(page == 0 ? 4.4 : 3.6))
      if !Task.isCancelled { move(1) }
    }
  }

  private var captions: some View {
    ZStack(alignment: .top) {
      ForEach(Self.pages.indices, id: \.self) { index in
        VStack(spacing: 6) {
          Text(Self.pages[index].title).font(.title2.bold()).foregroundStyle(Color.ink)
          Text(Self.pages[index].text).font(.body).foregroundStyle(Color.welcomeCaption)
        }
        .fixedSize(horizontal: false, vertical: true)
        .opacity(index == current ? 1 : 0)
        .offset(y: index == current || reduced ? 0 : 10)
        // One text leaves before the next one arrives, so they never overlap.
        .animation(
          index == current ? .easeOut(duration: 0.4).delay(0.3) : .easeOut(duration: 0.22),
          value: current
        )
        .accessibilityHidden(index != current)
      }
    }.multilineTextAlignment(.center)
  }

  private var dots: some View {
    HStack(spacing: 7) {
      ForEach(Self.pages.indices, id: \.self) { index in
        Capsule().fill(index == current ? Color.pepper : Color.pepperMintStrong)
          .frame(width: index == current ? 22 : 7, height: 7)
      }
    }
    .accessibilityElement().accessibilityLabel("Qué hace Popps")
    .accessibilityValue("\(current + 1) de \(Self.pages.count)")
    .accessibilityAdjustableAction { move($0 == .increment ? 1 : -1) }
  }

  private var swipe: some Gesture {
    DragGesture(minimumDistance: 12)
      .onChanged { value in
        guard dragging || abs(value.translation.width) > abs(value.translation.height) else {
          return
        }
        dragging = true
        if !reduced { drag = min(1, max(-1, value.translation.width / width)) }
      }
      .onEnded { value in
        guard dragging else { return }
        dragging = false
        let reach = value.predictedEndTranslation.width / width
        move(reach < -0.35 ? 1 : reach > 0.35 ? -1 : 0)
      }
  }

  private func move(_ step: Int) {
    let animation: Animation =
      reduced ? .easeInOut(duration: 0.35) : .timingCurve(0.4, 0, 0.2, 1, duration: 0.95)
    withAnimation(animation) {
      page += step
      drag = 0
    }
  }
}

/// Draws one instant. `position` counts scenes: 1.5 is halfway between the second and the third.
struct WelcomeStage: View, Animatable {
  static let size = CGSize(width: 320, height: 340)
  /// Where the coin rests in each scene, and its size.
  private static let rests: [(point: CGPoint, scale: Double)] = [
    (CGPoint(x: 247, y: 163), 0.95), (CGPoint(x: 100 + 176 * spent[1], y: 222), 0.72),
    (CGPoint(x: 178.4, y: 199.3), 1.1), (tip(goal), 0.9), (CGPoint(x: 246, y: 194), 0.85),
  ]
  private static let ring = (center: CGPoint(x: 160, y: 212), radius: 74.0)
  private static let goal = 0.72
  /// How much of each category is spent.
  private static let spent = [0.52, 0.7, 0.34]
  private static let logoWidth = 150.0
  private static let logoCoin = CGPoint(x: 85 + 52.04 * logoWidth / 341, y: 17.2 * logoWidth / 341)

  var position: Double
  /// 0 while the coin is still in the logo, 1 when it reached the first scene.
  var intro: Double
  var still = false

  nonisolated var animatableData: AnimatablePair<Double, Double> {
    get { AnimatablePair(position, intro) }
    set { (position, intro) = (newValue.first, newValue.second) }
  }

  nonisolated static func wrap(_ page: Int) -> Int { ((page % 5) + 5) % 5 }

  var body: some View {
    ZStack(alignment: .topLeading) {
      logo
      scene(0) { wallet($0) }
      scene(1) { budget($0) }
      scene(2) { pepper($0) }
      scene(3) { goalRing($0) }
      scene(4) { notice($0) }
      coin
    }.frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
  }

  /// Gives the content how present it is, from 0 to 1, so a drag also plays its details.
  @ViewBuilder private func scene(_ index: Int, @ViewBuilder _ content: (Double) -> some View)
    -> some View
  {
    let distance = remainder(position - Double(index), 5)
    let presence = max(0, 1 - abs(distance)) * (index == 0 ? intro : 1)
    if presence > 0.01 {
      content(presence)
        .frame(width: Self.size.width, height: Self.size.height)
        .opacity(ease((presence - 0.4) / 0.45))
        .offset(x: -distance * 90)
        .scaleEffect(0.92 + 0.08 * ease(presence))
    }
  }

  private func ease(_ value: Double) -> Double {
    let x = min(1, max(0, value))
    return x * x * (3 - 2 * x)
  }
  private static func tip(_ part: Double) -> CGPoint {
    let angle = part * 2 * .pi - .pi / 2
    return CGPoint(x: 160 + 74 * cos(angle), y: 212 + 74 * sin(angle))
  }

  // MARK: Coin

  private var coin: some View {
    let whole = position.rounded(.down)
    let part = position - whole
    let from = Self.rests[Self.wrap(Int(whole))]
    let to = Self.rests[Self.wrap(Int(whole) + 1)]
    let hop = 4 * part * (1 - part)
    var point = CGPoint(
      x: from.point.x + (to.point.x - from.point.x) * part,
      y: from.point.y + (to.point.y - from.point.y) * part - 82 * hop)
    var scale = from.scale + (to.scale - from.scale) * part + 0.12 * hop
    if intro < 1 {
      // Leaves the logo with a small jump and falls into the first scene.
      let start = Self.logoCoin
      point = CGPoint(
        x: start.x + (point.x - start.x) * intro,
        y: start.y + (point.y - start.y) * intro - 70 * intro * (1 - intro))
      scale = 0.28 + (scale - 0.28) * intro
    }
    let rest = (1 - hop) * intro
    return TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { time in
      let sway = still ? 0 : sin(time.date.timeIntervalSinceReferenceDate * 2.2) * 2.5 * rest
      Circle().fill(Color.pepperGold).frame(width: 38, height: 38).scaleEffect(scale)
        .position(x: point.x, y: point.y + sway)
    }.frame(width: Self.size.width, height: Self.size.height)
  }

  // MARK: Logo

  /// The word comes from the artwork. The face is drawn so that it can wink.
  private var logo: some View {
    let unit = Self.logoWidth / 341
    let wink = sin(min(1, intro * 2.5) * .pi)
    return ZStack(alignment: .topLeading) {
      Image("PepperLogo").resizable().frame(width: Self.logoWidth, height: 84 * unit)
        .mask(alignment: .trailing) { Rectangle().frame(width: 263 * unit) }
      Canvas { context, _ in
        context.scaleBy(x: unit, y: unit)
        context.translateBy(x: 34.5, y: 35)
        context.scaleBy(x: 1.15, y: 1.15)
        context.translateBy(x: -48.75, y: -53.5)
        let lift = 9 * (1 - 1.7 * wink)
        context.stroke(
          Path {
            $0.move(to: CGPoint(x: 26, y: 42))
            $0.addCurve(
              to: CGPoint(x: 43, y: 42), control1: CGPoint(x: 30, y: 42 - lift),
              control2: CGPoint(x: 39, y: 42 - lift))
          }, with: .color(.pepper), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        // Another coin grows in its place once the first one leaves.
        let radius = 10.5 * (intro == 0 ? 1 : ease((intro - 0.35) / 0.4))
        context.fill(
          Path(ellipseIn: CGRect(x: 64 - radius, y: 38 - radius, width: radius * 2, height: radius * 2)),
          with: .color(.pepperGold))
        let smile = Path {
          $0.move(to: CGPoint(x: 33, y: 58))
          $0.addCurve(to: CGPoint(x: 74, y: 53), control1: CGPoint(x: 43, y: 67), control2: CGPoint(x: 58, y: 66))
          $0.addCurve(to: CGPoint(x: 51, y: 78), control1: CGPoint(x: 73, y: 69), control2: CGPoint(x: 63, y: 78))
          $0.addCurve(to: CGPoint(x: 33, y: 58), control1: CGPoint(x: 41, y: 78), control2: CGPoint(x: 34, y: 70))
          $0.closeSubpath()
        }
        context.fill(smile, with: .color(.pepper))
        context.stroke(smile, with: .color(.pepper), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
      }.frame(width: 80 * unit, height: 84 * unit)
    }.offset(x: (Self.size.width - Self.logoWidth) / 2)
  }

  // MARK: Scenes

  private func amount(_ value: Double) -> String {
    "RD$" + Int(value).formatted(.number.locale(Locale(identifier: "en_US")))
  }

  private func wallet(_ presence: Double) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text("Disponible").font(.system(size: 14, weight: .medium, design: .rounded)).opacity(0.85)
      Text(amount(48_200 * ease(presence)))
        .font(.system(size: 29, weight: .bold, design: .rounded)).monospacedDigit()
      Spacer(minLength: 0)
      HStack(spacing: 9) {
        Capsule().fill(Color.white.opacity(0.9)).frame(width: 78 * ease(presence))
        Capsule().fill(Color.white.opacity(0.45)).frame(width: 46 * ease(presence))
        Capsule().fill(Color.white.opacity(0.25)).frame(width: 26 * ease(presence))
      }.frame(height: 9)
    }
    .foregroundStyle(.white).padding(22).frame(width: 232, height: 150, alignment: .leading)
    .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    .background {
      RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color.pepperMintStrong)
        .frame(width: 204, height: 150).offset(y: 15 * ease(presence))
    }
    .position(x: 160, y: 208)
  }

  private func budget(_ presence: Double) -> some View {
    let rows = [
      ("super", "Súper", "RD$3,850"), ("carro", "Carro", "RD$1,500"),
      ("salidas", "Salidas", "RD$3,300"),
    ]
    return ZStack {
      ForEach(rows.indices, id: \.self) { index in
        // The bars fill one after the other.
        let part = Self.spent[index] * ease((presence - 0.3 - 0.12 * Double(index)) / 0.46)
        let y = 146 + 66 * Double(index)
        Image("PepperExpense-" + rows[index].0).resizable().scaledToFit()
          .frame(width: 44, height: 44).position(x: 64, y: y)
        HStack(alignment: .firstTextBaseline) {
          Text(rows[index].1).font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.ink)
          Spacer(minLength: 0)
          Text("Quedan " + rows[index].2)
            .font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
            .foregroundStyle(Color.welcomeCaption)
        }.lineLimit(1).frame(width: 176).position(x: 188, y: y - 13)
        Capsule().fill(Color.pepperMintStrong).frame(width: 176, height: 12)
          .overlay(alignment: .leading) {
            Capsule().fill(Color.pepper).frame(width: 176 * part)
          }
          .position(x: 188, y: y + 10)
      }
    }
  }

  private func notice(_ presence: Double) -> some View {
    let rise = ease((presence - 0.45) / 0.55)
    return ZStack {
      RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.pepperChartBar)
        .frame(width: 184, height: 112).position(x: 160, y: 244)
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Supermercado").font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(Color.welcomeCaption)
          Text("RD$1,250").font(.system(size: 20, weight: .bold, design: .rounded))
            .foregroundStyle(Color.ink)
        }
        Spacer(minLength: 0)
      }
      .padding(14).frame(width: 156, height: 120, alignment: .topLeading)
      .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      .position(x: 160, y: 250 - 66 * rise)
      EnvelopeFront().fill(Color.pepperGreen).frame(width: 184, height: 112)
        .position(x: 160, y: 244)
    }
  }

  private func pepper(_ presence: Double) -> some View {
    let talk = ease((presence - 0.6) / 0.4)
    return ZStack {
      PepperChile().frame(width: 190, height: 190).position(x: 160, y: 217)
      Text("¿Me alcanza?").font(.system(size: 15, weight: .semibold, design: .rounded))
        .foregroundStyle(Color.ink).padding(.horizontal, 15).padding(.vertical, 10)
        .background(
          Color.pepperMintStrong,
          in: UnevenRoundedRectangle(
            topLeadingRadius: 19, bottomLeadingRadius: 5, bottomTrailingRadius: 19,
            topTrailingRadius: 19, style: .continuous)
        )
        .scaleEffect(0.5 + 0.5 * talk, anchor: .bottomLeading).opacity(talk)
        .position(x: 244, y: 142)
    }
  }

  private func goalRing(_ presence: Double) -> some View {
    let part = Self.goal * ease((presence - 0.2) / 0.8)
    return ZStack {
      Circle().stroke(Color.pepperMintStrong, lineWidth: 22)
      Circle().trim(from: 0, to: part)
        .stroke(Color.pepper, style: StrokeStyle(lineWidth: 22, lineCap: .round))
        .rotationEffect(.degrees(-90))
      VStack(spacing: 0) {
        Text("\(Int((part * 100).rounded()))%")
          .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
          .foregroundStyle(Color.ink)
        Text("Tu viaje").font(.system(size: 13, weight: .medium, design: .rounded))
          .foregroundStyle(Color.welcomeCaption)
      }
    }
    .frame(width: Self.ring.radius * 2, height: Self.ring.radius * 2)
    .position(Self.ring.center)
  }
}

/// The pocket of an envelope, open at the top.
private struct EnvelopeFront: Shape {
  func path(in rect: CGRect) -> Path {
    let radius = 20.0
    return Path { path in
      path.move(to: CGPoint(x: rect.minX, y: rect.minY + 14))
      path.addLine(to: CGPoint(x: rect.midX - 10, y: rect.midY + 14))
      path.addQuadCurve(
        to: CGPoint(x: rect.midX + 10, y: rect.midY + 14),
        control: CGPoint(x: rect.midX, y: rect.midY + 21))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 14))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
      path.addQuadCurve(
        to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
      path.addQuadCurve(
        to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
      path.closeSubpath()
    }
  }
}
