import Foundation

/// An expected deposit or bill that a bank notice may be. The server finds them.
struct NoticeLink: Decodable, Identifiable, Equatable, Sendable {
  /// Points to a deposit by its schedule and day, or to a bill.
  struct Ref: Codable, Hashable, Sendable {
    var income_schedule_id, expected_on, commitment_id: String?
  }
  let ref: Ref
  let description, due_on, currency: String
  let amount: Amount
  /// Close in date and amount, or linked before to the same payer.
  let likely: Bool
  /// Nothing stays pending after linking it.
  let settles: Bool
  /// "income" or "expense", and where a deposit is expected. Missing in the answers of an older server.
  var kind, account_id: String?

  /// Tells it apart in a list.
  var key: String { ref.commitment_id ?? (ref.income_schedule_id ?? "") + "/" + due_on }
  var id: Ref { ref }

  static func == (a: NoticeLink, b: NoticeLink) -> Bool { a.ref == b.ref }
}

extension ExpectedDeposit {
  var link: NoticeLink.Ref {
    NoticeLink.Ref(income_schedule_id: income_schedule_id, expected_on: expected_on)
  }
}
extension Payment {
  var link: NoticeLink.Ref { NoticeLink.Ref(commitment_id: id) }
}

extension BankAlert {
  /// Ready to be recorded with this deposit or bill.
  func link(to ref: NoticeLink.Ref) -> NoticeLink? {
    guard isPending, !hasMatches, blocker() == nil else { return nil }
    return links?.first { $0.ref == ref }
  }

  /// "US$200 menos", or what a partial payment leaves. Nil when the amounts are the same.
  func gap(from link: NoticeLink) -> String? {
    guard let amount = draft.amount?.value, amount != link.amount.value else { return nil }
    let gap = amount - link.amount.value
    let text = Amount(value: abs(gap)).text(link.currency)
    if gap < 0, !isIncome, !link.settles { return "quedan " + text }
    return text + (gap < 0 ? " menos" : " más")
  }

  /// "¿Es tu Pago mensual?" or "¿Es tu pago de Internet?"
  func question(about link: NoticeLink) -> String {
    let named = takes(link) || ConceptArt.words(link.description).first == "pago"
    return "¿Es tu " + (named ? "" : "pago de ") + link.description + "?"
  }

  /// Whether it goes with a deposit. The link says it when the notice does not.
  private func takes(_ link: NoticeLink) -> Bool { link.kind.map { $0 == "income" } ?? isIncome }

  func art(_ link: NoticeLink) -> LinkArt {
    .concept(link.description, category: takes(link) ? "ingreso" : nil)
  }
  func option(_ link: NoticeLink) -> LinkOption {
    LinkOption(
      id: link.key, name: link.description,
      detail: link.amount.text(link.currency) + " · " + LocalDay.text(link.due_on, format: "d MMM"),
      art: art(link), likely: link.likely,
      question: question(about: link), answer: "Va con " + link.description)
  }

  static let ownMoney = "Al confirmar, indicas que el dinero es tuyo."

  var day: String { draft.occurred_at.map { LocalDay.text($0, format: "d MMM") } ?? "" }

  /// Who is on the other side, without repeating "Transferencia de".
  var party: (label: String, name: String) {
    guard let description = draft.description else { return ("Concepto", title) }
    let other = Counterpart(description)
    return (other.label(income: isIncome), Counterpart.calm(other.name))
  }
}
