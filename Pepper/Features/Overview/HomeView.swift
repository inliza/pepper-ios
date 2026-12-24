import SwiftUI

struct HomeView: View {
  let name: String
  let logout: () -> Void
  @Bindable var model: DashboardModel
  let jump: (PepperTab) -> Void
  @State private var profile = false
  @State private var confirmLogout = false
  @State private var goal: ScenarioGoals.Goal?
  @State private var goalLoadFailed = false
  @AppStorage("pepper.home.balanceHidden") private var balanceHidden = false
  @Environment(\.scenePhase) private var phase
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          header
          if let message = model.error {
            Text(message).foregroundStyle(Color.pepperError)
            Button("Reintentar") { Task { await model.reload() } }
          }
          if let data = model.data {
            if data.currencies.count > 1 {
              Picker("Moneda", selection: $model.currency) {
                ForEach(data.currencies, id: \.self) { Text($0) }
              }.pickerStyle(.segmented)
            }
            let code = model.currency
            balanceCard(data, code: code)
            let tiles = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12))
              : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            tiles {
              expenseTile(data, code: code)
              goalTile
            }
            recentMovements(data).padding(.top, 10)
            secondaryLinks(data, code: code)
          } else if model.loading {
            ProgressView().frame(maxWidth: .infinity)
          }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 22)
      }
      .background(Color.pepperHomeSurface)
      .foregroundStyle(Color.ink)
      .refreshable { await model.reload() }
      .task(id: model.data == nil ? nil : model.revision) {
        guard model.data != nil else { return }
        do {
          let next = try await model.repository.highlightedGoal()
          guard !Task.isCancelled else { return }
          goal = next
          goalLoadFailed = false
        } catch {
          if !Task.isCancelled { goalLoadFailed = true }
        }
      }
      .onChange(of: phase) { _, next in if next == .active { Task { await model.reload() } } }
      .hidePotts(profile || confirmLogout)
      .sheet(isPresented: $profile) { profileSheet }
    }
  }

  private var header: some View {
    HStack {
      Image("PepperLogo").resizable().scaledToFit().frame(width: 110, alignment: .leading)
        .accessibilityLabel("Pepper").accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("homePepperLogo")
      Spacer()
      Button {
        profile = true
      } label: {
        Image(systemName: "person.crop.circle").font(.title3.weight(.medium))
          .frame(width: 44, height: 44)
          .background(Color.pepperSoft, in: Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Perfil")
    }
  }

  private func balanceCard(_ data: Dashboard, code: String) -> some View {
    let position = data.positions.first { $0.currency == code }
    let month = String(ProductDraft.day(.now).prefix(7))
    let projection = data.projections.first { $0.currency == code }?.periods.first { $0.month == month }
    let pending = data.pending(code).filter { ($0.included ?? true) && ($0.overdue || $0.due_date.hasPrefix(month)) }
    let toPay = Amount(value: pending.reduce(0) { $0 + $1.remaining.value })
    return VStack(alignment: .leading, spacing: 13) {
      HStack(alignment: .top, spacing: 6) {
        VStack(alignment: .leading, spacing: 5) {
          if let position {
            Button {
              balanceHidden.toggle()
            } label: {
              Label("Disponible", systemImage: balanceHidden ? "eye.slash" : "eye")
                .font(.headline)
                .frame(minHeight: 36, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(balanceHidden ? "Mostrar saldo" : "Ocultar saldo")
            Button {
              jump(.accounts)
            } label: {
              Text(balanceHidden ? "••••••" : position.available_balance.text(code))
                .font(.largeTitle.bold()).monospacedDigit().minimumScaleFactor(0.65)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(balanceHidden ? "Saldo oculto" : position.available_balance.text(code))
            .accessibilityIdentifier("homeAvailableBalance")
            if !balanceHidden && position.third_party_funds.value > 0 {
              Text("Sin contar " + position.third_party_funds.text(code) + " de terceros")
                .font(.subheadline).foregroundStyle(Color.white.opacity(0.85))
            }
            if !balanceHidden && position.pending_classification.value > 0 {
              Text("Por identificar · " + position.pending_classification.text(code))
                .font(.footnote).foregroundStyle(Color.white.opacity(0.85))
            }
          } else {
            Text("Disponible").font(.headline)
            Button(data.accounts.isEmpty ? "Agregar cuenta" : "Sin saldo disponible") { jump(.accounts) }
              .buttonStyle(.plain).font(.title2.bold())
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if !size.isAccessibilitySize {
          HomeIllustration(asset: "PepperHome-wallet", size: 100)
        }
      }
      Rectangle().fill(Color.white.opacity(0.23)).frame(height: 1)
      let split = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
      split {
        balanceAction("Por cobrar", projection?.income.text(code) ?? "—",
          symbol: "arrow.down.left", tab: .incomes)
        if !size.isAccessibilitySize {
          Rectangle().fill(Color.white.opacity(0.23)).frame(width: 1, height: 42)
        }
        balanceAction("Por pagar", (projection?.committed ?? toPay).text(code),
          symbol: "arrow.up.right", tab: .commitments)
      }
    }
    .padding(19)
    .foregroundStyle(.white)
    .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 30))
  }

  private func balanceAction(_ title: String, _ amount: String, symbol: String, tab: PepperTab) -> some View {
    Button {
      jump(tab)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.subheadline.weight(.semibold))
          .frame(width: 30, height: 30).background(.white.opacity(0.16), in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.caption).foregroundStyle(Color.white.opacity(0.85))
          Text(balanceHidden ? "••••" : amount).font(.subheadline.bold()).monospacedDigit()
            .minimumScaleFactor(0.7)
        }
        Spacer(minLength: 0)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  private func expenseTile(_ data: Dashboard, code: String) -> some View {
    let activity = data.monthActivity
    let expenseTotal = activity.map { Movement.expenseTotals($0)[code] ?? 0 }
    let calendar = ExpenseCalendar()
    let week = calendar.week(0).filter { $0 >= calendar.startOfMonth }
    let byDay = Dictionary(grouping: Movement.personal(activity ?? [], kind: "expense")
      .filter { $0.currency == code }, by: \.day)
    let values = week.map { day in
      (byDay[ProductDraft.day(day)] ?? []).reduce(Decimal.zero) { $0 + ($1.personal_amount?.value ?? 0) }
    }
    return Button {
      jump(.expenses)
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        Text("Gastos").font(.headline)
        Text(expenseTotal.map { Amount(value: $0).text(code) } ?? "—")
          .font(.title3.bold()).monospacedDigit().minimumScaleFactor(0.7)
        Text("Este mes").font(.subheadline).foregroundStyle(Color.welcomeCaption)
        Spacer(minLength: 8)
        if activity != nil {
          HomeExpenseLine(values: values).stroke(Color.pepper,
            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .frame(height: 38).accessibilityHidden(true)
        }
      }
      .homeTile(Color.pepperChartSurface)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("homeExpensesTile")
  }

  private var goalTile: some View {
    NavigationLink {
      if let goal { HomeGoalDetail(goal: goal, repository: model.repository) }
      else { GoalsView(repository: model.repository) }
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        Text(goal?.name ?? "Metas").font(.headline).lineLimit(size.isAccessibilitySize ? nil : 2)
        if let goal {
          Text(goal.saved.text(goal.currency)).font(.title3.bold()).monospacedDigit()
            .minimumScaleFactor(0.7)
        } else {
          Text(goalLoadFailed ? "No disponibles" : "Ver metas")
            .font(.subheadline).foregroundStyle(Color.welcomeCaption)
        }
        Spacer(minLength: 6)
        HStack(alignment: .bottom, spacing: 0) {
          if let goal {
            Text(goal.fraction.formatted(.percent.precision(.fractionLength(0))))
              .font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 4)
              .background(Color.pepperCardPaper, in: Capsule())
          }
          Spacer(minLength: 0)
          if !size.isAccessibilitySize {
            HomeIllustration(asset: "PepperHome-suitcase", size: 55)
          }
        }
      }
      .homeTile(Color.pepperSand)
    }.buttonStyle(.plain).accessibilityIdentifier("homeGoalTile")
  }

  private func recentMovements(_ data: Dashboard) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("Últimos movimientos").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 4)
        NavigationLink {
          ActivityView(data: data, repository: model.repository)
        } label: {
          Text("Ver todos").font(.subheadline.weight(.semibold)).foregroundStyle(Color.pepper)
            .frame(minHeight: 44)
        }.buttonStyle(.plain)
      }
      if let items = data.activity {
        if items.isEmpty { Text("Sin movimientos").foregroundStyle(Color.welcomeCaption) }
        ForEach(Array(items.prefix(4))) { item in
          HomeMovementRow(item: item, data: data)
          if item.id != items.prefix(4).last?.id { Divider() }
        }
      } else {
        Text("No se pudieron cargar los movimientos.").foregroundStyle(Color.welcomeCaption)
      }
    }
  }

  private func secondaryLinks(_ data: Dashboard, code: String) -> some View {
    VStack(spacing: 0) {
      if let alerts = data.alerts {
        NavigationLink {
          InboxView(dashboard: model)
        } label: {
          access(
            alerts.items.isEmpty ? "Bandeja al día"
              : "Bandeja · " + String(alerts.items.count) + (alerts.has_more ? "+" : ""),
            "envelope")
        }
      } else {
        access("Bandeja no disponible", "envelope", available: false)
          .foregroundStyle(Color.welcomeCaption)
      }
      Divider()
      NavigationLink {
        ForecastView(projection: data.projections.first { $0.currency == code })
      } label: {
        access("Evolución", "chart.line.uptrend.xyaxis")
      }
    }
  }

  private func access(_ text: String, _ icon: String, available: Bool = true) -> some View {
    HStack {
      Label(text, systemImage: icon)
      Spacer()
      if available { Image(systemName: "chevron.right") }
    }.frame(minHeight: 44)
  }

  private var profileSheet: some View {
    PepperSheet(title: "Perfil") {
      Text(name.isEmpty ? "Google" : name).font(.title2.bold()).padding()
      Button("Cerrar sesión", role: .destructive) { confirmLogout = true }.padding()
        .confirmationDialog(
          "¿Cerrar la sesión de Pepper?", isPresented: $confirmLogout, titleVisibility: .visible
        ) {
          Button("Sí, cerrar sesión", role: .destructive, action: logout)
          Button("Cancelar", role: .cancel) {}
        }
      #if DEBUG && targetEnvironment(simulator)
        Divider()
        ConnectionView().padding()
      #endif
    }
  }
}

private extension View {
  func homeTile(_ color: Color) -> some View {
    frame(maxWidth: .infinity, minHeight: 126, alignment: .topLeading)
      .padding(14)
      .background(color, in: RoundedRectangle(cornerRadius: 26))
      .contentShape(RoundedRectangle(cornerRadius: 26))
  }
}

extension View {
  func card() -> some View {
    frame(maxWidth: .infinity, alignment: .leading).padding(18).background(
      .background, in: RoundedRectangle(cornerRadius: 20))
  }
}
