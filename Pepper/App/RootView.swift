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
    .tint(.pepper)
    .task { await session.start() }
    .onChange(of: phase) { _, new in
      if new == .active { Task { await session.retry() } }
    }
  }

}

enum PepperTab: Hashable, Identifiable {
  var id: Self { self }
  case home, budget, movements, products
  var suggestions: [String] {
    switch self {
    case .home:
      [
        "¿Cómo voy este mes?", "Me regalaron 10k", "Gasté 850 en almuerzo",
        "¿Tengo movimientos pendientes?",
      ]
    case .budget:
      [
        "¿Cuánto puedo gastar?", "¿Qué pagos tengo vencidos?", "¿Qué debo pagar esta quincena?",
        "¿Cuándo termino mis préstamos?",
      ]
    case .movements:
      [
        "Gasté 850 en almuerzo", "Me regalaron 10k", "¿Cuánto gasté este mes?",
        "¿Cuándo vuelvo a cobrar?",
      ]
    case .products:
      ["¿Cuáles son mis saldos?", "¿Cuánto debo en tarjetas?", "Quiero agregar una cuenta"]
    }
  }
}

/// Where a card or an option of one tab can lead.
enum PepperPlace {
  case budget, debts, movements, expenses, incomes, products
}

private struct DashboardTabs: View {
  let name: String
  let logout: () -> Void
  @State private var tab = PepperTab.home
  @State private var incomes: IncomeStore
  @State private var filter = MovementFilter.all
  @State private var path = [String]()
  @State private var incomePath = [IncomeRoute]()
  @State private var budgetPath = [BudgetRoute]()
  @State private var greeting = false
  @State private var budgetUndo = TransactionUndo()
  @State private var model: DashboardModel
  @State private var chat = PottsChat()
  @State private var presentedTab: PepperTab?
  @State private var destination: PottsDestination?
  @State private var height = PresentationDetent.medium
  @State private var reminders = PaymentReminders.shared
  @Environment(\.scenePhase) private var phase
  init(name: String, logout: @escaping () -> Void, repository: DashboardRepository) {
    self.name = name
    self.logout = logout
    _incomes = State(initialValue: IncomeStore(repository))
    _model = State(initialValue: DashboardModel(repository: repository))
  }
  var body: some View {
    TabView(selection: $tab) {
      HomeView(name: name, logout: logout, model: model, jump: jump, ask: ask)
        .floatingPotts(presented: presentedTab != nil, greeting: $greeting, open: show)
        .menuBar($tab).tag(PepperTab.home)
      NavigationStack(path: $budgetPath) {
        BudgetScreen(model: model, jump: jump, ask: ask, undo: budgetUndo)
          .navigationDestination(for: BudgetRoute.self) { route in
            switch route {
            case .group(let group): BudgetGroupScreen(group: group, model: model, ask: ask, undo: budgetUndo)
            case .payments: PaymentsList(model: model)
            case .plan: CardPlanScreen(model: model, undo: budgetUndo)
            case .forecast: ForecastView(projections: model.data?.projections ?? [])
            }
          }
      }.floatingPotts(presented: presentedTab != nil, greeting: $greeting, open: show)
        .menuBar($tab).tag(PepperTab.budget)
      NavigationStack(path: $incomePath) {
        MovementsScreen(model: model, incomes: incomes, filter: $filter, jump: jump, ask: ask)
          .navigationDestination(for: IncomeRoute.self) { route in
            switch route {
            case .list: IncomesList(store: incomes, ask: show)
            case .detail(let id): IncomeDetail(store: incomes, dashboard: model, id: id)
            }
          }
      }.floatingPotts(presented: presentedTab != nil, greeting: $greeting, open: show)
        .menuBar($tab).tag(PepperTab.movements)
      NavigationStack(path: $path) {
        ProductsScreen(model: model, name: name, ask: ask)
          .navigationDestination(for: String.self) {
            ProductDetail(model: model, key: $0, jump: jump, ask: ask)
          }
      }.floatingPotts(presented: presentedTab != nil, greeting: $greeting, open: show)
        .menuBar($tab).tag(PepperTab.products)
    }
    .environment(model)
    .task { await model.reload() }
    .task {
      // Pepper introduces itself once, when the app opens.
      try? await Task.sleep(for: .seconds(0.7))
      guard !Task.isCancelled, presentedTab == nil else { return }
      greeting = true
      try? await Task.sleep(for: .seconds(3.5))
      greeting = false
    }
    .task(id: model.revision) { await incomes.reload() }
    .onChange(of: model.data.flatMap(ReminderPlan.lines), initial: true) { _, lines in
      if let lines { reminders.sync(lines) }
    }
    .onChange(of: phase) { _, new in if new == .active { Task { await reminders.refresh() } } }
    .onChange(of: reminders.opening, initial: true) { _, opening in
      guard opening else { return }
      presentedTab = nil
      tab = .home
    }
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
  func ask(_ phrase: String) {
    if !chat.busy { chat.draft = phrase }
    show()
  }
  func jump(_ place: PepperPlace) {
    switch place {
    case .budget, .debts:
      budgetPath = place == .debts ? [.group(.debts)] : []
      tab = .budget
    case .movements, .expenses, .incomes:
      incomePath = []
      filter = place == .expenses ? .expenses : place == .incomes ? .incomes : .all
      tab = .movements
    case .products:
      path = []
      tab = .products
    }
  }
  func follow() {
    guard let target = destination else { return }
    destination = nil
    switch target {
    case .account:
      path = target.path(in: model.data)
      tab = .products
    case .movements: jump(.expenses)
    case .received: jump(.incomes)
    case .commitments:
      budgetPath = [.payments]
      tab = .budget
    case .income(let id):
      filter = .incomes
      incomePath = [.list]
      tab = .movements
      Task {
        await incomes.reload()
        if tab == .movements && incomePath == [.list] && incomes.error == nil {
          incomePath = incomes.path(for: id)
        }
      }
    }
  }
}
