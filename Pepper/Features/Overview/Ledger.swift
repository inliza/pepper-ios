import SwiftUI

struct CustodyRow: Decodable, Sendable {
  var party_id: String?
  let party_name: String?
  let account_name, currency, kind: String
  let amount: Amount
  var title: String { kind == "pending" ? "Por identificar" : party_name ?? "Por identificar" }
}
extension Dashboard {
  var ownTotals: [String: Decimal] {
    var totals = [String: Decimal]()
    for a in accounts where a.kind == "bank" || a.kind == "cash" {
      if let v = a.personal_balance { totals[a.currency, default: 0] += v.value }
    }
    return totals
  }
  func paidThisMonth(now: Date = Date()) -> [Payment] {
    let month = ProductDraft.day(now).prefix(7)
    let settled = Set(
      (monthActivity ?? []).filter { $0.day.hasPrefix(month) }.compactMap(\.commitment_id))
    return payments.filter { $0.remaining.value == 0 && settled.contains($0.id) }
  }
}
extension Movement {
  var day: String { LocalDay.text(occurred_at, format: "yyyy-MM-dd") }
  static func personal(_ items: [Movement], kind: String) -> [Movement] {
    items.filter { $0.kind == kind && ($0.personal_amount?.value ?? 0) > 0 }
  }
  static func expenseTotals(_ items: [Movement], now: Date = Date()) -> [String: Decimal] {
    let month = ProductDraft.day(now).prefix(7)
    return personal(items, kind: "expense").filter { $0.day.hasPrefix(month) }.reduce(
      into: [String: Decimal]()
    ) { totals, m in
      totals[m.currency, default: 0] += m.personal_amount?.value ?? 0
    }
  }
}
extension DashboardRepository {
  // The API returns at most 100 entries, newest first. Overlap the last
  // timestamp so simultaneous transactions survive the exclusive upper bound.
  func history(_ filter: String) async throws -> [Movement] {
    var rows = [Movement]()
    var seen = Set<String>()
    var upper = ""
    while true {
      try Task.checkCancellation()
      let query = [filter, upper].filter { !$0.isEmpty }.joined(separator: "&")
      let page: [Movement] = try await read("transactions?" + query)
      rows.append(contentsOf: page.filter { seen.insert($0.id).inserted })
      guard page.count == 100, let last = page.last, let date = PottsDecision.date(last.occurred_at)
      else { return rows }
      let formatter = ISO8601DateFormatter()
      formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      let next = "to=" + formatter.string(from: date.addingTimeInterval(0.001))
      if next == upper { throw APIClient.APIError.invalidResponse }
      upper = next
    }
  }
}
struct LedgerRow: View {
  let item: Movement
  let data: Dashboard
  var personal = false
  var account: Wallet?
  @Environment(\.dynamicTypeSize) var size
  var amount: String {
    let incoming =
      account != nil && item.destination_account_id == account?.id
      && (item.destination_currency ?? item.currency) == account?.currency
    let value =
      incoming
      ? item.destination_amount ?? item.amount
      : personal ? item.personal_amount ?? item.amount : item.amount
    let code = incoming ? item.destination_currency ?? item.currency : item.currency
    let sign =
      incoming || item.kind == "income" ? "+" : item.kind == "expense" || account != nil ? "−" : ""
    return sign + value.text(code)
  }
  var body: some View {
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    layout {
      VStack(alignment: .leading, spacing: 4) {
        Text(item.description).fontWeight(.semibold)
        Text(LocalDay.text(item.occurred_at) + " · " + data.route(item)).foregroundStyle(.secondary)
          .font(.footnote)
      }
      Spacer(minLength: 0)
      Text(amount).monospacedDigit().bold()
    }.frame(minHeight: 46).padding(.vertical, 5).accessibilityElement(children: .combine)
  }
}
struct ExpenseScreen: View {
  let model: DashboardModel
  var body: some View {
    List {
      if let data = model.data {
        if let month = data.monthActivity {
          let totals = Movement.expenseTotals(month)
          Section("Total del mes") {
            if totals.isEmpty { Text("Sin gastos este mes") }
            ForEach(totals.keys.sorted(), id: \.self) { code in
              LabeledContent(code, value: Amount(value: totals[code] ?? 0).text(code)).font(
                .title3.bold())
            }
          }
        } else {
          Text("No se pudo calcular el total del mes.")
        }
        Section("Últimos gastos") {
          if let expenses = data.expenses {
            if expenses.isEmpty { Text("Sin gastos registrados") }
            ForEach(expenses) { LedgerRow(item: $0, data: data, personal: true) }
          } else {
            Text("No se pudieron cargar los gastos.")
          }
        }
      }
      if let error = model.error { Text(error).foregroundStyle(Color.pepperError) }
    }.navigationTitle("Gastos").refreshable { await model.reload() }
  }
}
struct AccountActivity: View {
  let account: Wallet
  let model: DashboardModel
  let data: Dashboard
  @State private var items: [Movement]?
  @State private var failed = false
  var body: some View {
    Section("Movimientos") {
      if failed {
        Button("Reintentar carga") { Task { await load() } }
      } else if let items {
        if items.isEmpty { Text("Sin movimientos") }
        ForEach(items) { LedgerRow(item: $0, data: data, account: account) }
      } else {
        ProgressView()
      }
    }.task(id: model.revision) { await load() }
  }
  func load() async {
    failed = false
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        items = []
        return
      }
    #endif
    do {
      items = try await model.repository.history(
        "account_id=" + account.id + "&currency=" + account.currency)
    } catch { if !Task.isCancelled { failed = true } }
  }
}
