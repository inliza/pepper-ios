import SwiftUI

/// What stands for a movement at the top of its sheet.
enum LinkArt: Equatable {
  case coin, notice
  case concept(String, category: String?)
}

struct LinkArtView: View {
  let art: LinkArt
  let size: CGFloat

  var body: some View {
    switch art {
    case .coin: HomeIllustration(asset: ConceptArt.moneda.asset, size: size)
    case .notice: HomeIllustration(asset: "PepperHome-aviso", size: size)
    case .concept(let name, let category): ConceptIcon(name: name, category: category, size: size)
    }
  }
}

/// One drawing, or two joined by the coin when the movement goes with something.
struct LinkHero: View {
  let art: LinkArt
  let from: LinkArt
  let to: LinkArt?
  /// Kept while the pair fades out.
  @State private var last: LinkArt?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private struct Hop { var x = CGFloat.zero, y = CGFloat.zero }

  var body: some View {
    let joined = to != nil
    ZStack {
      LinkArtView(art: art, size: 92).opacity(joined ? 0 : 1).scaleEffect(joined ? 0.6 : 1)
      HStack(spacing: 0) {
        ring(from)
        Line().stroke(Color.pepperMintStrong, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 7]))
          .frame(width: 74, height: 3)
        ring(to ?? last ?? art)
      }
      .overlay { coin(joined) }
      .opacity(joined ? 1 : 0).scaleEffect(joined ? 1 : 0.85)
    }
    .frame(height: 104).frame(maxWidth: .infinity)
    .animation(reduceMotion ? nil : .spring(duration: 0.4), value: joined)
    .onChange(of: to) { if let to { last = to } }
    .accessibilityHidden(true)
  }

  private func ring(_ art: LinkArt) -> some View {
    LinkArtView(art: art, size: 46).frame(width: 76, height: 76)
      .background(Color.pepperMint, in: Circle())
  }

  private func coin(_ joined: Bool) -> some View {
    HomeIllustration(asset: ConceptArt.moneda.asset, size: 38)
      .keyframeAnimator(initialValue: Hop(), trigger: reduceMotion ? false : joined) { view, hop in
        view.offset(x: hop.x, y: hop.y)
      } keyframes: { _ in
        KeyframeTrack(\.x) {
          MoveKeyframe(-75)
          CubicKeyframe(-40, duration: 0.3)
          CubicKeyframe(0, duration: 0.3)
        }
        KeyframeTrack(\.y) {
          CubicKeyframe(-36, duration: 0.3)
          CubicKeyframe(0, duration: 0.3)
          CubicKeyframe(-9, duration: 0.12)
          SpringKeyframe(0, duration: 0.25, spring: .bouncy)
        }
      }
  }

  private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
      Path { $0.move(to: CGPoint(x: 4, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
  }
}

/// The figure of a movement that cannot be typed over.
struct LinkFigure: View {
  var caption: String?
  let amount: Amount
  let currency: String

  var body: some View {
    VStack(spacing: 2) {
      if let caption {
        Text(caption).font(.subheadline).foregroundStyle(Color.welcomeCaption)
          .multilineTextAlignment(.center)
      }
      HStack(spacing: 5) {
        Text(currency == "DOP" ? "RD$" : currency == "USD" ? "US$" : currency)
          .font(.title2.bold()).foregroundStyle(Color.welcomeCaption)
        Text(amount.value.formatted(
          .number.locale(Locale(identifier: "es_DO")).precision(.fractionLength(0...2))))
          .font(.system(size: 48, weight: .bold)).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
      }
      .accessibilityElement(children: .ignore).accessibilityLabel(amount.text(currency))
      .accessibilityAddTraits(.isStaticText)
    }.frame(maxWidth: .infinity)
  }
}

/// A fact of the notice, with its letters in front.
struct LinkFact: View {
  let tile, label, text: String

  var body: some View {
    HStack(spacing: 11) {
      LetterTile(text: tile)
      VStack(alignment: .leading, spacing: 2) {
        Text(label).font(.footnote).foregroundStyle(Color.welcomeCaption)
        Text(text).rowName()
      }.multilineTextAlignment(.leading)
      Spacer(minLength: 0)
    }.frame(minHeight: 44).accessibilityElement(children: .combine)
  }
}

/// The limit among those facts, picked from a list. `limits` is empty when there is nothing to pick.
struct LimitFact: View {
  let limit: LimitChoice.Limit?
  /// A category without a limit, when the notice already has one.
  let category: String?
  let limits: [LinkOption]
  let showsLeft: Bool
  /// Nil leaves it without any.
  let pick: (String?) -> Void
  @State private var listing = false

  private var name: String? { limit?.category ?? category }
  private var label: String {
    guard limit != nil || category == nil else { return "Categoría" }
    return ["Presupuesto", showsLeft ? limit?.left : nil].compactMap { $0 }.joined(separator: " · ")
  }

  var body: some View {
    if limits.isEmpty {
      if let category { LinkFact(tile: ConceptArt.initial(category) ?? "·", label: "Categoría", text: category) }
    } else {
      Button { listing = true } label: {
        HStack(spacing: 11) {
          LetterTile(text: name.map { ConceptArt.initial($0) ?? "·" } ?? "+")
          VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).monospacedDigit().foregroundStyle(Color.welcomeCaption)
            Text(name ?? "Elegir un límite").rowName()
              .foregroundStyle(name == nil ? AnyShapeStyle(Color.welcomeCaption) : AnyShapeStyle(.foreground))
          }.multilineTextAlignment(.leading)
          Spacer(minLength: 0)
          Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            .foregroundStyle(Color.welcomeCaption).accessibilityHidden(true)
        }.frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("limitFact")
        .sheet(isPresented: $listing) {
          LinkList(title: "¿De qué límite sale?", options: limits + none, selected: limit?.category_id) { id in
            listing = false
            pick(id.isEmpty ? nil : id)
          }
        }
    }
  }

  private var none: [LinkOption] {
    guard name != nil else { return [] }
    return [LinkOption(
      id: "", name: "Ninguno", detail: "Queda sin categoría", art: .coin, likely: false,
      question: "", answer: "")]
  }
}

