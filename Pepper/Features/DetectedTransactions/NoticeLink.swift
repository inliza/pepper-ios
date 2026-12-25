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

  /// ", con US$300 menos", or nothing when the amounts are the same.
  func difference(from link: NoticeLink) -> String {
    guard let amount = draft.amount?.value, amount != link.amount.value else { return "" }
    let gap = amount - link.amount.value
    return ", con " + Amount(value: abs(gap)).text(link.currency) + (gap < 0 ? " menos" : " más")
  }

  /// What happens to the deposit or bill once the notice is confirmed.
  func result(with link: NoticeLink) -> String {
    if isIncome { return "Quedará como recibido" }
    guard !link.settles, let amount = draft.amount?.value else { return "Quedará pagado" }
    return "Quedarán " + Amount(value: link.amount.value - amount).text(link.currency) + " pendientes"
  }

  var day: String { draft.occurred_at.map { LocalDay.text($0, format: "d MMM") } ?? "" }

  /// Who is on the other side, without repeating "Transferencia de".
  var party: (label: String, name: String) {
    for (start, label) in [("Transferencia de ", "De"), ("Transferencia a ", "Para")]
    where draft.description?.hasPrefix(start) == true {
      let name = String((draft.description ?? "").dropFirst(start.count))
      return (label, name == name.uppercased() ? name.localizedCapitalized : name)
    }
    return (draft.card != nil || account?.kind == "credit_card" ? "En" : "Concepto", title)
  }
}
