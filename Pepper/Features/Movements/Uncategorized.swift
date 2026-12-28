import SwiftUI

extension DashboardRepository {
  private struct CategoryBody: Encodable {
    let category_id: String?
    enum CodingKeys: String, CodingKey { case category_id }
    /// Nil has to be sent: it removes the category.
    func encode(to encoder: Encoder) throws {
      var body = encoder.container(keyedBy: CodingKeys.self)
      try body.encode(category_id, forKey: .category_id)
    }
  }
  func setCategory(_ category: String?, of movement: String) async throws {
    _ = try await api.financeData(
      "transactions/" + movement + "/category", bearer: PepperSession.shared.bearer(),
      payload: JSONEncoder().encode(CategoryBody(category_id: category)), method: "PATCH")
  }
}

extension Movement {
  /// Purchases of that month that no category counts. Payments of a bill already have their place.
  static func uncategorized(_ items: [Movement], month: String, currency: String) -> [Movement] {
    personal(items, kind: "expense").filter {
      $0.category_id == nil && $0.commitment_id == nil && $0.currency == currency
        && $0.day.hasPrefix(month)
    }
  }
}

/// The purchases without a category, to give them one.
struct UncategorizedScreen: View {
  let model: DashboardModel
  let month, currency: String

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if let data = model.data, let all = data.monthActivity {
          let items = Movement.uncategorized(all, month: month, currency: currency)
          if items.isEmpty {
            Text("Todos tus gastos del mes tienen categoría.").pepperCard()
          } else {
            Text("Ábrelos y toca Editar para ponerles una categoría.")
              .font(.subheadline).foregroundStyle(Color.welcomeCaption).padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: 10) {
              ForEach(items) { item in
                if item.id != items.first?.id { BudgetLine() }
                HomeMovementRow(item: item, data: data, personal: true)
              }
            }.pepperCard()
          }
        } else if model.data != nil {
          Text("No pudimos cargar tus gastos.").pepperCard()
        }
      }.padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle("Sin categoría").navigationBarTitleDisplayMode(.inline)
    .refreshable { await model.reload() }
  }
}

#if DEBUG && targetEnvironment(simulator)
  /// Example movements that remember what is edited while the app is open.
  @MainActor enum DemoMovements {
    static var all: [Movement] = (try? JSONDecoder().decode(
      [Movement].self,
      from: Data((ProcessInfo.processInfo.environment["PEPPER_TEST_EXPENSES"] ?? "[]").utf8))) ?? []

    static func replace(_ item: Movement) {
      guard let i = all.firstIndex(where: { $0.id == item.id }) else { return }
      let old = all[i]
      all[i] = item
      guard item.isExpense, item.commitment_id == nil, old.category_id != item.category_id else { return }
      let amount = item.personal_amount?.value ?? item.amount.value
      DemoBudget.spend(-amount, old.category_id, item.currency)
      DemoBudget.spend(amount, item.category_id, item.currency)
    }
  }
#endif
