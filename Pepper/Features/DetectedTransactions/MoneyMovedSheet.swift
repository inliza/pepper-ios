import SwiftUI

/// Popps shows where the money went once it is recorded, and closes by itself.
struct MoneyMovedSheet: View {
  let move: MoneyMove
  let model: DashboardModel
  /// The data after recording it, or nil when it still has to be read.
  let closed: (Dashboard?) -> Void
  @State private var before: Dashboard?
  @State private var after: Dashboard?
  @State private var unread = false
  @State private var start: Date?
  @State private var landed = false
  @State private var arrived = false
  @State private var leaving = false
  @State private var done = false
  @AppStorage("pepper.home.balanceHidden") private var hidden = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

  static let stays = 3.2

  init(move: MoneyMove, model: DashboardModel, closed: @escaping (Dashboard?) -> Void) {
    self.move = move
    self.model = model
    self.closed = closed
    _before = State(initialValue: model.data)
  }

  var body: some View {
    let facts = [
      unread ? nil : move.accountFact(before: before, after: after),
      unread && !move.isLinked ? nil : move.otherFact(before: before, after: after),
    ]
    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: 0) {
          TimelineView(.animation(paused: start == nil)) { time in
            MoneyStage(
              from: move.from, to: move.to,
              time: start.map { time.date.timeIntervalSince($0) }
                ?? (arrived ? MoneyScene.rests : 0))
          }
          VStack(spacing: 2) {
            Text(move.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
              .accessibilityAddTraits(.isHeader)
            LinkFigure(amount: move.amount, currency: move.currency)
          }.padding(.bottom, 14)
          if facts.contains(where: { $0 != nil }) {
            VStack(spacing: 8) {
              if let fact = facts[0] { row(fact, changed: landed) }
              if facts[0] != nil, facts[1] != nil { BudgetLine().padding(.leading, 49) }
              if let fact = facts[1] { row(fact, changed: arrived) }
            }.pepperCard()
          }
        }.padding(.top, 40).padding(.horizontal, 24).padding(.bottom, 14)
      }.scrollBounceBehavior(.basedOnSize)
      Button("Listo", action: close)
        .buttonStyle(PepperPrimaryButton())
        .overlay {
          GeometryReader { box in
            Rectangle().fill(.white.opacity(0.18)).frame(width: leaving ? box.size.width : 0)
          }.clipShape(Capsule()).allowsHitTesting(false).accessibilityHidden(true)
        }
        .opacity(arrived ? 1 : 0).disabled(!arrived)
        .padding(.horizontal, 24).padding(.bottom, 12)
    }
    .foregroundStyle(Color.ink)
    .background(Color.pepperHomeSurface.ignoresSafeArea())
    .presentationDragIndicator(.visible).presentationCornerRadius(34)
    .sensoryFeedback(.success, trigger: landed)
    .task {
      after = await model.peek()
      if !Task.isCancelled { unread = after == nil }
    }
    .task { await play() }
    .onDisappear(perform: close)
  }

  private func row(_ fact: MoneyMove.Fact, changed: Bool) -> some View {
    let changed = changed && fact.after != nil
    let mask = hidden && !fact.isStatus
    return HStack(spacing: 11) {
      MoneyMark(mark: fact.mark, size: 38)
      VStack(alignment: .leading, spacing: 2) {
        Text(fact.label).font(.footnote).foregroundStyle(Color.welcomeCaption)
        Text(mask ? "••••" : (changed ? fact.after : nil) ?? fact.before).monospacedDigit()
          .contentTransition(fact.isStatus ? .opacity : .numericText())
        if let spent = fact.spent { BudgetBar(fraction: changed ? spent[1] : spent[0]) }
      }
      Spacer(minLength: 0)
    }
    .frame(minHeight: 44)
    .animation(reduceMotion ? nil : .snappy(duration: 0.6), value: changed)
    .accessibilityElement(children: .combine)
  }

  private func play() async {
    if reduceMotion {
      landed = true
      arrived = true
    } else {
      start = .now
      try? await Task.sleep(for: .seconds(MoneyScene.lands))
      landed = true
      try? await Task.sleep(for: .seconds(MoneyScene.arrives - MoneyScene.lands))
      withAnimation(.easeOut(duration: 0.2)) { arrived = true }
      try? await Task.sleep(for: .seconds(MoneyScene.rests - MoneyScene.arrives))
      start = nil
    }
    guard !Task.isCancelled else { return }
    AccessibilityNotification.Announcement(move.title + ", " + move.amount.text(move.currency)).post()
    // Whoever listens to the screen closes it when ready.
    guard !voiceOver else { return }
    withAnimation(reduceMotion ? nil : .linear(duration: Self.stays)) { leaving = true }
    try? await Task.sleep(for: .seconds(Self.stays))
    if !Task.isCancelled { close() }
  }

  private func close() {
    guard !done else { return }
    done = true
    closed(after)
  }
}

