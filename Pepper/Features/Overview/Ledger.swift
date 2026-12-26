import SwiftUI

struct CustodyRow: Decodable, Sendable {
  var party_id: String?
  let party_name: String?
  let account_id: String?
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
  /// How many entries the API returns at most, newest first.
  static let pageSize = 100

  // Overlap the last timestamp so simultaneous transactions survive the exclusive upper bound.
  private static func bound(_ last: Movement) -> String? {
    guard let date = PottsDecision.date(last.occurred_at) else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return "to=" + formatter.string(from: date.addingTimeInterval(0.001))
  }

  /// The page before a movement. It may repeat entries with the same time.
  func movements(before last: Movement) async throws -> [Movement] {
    guard let bound = Self.bound(last) else { throw APIClient.APIError.invalidResponse }
    return try await read("transactions?" + bound)
  }

  func history(_ filter: String) async throws -> [Movement] {
    var rows = [Movement]()
    var seen = Set<String>()
    var upper = ""
    while true {
      try Task.checkCancellation()
      let query = [filter, upper].filter { !$0.isEmpty }.joined(separator: "&")
      let page: [Movement] = try await read("transactions?" + query)
      rows.append(contentsOf: page.filter { seen.insert($0.id).inserted })
      guard page.count == Self.pageSize, let last = page.last, let next = Self.bound(last)
      else { return rows }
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
  /// Inside an account only the other side of the movement says something new.
  private var subtitle: String {
    let date = LocalDay.near(item.occurred_at)
    return account != nil && item.destination_account_id == nil ? date : date + " · " + data.route(item)
  }
  var body: some View {
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    layout {
      VStack(alignment: .leading, spacing: 2) {
        Text(item.name).rowName()
        Text([item.place?.name, subtitle].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
          .font(.footnote)
      }
      Spacer(minLength: 0)
      Text(amount).monospacedDigit()
    }.frame(minHeight: 48).accessibilityElement(children: .combine)
  }
}
struct AccountActivity: View {
  /// The product in each of its currencies.
  let accounts: [Wallet]
  let model: DashboardModel
  let data: Dashboard
  @State private var items: [Movement]?
  @State private var failed = false
  @State private var whole = false
  private let first = 15

  var body: some View {
    CardSection(title: "Movimientos") {
      if let items {
        if items.isEmpty { Text("Sin movimientos todavía").foregroundStyle(Color.welcomeCaption) }
        ForEach(whole ? items : Array(items.prefix(first))) { item in
          if item.id != items.first?.id { BudgetLine() }
          NavigationLink {
            MovementReceipt(expense: item, category: nil, data: data)
          } label: {
            HStack(spacing: 11) {
              ConceptIcon(name: item.name, category: item.hint(), size: 38)
              LedgerRow(item: item, data: data, account: side(of: item))
            }.contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
        if !whole && items.count > first {
          BudgetLine()
          Button("Ver los \(items.count)") { whole = true }.frame(maxWidth: .infinity, minHeight: 44)
        }
      } else if failed {
        Text("No se pudieron cargar los movimientos.").foregroundStyle(Color.welcomeCaption)
        Button("Reintentar") { Task { await load() } }.frame(minHeight: 44)
      } else {
        ProgressView().frame(maxWidth: .infinity)
      }
    }.task(id: model.revision) { await load() }
  }

  private func side(of item: Movement) -> Wallet? {
    let arrives = item.destination_account_id == accounts.first?.id
    let code = arrives ? item.destination_currency ?? item.currency : item.currency
    return accounts.first { $0.currency == code } ?? accounts.first
  }

  private func load() async {
    guard let account = accounts.first else { return }
    let single = accounts.count == 1
    failed = false
    #if DEBUG && targetEnvironment(simulator)
      if DemoProducts.active {
        items = (data.activity ?? []).filter {
          ($0.account_id == account.id || $0.destination_account_id == account.id)
            && (!single || $0.currency == account.currency)
        }
        return
      }
    #endif
    do {
      items = try await model.repository.history(
        "account_id=" + account.id + (single ? "&currency=" + account.currency : ""))
    } catch { if !Task.isCancelled { failed = true } }
  }
}