/// The concept among those facts, written right there.
struct ConceptFact: View {
  @Binding var concept: String
  var required = false
  var focused: () -> Void = {}
  @FocusState private var editing: Bool

  var body: some View {
    HStack(spacing: 11) {
      LetterTile(text: ConceptArt.initial(concept) ?? "+")
      VStack(alignment: .leading, spacing: 2) {
        Text("Concepto").font(.footnote).foregroundStyle(Color.welcomeCaption)
          .accessibilityHidden(true)
        TextField(required ? "Requerido" : "Opcional", text: $concept)
          .rowName().tint(.pepper).focused($editing).submitLabel(.done)
          .accessibilityLabel("Concepto").accessibilityIdentifier("conceptField")
      }
      if !editing {
        Image(systemName: "pencil").font(.subheadline).foregroundStyle(Color.welcomeCaption)
          .accessibilityHidden(true)
      }
    }.frame(minHeight: 44).contentShape(Rectangle()).onTapGesture { editing = true }
      .onChange(of: editing) { if editing { focused() } }
  }
}

extension BankAlert {
  /// The account of the notice, as it reads in the rest of the app.
  func accountFact(_ label: String) -> LinkFact {
    LinkFact(tile: accountLetters, label: label, text: accountText ?? "")
  }
  var accountLetters: String {
    let currency = draft.currency ?? ""
    return account?.kind == "credit_card" ? "TC" : currency == "DOP" ? "RD" : String(currency.prefix(2))
  }
}

/// Pepper's face when it speaks: the coin hops twice as the message shows up, and then rests.
struct PepperHop: View {
  var size: CGFloat = 32
  @State private var shown = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    // The units of the artwork, whose coin is at (59.7, 40.7) with a radius of 11.
    let unit = size * 0.76 / 100
    ZStack {
      PepperChile(color: .white).frame(width: 100 * unit, height: 100 * unit)
      Circle().fill(Color.pepperGold).frame(width: 22 * unit, height: 22 * unit)
        .keyframeAnimator(initialValue: CGFloat.zero, trigger: shown) { coin, height in
          coin.offset(y: -height)
        } keyframes: { _ in
          // The sheet is still sliding in.
          LinearKeyframe(0, duration: 0.7)
          CubicKeyframe(size * 0.32, duration: 0.17)
          CubicKeyframe(0, duration: 0.17)
          CubicKeyframe(size * 0.22, duration: 0.15)
          CubicKeyframe(0, duration: 0.15)
        }
        .offset(x: 9.7 * unit, y: -9.3 * unit)
    }
    .frame(width: size, height: size).background(Color.pepperGreen, in: Circle())
    .onAppear { if !reduceMotion { shown = true } }
    .accessibilityHidden(true)
  }
}

/// Something the movement can go with.
struct LinkOption: Identifiable {
  let id: String
  let name, detail: String
  let art: LinkArt
  let likely: Bool
  /// What Pepper asks when it looks alike, and what it says once chosen.
  let question, answer: String
}

