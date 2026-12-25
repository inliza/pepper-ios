import SwiftUI

/// The merchant, or who sent or received the money, as the bank writes it.
struct Counterpart: Equatable {
  /// "Transferencia de " or "Transferencia a ". Empty for a merchant.
  let start: String
  let name: String

  init(_ text: String) {
    start = ["Transferencia de ", "Transferencia a "].first(where: text.hasPrefix) ?? ""
    name = String(text.dropFirst(start.count))
  }

  func label(income: Bool) -> String {
    start == "Transferencia a " ? "Para" : income || !start.isEmpty ? "De" : "Comercio"
  }

  /// Banks write in capitals, which reads like shouting next to the other names.
  static func calm(_ text: String) -> String {
    text == text.uppercased() ? text.localizedCapitalized : text
  }
}

extension Movement {
  /// The title: what the user wrote or, without it, the merchant.
  var name: String { description == merchant ? Counterpart.calm(description) : description }
  /// Who is on the other side, when the title does not say it.
  var place: (label: String, name: String)? {
    guard let merchant, merchant != description else { return nil }
    let other = Counterpart(merchant)
    return (other.label(income: kind == "income"), Counterpart.calm(other.name))
  }
  /// What chooses the drawing when the title says nothing: the merchant and then the category.
  func hint(_ category: String? = nil) -> String? {
    if let merchant, ConceptArt.find(merchant) != nil { return merchant }
    return category ?? (kind == "income" ? "ingreso" : nil)
  }
  var canEditWords: Bool { ["income", "expense"].contains(kind) }
}

/// Editable copy of the two names of a movement. One of them is enough.
struct MovementWords: Equatable {
  var merchant: String
  var concept: String
  private let start: String
  private let original: [String]

  init(_ item: Movement) {
    let other = Counterpart(item.merchant ?? "")
    start = other.start
    merchant = other.name
    concept = item.description == item.merchant ? "" : item.description
    original = [merchant, concept]
  }

  private func clean(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  /// Empty text removes that name.
  var body: [String: String]? {
    let words = [clean(merchant), clean(concept)]
    guard words != original, words.contains(where: { !$0.isEmpty }),
      words.allSatisfy({ $0.utf16.count <= 200 })
    else { return nil }
    return ["merchant": words[0].isEmpty ? "" : start + words[0], "description": words[1]]
  }

  func applied(to item: Movement) -> Movement {
    guard let body, let place = body["merchant"], let title = body["description"] else { return item }
    var next = item
    next.merchant = place.isEmpty ? nil : place
    next.description = title.isEmpty ? place : title
    return next
  }
}

struct MovementWordsSheet: View {
  let item: Movement
  let model: DashboardModel
  let saved: (Movement) -> Void
  @State private var words: MovementWords

  init(item: Movement, model: DashboardModel, saved: @escaping (Movement) -> Void) {
    self.item = item
    self.model = model
    self.saved = saved
    _words = State(initialValue: MovementWords(item))
  }

  var body: some View {
    ProductEditSheet(
      title: "Editar movimiento", action: "Guardar", valid: words.body != nil, save: save,
      saved: { saved(words.applied(to: item)) }, model: model
    ) {
      WordFields(
        label: Counterpart(item.merchant ?? "").label(income: item.kind == "income"),
        merchant: $words.merchant, concept: $words.concept)
      Text("El monto, la cuenta y la fecha no cambian.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
    }
  }

  private func save() async throws {
    guard let body = words.body else { return }
    #if DEBUG && targetEnvironment(simulator)
      if DemoProducts.active { return }
    #endif
    try await model.repository.save("transactions/" + item.id, body: body, method: "PATCH")
  }
}

/// The merchant and, below it, what the user wants to call it.
struct WordFields: View {
  let label: String
  @Binding var merchant: String
  @Binding var concept: String

  private func empty(_ text: String) -> Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    PepperRow(label: label) {
      TextField(empty(concept) ? "Requerido" : "Opcional", text: $merchant)
        .accessibilityLabel(label).accessibilityIdentifier("merchantField")
    }
    PepperRow(label: "Concepto") {
      TextField("Opcional", text: $concept)
        .accessibilityLabel("Concepto").accessibilityIdentifier("conceptField")
    }
  }
}