struct MoneyMark: View {
  let mark: MoneyMove.Mark
  let size: CGFloat

  var body: some View {
    switch mark {
    case .letters(let text): LetterTile(text: text, size: size)
    case .drawing(let art): LinkArtView(art: art, size: size)
    }
  }
}

/// The account, Popps and the destination, at one moment of the trip.
private struct MoneyStage: View {
  let from, to: MoneyMove.End
  let time: Double

  private static let face = CGFloat(144), disc = CGFloat(70), top = CGFloat(88)

  var body: some View {
    let ends = MoneyScene.ends(time)
    GeometryReader { box in
      let width = box.size.width
      ZStack(alignment: .topLeading) {
        Ellipse().fill(Color.ink.opacity(0.08 * MoneyScene.shown(time))).frame(width: 76, height: 9)
          .position(x: width / 2, y: Self.face + 4)
        end(from, scale: MoneyScene.dip(time), arriving: false)
          .position(x: 50, y: Self.top + 58).offset(x: -30 * (1 - ends)).opacity(ends)
        end(to, scale: MoneyScene.pulse(time), arriving: true)
          .position(x: width - 50, y: Self.top + 58).offset(x: 30 * (1 - ends)).opacity(ends)
        PoppsFace(pose: MoneyScene.pose(time), size: Self.face)
          .scaleEffect(
            x: MoneyScene.size(time) * MoneyScene.wide(time),
            y: MoneyScene.size(time) * MoneyScene.tall(time), anchor: UnitPoint(x: 0.5, y: 0.88))
          .rotationEffect(.degrees(MoneyScene.tilt(time)), anchor: UnitPoint(x: 0.5, y: 0.88))
          .offset(y: MoneyScene.rise(time)).opacity(MoneyScene.shown(time))
          .position(x: width / 2, y: Self.face / 2)
        if let flight = MoneyScene.flight(time) {
          coin(flight, width: width)
        }
      }
    }
    .frame(height: Self.top + 124).accessibilityHidden(true)
  }

  private func end(_ end: MoneyMove.End, scale: Double, arriving: Bool) -> some View {
    VStack(spacing: 7) {
      MoneyMark(mark: end.mark, size: 44)
        .frame(width: Self.disc, height: Self.disc).background(Color.pepperMint, in: Circle())
        .scaleEffect(scale)
        .background {
          if arriving {
            let wave = MoneyScene.wave(time)
            Circle().stroke(Color.pepper, lineWidth: 3).scaleEffect(1 + 0.55 * wave)
              .opacity(wave > 0 ? 0.7 * (1 - wave) : 0)
          }
        }
        .overlay(alignment: .bottomTrailing) {
          if arriving {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
              .foregroundStyle(.white).frame(width: 24, height: 24)
              .background(Color.pepperGreen, in: Circle())
              .padding(3).background(Color.pepperHomeSurface, in: Circle())
              .scaleEffect(MoneyScene.tick(time)).offset(x: 7, y: 5)
          }
        }
      Text(end.name).font(.system(size: 13)).foregroundStyle(Color.welcomeCaption)
        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        .frame(width: 100, height: 34, alignment: .top)
    }.frame(height: 116, alignment: .top)
  }

  private func coin(_ flight: (outbound: Bool, part: Double), width: CGFloat) -> some View {
    let part = flight.part
    let disc = Self.top + Self.disc / 2
    let eye = CGPoint(
      x: width / 2 + (PoppsFace.eye.x - 0.5) * Self.face, y: PoppsFace.eye.y * Self.face)
    let a = flight.outbound ? eye : CGPoint(x: 50, y: disc)
    let b = flight.outbound ? CGPoint(x: width - 50, y: disc) : eye
    let size = PoppsFace.coinWidth * Self.face
      * (flight.outbound ? 0.95 - 0.45 * part : 0.55 + 0.45 * part)
    return Circle().fill(Color.pepperGold).frame(width: size, height: size)
      .position(
        x: a.x + (b.x - a.x) * part,
        y: a.y + (b.y - a.y) * part - 4 * 45 * part * (1 - part))
  }
}

extension DashboardModel {
  /// Closes the sheet and then shows the new figures, so they change once they can be seen.
  func settle(_ next: Dashboard?, after dismiss: DismissAction) {
    dismiss()
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      if let next { withAnimation(.snappy) { show(next) } } else { await reload() }
    }
  }
}
