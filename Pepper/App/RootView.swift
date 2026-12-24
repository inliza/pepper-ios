import SwiftUI

struct RootView: View {
  let dependencies: AppDependencies

  @State private var session = AppDependencies.makeSession()
  @Environment(\.scenePhase) private var phase

  var body: some View {
    Group {
      if session.busy {
        VStack {
          PepperLogo(width: 136)
          ProgressView("Iniciando sesión…")
        }
      } else if let name = session.name {
        DashboardTabs(name: name, logout: session.logout, repository: dependencies.dashboard)
      } else if session.offline {
        OfflineView(session: session)
      } else {
        LoginView(session: session)
      }
    }
    .fontDesign(.rounded)
    .tint(.pepper)
    .task { await session.start() }
    .onChange(of: phase) { _, new in
      if new == .active { Task { await session.retry() } }
    }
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
        AccountsList(model: model, name: name).navigationDestination(for: String.self) {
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
      HomeView(name: name, logout: logout, model: model, jump: jump)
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
