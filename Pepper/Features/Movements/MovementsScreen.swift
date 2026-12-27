import SwiftUI

enum MovementFilter: String, CaseIterable, Identifiable {
  case all = "Todos"
  case expenses = "Gastos"
  case incomes = "Ingresos"
  var id: Self { self }
}

/// Everything that came in and went out. Expenses and income keep their own summaries.
struct MovementsScreen: View {
  let model: DashboardModel
  let incomes: IncomeStore
  @Binding var filter: MovementFilter
  let jump: (PepperPlace) -> Void
  let ask: (String) -> Void

  var body: some View {
    Group {
      switch filter {
      case .all: MovementsFeed(model: model, filter: $filter, ask: ask)
      case .expenses:
        ExpenseScreen(model: model, filter: $filter, openBudget: { jump(.budget) })
      case .incomes:
        IncomeScreen(
          store: incomes, model: model, filter: $filter,
          ask: { ask("Quiero programar un ingreso recurrente") })
      }
    }.clearsMenu().ownHeader("Movimientos")
  }
}

/// The title of the tab and its three views. The + adds what the current view shows.
struct MovementsHeader: View {
  @Binding var filter: MovementFilter
  let label: String
  var disabled = false
  let add: () -> Void
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      ScreenHeader(title: "Movimientos") {
        Button(action: add) { HeaderIcon("plus") }.accessibilityLabel(label).disabled(disabled)
      }
      let row = size.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
      row {
        ForEach(MovementFilter.allCases) { item in
          let active = filter == item
          Button { filter = item } label: {
            Text(item.rawValue).font(.subheadline.weight(active ? .semibold : .regular))
              .padding(.horizontal, 16).frame(minHeight: 44)
              .foregroundStyle(active ? Color.white : Color.ink)
              .background(active ? Color.pepperGreen : Color.pepperSoft, in: Capsule())
              .contentShape(Capsule())
          }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityIdentifier("movementFilter-" + item.rawValue)
        }
      }
    }
  }
}

/// Movements of one month, newest first.
struct MovementMonth: Identifiable {
  let id: String
  let items: [Movement]
  var title: String { LocalDay.text(id + "-01", format: "MMMM yyyy") }

  static func group(_ items: [Movement]) -> [MovementMonth] {
    var seen = Set<String>()
    let unique = items.filter { seen.insert($0.id).inserted }
    return Dictionary(grouping: unique) { String($0.day.prefix(7)) }
      .map { MovementMonth(id: $0.key, items: $0.value) }.sorted { $0.id > $1.id }
  }
}

private struct MovementsFeed: View {
  private enum Entry: Identifiable {
    case expense, income
    var id: Self { self }
  }
  let model: DashboardModel
  @Binding var filter: MovementFilter
  let ask: (String) -> Void
  @State private var choosing = false
  @State private var entry: Entry?
  @State private var categories: [ExpenseCategory] = []
  @State private var notice = TransactionUndo()
  @State private var older: [Movement] = []
  /// Whether the last page was full, so there may be more.
  @State private var more = false
  @State private var loading = false
  @State private var failed = false

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 20) {
        MovementsHeader(
          filter: $filter, label: "Registrar", disabled: model.data == nil, add: { choosing = true })
        if let data = model.data {
          if let activity = data.activity {
            let months = MovementMonth.group(activity + older)
            if months.isEmpty {
              Text("Aún no tienes movimientos. Registra el primero con el botón de arriba.")
                .foregroundStyle(Color.welcomeCaption).pepperCard()
            }
            ForEach(months) { month in
              CardSection(title: month.title) {
                ForEach(month.items) { item in
                  if item.id != month.items.first?.id { BudgetLine() }
                  HomeMovementRow(item: item, data: data)
                }
              }
            }
            if more {
              Button(loading ? "Cargando…" : "Ver anteriores") { Task { await loadOlder() } }
                .frame(maxWidth: .infinity, minHeight: 44).disabled(loading)
            }
            if failed {
              Text("No se pudieron cargar los anteriores. Inténtalo de nuevo.")
                .font(.footnote).foregroundStyle(Color.pepperError)
            }
            if !months.isEmpty {
              Text("Los pagos de tarjeta y lo que pasas entre tus cuentas salen aquí, pero no cuentan como gasto.")
                .font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.horizontal, 16)
            }
          } else {
            Text("No se pudieron cargar los movimientos.").foregroundStyle(Color.welcomeCaption)
            Button("Reintentar") { Task { await model.reload() } }.frame(minHeight: 44)
          }
        } else if model.loading {
          ProgressView().frame(maxWidth: .infinity)
        }
        if let error = model.error { Text(error).foregroundStyle(Color.pepperError) }
      }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 22)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .safeAreaInset(edge: .top, spacing: 0) {
      TransactionUndoBanner(undo: notice) {}.padding(.horizontal, 20)
    }
    .hidePotts(choosing || entry != nil)
    .refreshable { await model.reload() }
    .task(id: model.revision) {
      older = []
      more = (model.data?.activity?.count ?? 0) >= DashboardRepository.pageSize
    }
    .addSheet(
      "Registrar", isPresented: $choosing,
      options: [
        AddOption(choice: Entry.expense, title: "Gasto", symbol: "minus"),
        AddOption(choice: Entry.income, title: "Ingreso", symbol: "arrow.down"),
      ], phrase: "Gasté RD$850 en comida", ask: ask, choose: {
        if $0 == .expense { model.expenseForm = ExpenseForm() }
        entry = $0
      }
    )
    .sheet(item: $entry) { item in
      switch item {
      case .expense:
        ExpenseEntrySheet(model: model, categories: categories) { message, _, _ in
          notice.present(message, for: nil)
        }.task {
          categories = (await model.repository.expenseReferenceData().categories ?? [])
            .filter(\.acceptsExpenses)
        }
      case .income: EntryForm(model: model, type: .income)
      }
    }
  }

  private func loadOlder() async {
    guard !loading, let last = older.last ?? model.data?.activity?.last else { return }
    loading = true
    failed = false
    defer { loading = false }
    let revision = model.revision
    do {
      let page = try await model.repository.movements(before: last)
      guard revision == model.revision else { return }
      let known = Set((model.data?.activity ?? []).map(\.id) + older.map(\.id))
      older += page.filter { !known.contains($0.id) }
      more = page.count >= DashboardRepository.pageSize
    } catch {
      failed = true
    }
  }
}