/// Pepper asks about the option that looks alike, in one line under the figure.
struct PepperNudge: View {
  let options: [LinkOption]
  @Binding var chosen: String?
  var suggests = true
  @Environment(\.dynamicTypeSize) private var size
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let picked = options.first { $0.id == chosen }
    if let option = picked ?? (suggests ? options.first(where: \.likely) : nil) {
      let layout = size.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 9))
      layout {
        HStack(spacing: 9) {
          PepperHop()
          Text(picked == nil ? option.question : option.answer).font(.subheadline)
            .lineLimit(size.isAccessibilitySize ? nil : 2).fixedSize(horizontal: false, vertical: true)
        }
        Button {
          withAnimation(reduceMotion ? nil : .snappy) { chosen = picked == nil ? option.id : nil }
        } label: {
          Text(picked == nil ? "Asociar" : "Quitar").font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.pepper).fixedSize()
            .padding(.horizontal, 13).frame(minHeight: 34)
            .background(Color.pepperMintStrong, in: Capsule())
            .contentShape(Capsule().inset(by: -5))
        }.buttonStyle(.plain)
      }
      .padding(6).background(Color.pepperMint, in: RoundedRectangle(cornerRadius: 23))
      .frame(maxWidth: .infinity)
      .transition(.opacity)
      .accessibilityElement(children: .contain).accessibilityIdentifier("pepperNudge")
    }
  }
}

/// The quiet row that opens the list, for what Pepper did not ask about.
struct LinkRow: View {
  let options: [LinkOption]
  /// "Asociar a un cobro", or "Elegir otro cobro" when one is already suggested.
  let title, other: String
  @Binding var chosen: String?
  var suggests = true
  @State private var listing = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var suggested: Bool { suggests && options.contains(where: \.likely) }
  private var label: String { suggested ? other : title }

  var body: some View {
    Group {
      if !options.contains(where: { $0.id == chosen }), options.count > (suggested ? 1 : 0) {
        Button { listing = true } label: {
          HStack {
            Text(label)
            Spacer(minLength: 6)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
              .foregroundStyle(Color.welcomeCaption)
          }.padding(.horizontal, 14).frame(minHeight: 50).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.top, 8)
      }
    }
    .sheet(isPresented: $listing) {
      LinkList(title: label, options: options) { id in
        listing = false
        withAnimation(reduceMotion ? nil : .snappy) { chosen = id }
      }
    }
  }
}

/// Everything the movement can go with, to pick one.
struct LinkList: View {
  let title: String
  let options: [LinkOption]
  var selected: String?
  let pick: (String) -> Void

  var body: some View {
    PepperSheet(title: title) {
      VStack(spacing: 6) {
        ForEach(options) { option in
          if option.id != options.first?.id { BudgetLine() }
          Button { pick(option.id) } label: {
            HStack(spacing: 11) {
              LinkArtView(art: option.art, size: 38)
              VStack(alignment: .leading, spacing: 2) {
                Text(option.name).rowName()
                Text(option.detail).font(.footnote).foregroundStyle(Color.welcomeCaption)
                  .monospacedDigit()
              }
              Spacer(minLength: 0)
              if option.id == selected {
                Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(Color.pepper)
                  .accessibilityHidden(true)
              }
            }.frame(minHeight: 50).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(option.id == selected ? .isSelected : [])
        }
      }.pepperCard()
    }.presentationDetents([.medium, .large])
  }
}

/// The notices of the inbox that may be a deposit or a bill, for the sheet that records it.
struct NoticeChoice {
  let ref: NoticeLink.Ref
  let alerts: [BankAlert]

  init(_ ref: NoticeLink.Ref, in items: [BankAlert]?) {
    self.ref = ref
    alerts = (items ?? []).filter { $0.link(to: ref) != nil }
  }

  var options: [LinkOption] {
    alerts.compactMap { alert in
      guard let link = alert.link(to: ref) else { return nil }
      return LinkOption(
        id: alert.code, name: alert.party.name,
        detail: (alert.draft.amount?.text(link.currency) ?? "") + " · " + alert.day,
        art: .notice, likely: link.likely,
        question: "¿Es el aviso de " + (alert.draft.amount?.text(link.currency) ?? "") + "?",
        answer: "Con el aviso del banco")
    }
  }

  func alert(_ code: String?) -> BankAlert? { alerts.first { $0.code == code } }

  /// "Recibido el 12 dic · US$200 menos", for the figure of a chosen notice.
  func caption(_ verb: String, _ alert: BankAlert) -> String {
    let gap = alert.link(to: ref).flatMap(alert.gap)
    return verb + " el " + alert.day + (gap.map { " · " + $0 } ?? ", según tu banco")
  }
}
