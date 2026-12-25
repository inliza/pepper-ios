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
  let caption: String
  let amount: Amount
  let currency: String

  var body: some View {
    VStack(spacing: 2) {
      Text(caption).font(.subheadline).foregroundStyle(Color.welcomeCaption)
        .multilineTextAlignment(.center)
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

extension BankAlert {
  /// The account of the notice, as it reads in the rest of the app.
  func accountFact(_ label: String) -> LinkFact {
    let currency = draft.currency ?? ""
    return LinkFact(
      tile: account?.kind == "credit_card" ? "TC" : currency == "DOP" ? "RD" : String(currency.prefix(2)),
      label: label, text: accountText ?? "")
  }
}

/// Something the movement can go with.
struct LinkOption: Identifiable {
  let id: String
  let name, detail: String
  let art: LinkArt
  let likely: Bool
  /// What Pepper says when it looks alike.
  let question: String
  /// Shown once it is chosen.
  let chosenName, result: String
}

/// Pepper points out what looks alike. When nothing does, only a quiet row stays.
struct PepperLink: View {
  let options: [LinkOption]
  /// The button of the suggestion.
  let action: String
  /// The quiet row, which opens the list.
  let manual: String
  @Binding var chosen: String?
  var suggests = true
  @State private var dismissed = false
  @State private var listing = false
  @Environment(\.dynamicTypeSize) private var size
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Group {
      if let option = options.first(where: { $0.id == chosen }) {
        bubble { done(option) }
      } else if suggests, !dismissed, let option = options.first(where: \.likely) {
        bubble { ask(option) }
      } else if !options.isEmpty {
        Button { listing = true } label: {
          HStack {
            Text(manual)
            Spacer(minLength: 6)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
              .foregroundStyle(Color.welcomeCaption)
          }.padding(.horizontal, 14).frame(minHeight: 50).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.top, 8)
      }
    }
    .sheet(isPresented: $listing) { list }
  }

  private func bubble<Inside: View>(@ViewBuilder _ inside: () -> Inside) -> some View {
    VStack(alignment: .leading, spacing: 10, content: inside)
      .padding(.top, 25).padding([.horizontal, .bottom], 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.pepperMint, in: RoundedRectangle(cornerRadius: 24))
      .overlay(alignment: .topLeading) {
        Image("pepper-asistente-blanco").resizable().scaledToFit().frame(width: 28, height: 28)
          .frame(width: 38, height: 38).background(Color.pepperGreen, in: Circle())
          .padding(3).background(Color.pepperHomeSurface, in: Circle())
          .offset(x: 14, y: -22).accessibilityHidden(true)
      }
      .padding(.top, 34)
      .accessibilityElement(children: .contain).accessibilityIdentifier("pepperLink")
  }

  @ViewBuilder private func ask(_ option: LinkOption) -> some View {
    Text(option.question).fixedSize(horizontal: false, vertical: true)
    card {
      LinkArtView(art: option.art, size: 34)
      names(option.name, option.detail)
      Spacer(minLength: 0)
    }
    let layout = size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 6))
    layout {
      Button { choose(option.id) } label: {
        Text(action).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
          .padding(.horizontal, 22).frame(minHeight: 44)
          .background(Color.pepperGreen, in: Capsule())
      }
      Button { withAnimation(motion) { dismissed = true } } label: {
        Text("Ahora no").font(.subheadline).foregroundStyle(Color.pepper)
          .padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
      }
    }.buttonStyle(.plain)
  }

  private func done(_ option: LinkOption) -> some View {
    card {
      Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(.white)
        .frame(width: 34, height: 34).background(Color.pepperGreen, in: Circle())
        .accessibilityHidden(true)
      names(option.chosenName, option.result)
      Spacer(minLength: 0)
      Button { choose(nil) } label: {
        Text("Quitar").font(.subheadline).foregroundStyle(Color.pepper)
          .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
  }

  private func card<Inside: View>(@ViewBuilder _ inside: () -> Inside) -> some View {
    HStack(spacing: 10, content: inside)
      .padding(.horizontal, 11).padding(.vertical, 9)
      .background(Color.pepperCardPaper, in: RoundedRectangle(cornerRadius: 18))
  }

  private func names(_ name: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(name).rowName()
      Text(detail).font(.footnote).foregroundStyle(Color.welcomeCaption).monospacedDigit()
    }.accessibilityElement(children: .combine)
  }

  private var motion: Animation? { reduceMotion ? nil : .snappy }
  private func choose(_ id: String?) {
    withAnimation(motion) {
      chosen = id
      // Taking it off is also an answer to the suggestion.
      dismissed = true
    }
  }

  private var list: some View {
    PepperSheet(title: manual) {
      VStack(spacing: 6) {
        ForEach(options) { option in
          if option.id != options.first?.id { BudgetLine() }
          Button {
            listing = false
            choose(option.id)
          } label: {
            HStack(spacing: 11) {
              LinkArtView(art: option.art, size: 38)
              names(option.name, option.detail)
              Spacer(minLength: 0)
            }.frame(minHeight: 50).contentShape(Rectangle())
          }.buttonStyle(.plain)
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
        question: "Te llegó un aviso parecido" + alert.difference(from: link) + ". ¿Es este?",
        chosenName: "Con el aviso del banco", result: "Saldrá de tu Bandeja")
    }
  }

  func alert(_ code: String?) -> BankAlert? { alerts.first { $0.code == code } }
}
