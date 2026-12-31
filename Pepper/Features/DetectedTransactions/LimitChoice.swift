import Foundation

/// The limits of the month that an expense may come out of, and the one its words point to.
struct LimitChoice {
  typealias Limit = MonthBudget.Category
  /// `named` when the words have its whole name. Otherwise it only looks alike and Pepper asks.
  struct Hint: Equatable {
    let id: String
    let named: Bool
    /// The user wrote it, instead of the bank.
    let written: Bool
  }

  let limits: [Limit]

  init(_ budget: MonthBudget?, currency: String?) {
    limits = (budget?.limited ?? []).filter { $0.category_id != nil && $0.currency == currency }
  }

  subscript(id: String?) -> Limit? { id.flatMap { id in limits.first { $0.category_id == id } } }

  /// The whole name decides first, as in the server. Then what looks alike. What the user wrote says
  /// more than the merchant, which is only read when the concept says nothing.
  func hint(concept: String?, merchant: String?) -> Hint? {
    let texts = [(concept, true), (merchant, false)].compactMap { text, written in text.map { ($0, written) } }
    for (text, written) in texts {
      let named = limits.filter { Self.contains(text, $0.category) }
      if !named.isEmpty {
        let longest = named.map { ConceptArt.words($0.category).count }.max()
        return Self.only(named.filter { ConceptArt.words($0.category).count == longest }, true, written)
      }
    }
    for (text, written) in texts {
      if let art = ConceptArt.find(text) {
        let alike = limits.filter { ConceptArt.find($0.category) == art }
        if alike.isEmpty, !written { continue }
        return Self.only(alike, false, written)
      }
      // Only people misspell. The bank always writes a merchant the same way.
      if written {
        let close = limits.filter { Self.misspells(text, $0.category) }
        if !close.isEmpty { return Self.only(close, false, written) }
      }
    }
    return nil
  }

  /// Two that fit are a doubt, so none is chosen.
  private static func only(_ found: [Limit], _ named: Bool, _ written: Bool) -> Hint? {
    guard found.count == 1, let id = found[0].category_id else { return nil }
    return Hint(id: id, named: named, written: written)
  }

  private static func contains(_ text: String, _ name: String) -> Bool {
    let (said, name) = (ConceptArt.words(text), ConceptArt.words(name))
    guard !name.isEmpty, said.count >= name.count else { return false }
    return (0...(said.count - name.count)).contains { said[$0...].starts(with: name) }
  }

  /// "Supermecardo" for a limit of groceries.
  private static func misspells(_ text: String, _ name: String) -> Bool {
    let known = (ConceptArt.words(name) + (ConceptArt.find(name)?.synonyms ?? []).flatMap(ConceptArt.words))
      .filter { $0.count >= 6 }
    return ConceptArt.words(text).filter { $0.count >= 6 }.contains { word in
      known.contains { distance(word, $0) <= (min(word.count, $0.count) >= 9 ? 2 : 1) }
    }
  }

  /// Letters to add, remove, change or swap with the next one.
  static func distance(_ a: String, _ b: String) -> Int {
    let (a, b) = (Array(a), Array(b))
    var rows = [Array(0...b.count)]
    for i in 1...max(1, a.count) where i <= a.count {
      var row = [i]
      for j in 1...max(1, b.count) where j <= b.count {
        var best = min(rows[i - 1][j] + 1, row[j - 1] + 1, rows[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
        if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { best = min(best, rows[i - 2][j - 2] + 1) }
        row.append(best)
      }
      rows.append(row)
    }
    return rows[a.count][b.count]
  }
}

extension MonthBudget.Category {
  /// "Quedan RD$1,200", or how much it went over.
  var left: String? {
    remaining.map {
      $0.value < 0 ? "te pasaste por " + Amount(value: -$0.value).text(currency) : "quedan " + $0.text(currency)
    }
  }
}

extension BankAlert {
  /// The figures of the budget are of one month, and the notice may be of another.
  func isOf(_ month: String?) -> Bool {
    draft.occurred_at.map { LocalDay.text($0, format: "yyyy-MM") } == month
  }
  func option(_ limit: MonthBudget.Category, month: String?) -> LinkOption {
    let whole = limit.limit?.text(limit.currency) ?? ""
    let left = isOf(month) ? limit.left.map { $0.prefix(1).uppercased() + $0.dropFirst() } : nil
    return LinkOption(
      id: limit.category_id ?? "", name: limit.category,
      detail: left.map { $0 + ((limit.remaining?.value ?? 0) < 0 ? "" : " de " + whole) } ?? "Límite de " + whole,
      art: .concept(limit.category, category: nil), likely: true,
      question: "¿Sale de " + limit.category + "?", answer: "Sale de " + limit.category)
  }
}
