import SwiftUI

struct RootView: View {
  let dependencies: AppDependencies

  @State private var session = AppDependencies.makeSession()

  var body: some View {
    Group {
      if session.busy {
        VStack {
          PepperLogo(width: 136)
          ProgressView("Iniciando sesión…")
        }
      } else if let name = session.name {
        DashboardTabs(name: name, logout: session.logout, repository: dependencies.dashboard)
      } else {
        LoginView(session: session)
      }
    }
    .fontDesign(.rounded)
    .tint(.pepper)
    .task { await session.start() }
  }

}

enum PepperTab: Hashable, Identifiable {
  var id: Self { self }
  case accounts, incomes, home, expenses, commitments
  var suggestions: [String] {
    switch self {
    case .accounts:
      ["¿Cuáles son mis saldos?", "¿Cuánto debo en tarjetas?", "Quiero agregar una cuenta"]
    case .incomes:
      ["Me regalaron 10k", "¿Cuándo vuelvo a cobrar?", "Quiero programar un ingreso recurrente"]
    case .home:
      [
        "¿Cómo voy este mes?", "Me regalaron 10k", "Gasté 850 en almuerzo",
        "¿Tengo movimientos pendientes?",
      ]
    case .expenses: ["Gasté 850 en almuerzo", "¿Cuánto gasté este mes?", "¿En qué puedo recortar?"]
    case .commitments:
      [
        "¿Qué pagos tengo vencidos?", "¿Qué debo pagar esta quincena?",
        "¿Cuándo termino mis préstamos?",
      ]
    }
  }
}
private struct DashboardTabs: View {
  let name: String
  let logout: () -> Void
  // Keep the same outline when newer tab bars request a filled variant.
  private func tabLabel(_ title: String, symbol: String) -> some View {
    Label {
      Text(title)
    } icon: {
      if let icon = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .regular)) {
        Image(uiImage: icon).renderingMode(.template)
      }
    }
    .environment(\.symbolVariants, .none)
  }

  private var expenseSymbol: String {
    if #available(iOS 18.2, *) { return "receipt" }
    return "doc.plaintext"
  }

  @State private var tab = PepperTab.home
  @State private var incomes: IncomeStore
  @State private var path = [String]()
  @State private var incomePath = [IncomeRoute]()
  @State private var model: DashboardModel
  @State private var chat = PottsChat()
  @State private var presentedTab: PepperTab?
  @State private var destination: PottsDestination?
  @State private var height = PresentationDetent.medium
  init(name: String, logout: @escaping () -> Void, repository: DashboardRepository) {
    self.name = name
    self.logout = logout
    _incomes = State(initialValue: IncomeStore(repository))
    _model = State(initialValue: DashboardModel(repository: repository))
  }
  var body: some View {
    TabView(selection: $tab) {
      NavigationStack(path: $path) {
        AccountsList(model: model).navigationDestination(for: String.self) {
          ProductDetail(model: model, key: $0)
        }
      }.floatingPotts(presented: presentedTab != nil, open: show)
        .tabItem {
          tabLabel("Cuentas", symbol: "creditcard")
        }.tag(PepperTab.accounts)
      NavigationStack(path: $incomePath) {
        IncomeScreen(store: incomes, model: model, ask: show)
          .navigationDestination(for: IncomeRoute.self) { route in
            switch route {
            case .list: IncomesList(store: incomes, ask: show)
            case .detail(let id): IncomeDetail(store: incomes, dashboard: model, id: id)
            }
          }
      }.floatingPotts(presented: presentedTab != nil, open: show)
        .tabItem {
          tabLabel("Ingresos", symbol: "arrow.down.circle")
        }
        .tag(PepperTab.incomes)
      HomeView(name: name, logout: logout, model: model, incomes: incomes, jump: jump)
        .floatingPotts(presented: presentedTab != nil, open: show).tabItem {
          tabLabel("Inicio", symbol: "house")
        }.tag(PepperTab.home)
      NavigationStack { ExpenseScreen(model: model) }.floatingPotts(presented: presentedTab != nil, open: show)
        .tabItem {
          tabLabel("Gastos", symbol: expenseSymbol)
        }.tag(PepperTab.expenses)
      NavigationStack { PaymentsList(model: model) }.floatingPotts(presented: presentedTab != nil, open: show)
        .tabItem {
          tabLabel("Compromisos", symbol: "calendar")
        }.tag(PepperTab.commitments)
    }
    .task { await model.reload() }
    .task(id: model.revision) { await incomes.reload() }
    .accessibilityHidden(presentedTab != nil)
    .sheet(item: $presentedTab, onDismiss: follow) { source in
      PottsView(
        dashboard: model, name: name,
        navigate: {
          destination = $0
          presentedTab = nil
        }, chat: chat, suggestions: source.suggestions, expand: { height = .large }
      )
      .presentationDetents([.medium, .large], selection: $height).presentationDragIndicator(
        .visible
      ).presentationCornerRadius(30)
    }
  }
  func show() {
    height = .medium
    presentedTab = tab
  }
  func jump(_ target: PepperTab) {
    if target == .accounts { path = [] }
    if target == .incomes { incomePath = [] }
    tab = target
  }
  func follow() {
    guard let target = destination else { return }
    destination = nil
    switch target {
    case .account:
      path = target.path(in: model.data)
      tab = .accounts
    case .movements: tab = .expenses
    case .received: jump(.incomes)
    case .commitments: tab = .commitments
    case .income(let id):
      tab = .incomes
      incomePath = [.list]
      Task {
        await incomes.reload()
        if tab == .incomes && incomePath == [.list] && incomes.error == nil {
          incomePath = incomes.path(for: id)
        }
      }
    }
  }
}

struct IncomeScreen: View {
  let store: IncomeStore
  let model: DashboardModel
  let ask: () -> Void
  @State private var entry: EntryType?
  var body: some View {
    List {
      Section {
        NavigationLink(value: IncomeRoute.list) {
          Label("Ingresos recurrentes", systemImage: "calendar.badge.clock").frame(minHeight: 44)
        }
        ForEach(store.items) { item in
          NavigationLink(value: IncomeRoute.detail(item.id)) {
            VStack(alignment: .leading, spacing: 5) {
              LabeledContent(item.description, value: item.money).bold()
              Text(item.cadence + " · " + item.account).font(.subheadline)
              if let next = item.upcoming().first {
                Text("Próximo cobro · " + LocalDay.text(next, format: "d MMM yyyy")).font(.footnote)
                  .foregroundStyle(.secondary)
              }
            }.padding(.vertical, 5)
          }
        }
        if let error = store.error { Text(error).foregroundStyle(Color.pepperError) }
        if store.items.isEmpty && !store.loading && store.error == nil {
          Text("Aún no tienes ingresos recurrentes.")
          Button("Pedírselo a Potts", action: ask).frame(minHeight: 44)
        }
      }
      Section("Últimos recibidos") {
        if let data = model.data, let rows = data.received {
          if rows.isEmpty { Text("Sin ingresos recibidos") }
          ForEach(rows) { LedgerRow(item: $0, data: data, personal: true) }
        } else if !model.loading {
          Text("No se pudieron cargar los ingresos.")
        }
      }
    }.navigationTitle("Ingresos")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            entry = .income
          } label: {
            Image(systemName: "plus")
          }.accessibilityLabel("Registrar ingreso")
        }
      }
      .hidePotts(entry != nil).sheet(item: $entry) { EntryForm(model: model, type: $0) }.refreshable
    { await model.reload() }
  }
}
