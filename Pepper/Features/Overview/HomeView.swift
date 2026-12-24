import SwiftUI

struct HomeView: View {
  let name: String
  let logout: () -> Void
  @Bindable var model: DashboardModel
  let jump: (PepperTab) -> Void
  @State private var profile = false
  @State private var confirmLogout = false
  @State private var editingRate = false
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
            balanceCard(data)
            let tiles = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12))
              : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            tiles {
              expenseTile(data)
              goalTile
            }
            recentMovements(data).padding(.top, 10)
            secondaryLinks(data)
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
      .hidePotts(profile || confirmLogout || editingRate)
      .sheet(isPresented: $editingRate) {
        if let code = model.data?.foreignCurrency { RateSheet(model: model, currency: code) }
      }
      .sheet(isPresented: $profile) { profileSheet }
    }
  }

  private var header: some View {
    HStack {
      Image("PepperLogo").resizable().scaledToFit().frame(width: 110, alignment: .leading)
        .accessibilityLabel("Popps").accessibilityAddTraits(.isHeader)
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

  private func balanceCard(_ data: Dashboard) -> some View {
    let codes = data.balanceCurrencies
    let shown = codes.isEmpty ? [model.currency] : codes
    let total = codes.count > 1 ? data.consolidated?.available_balance : nil
    return VStack(alignment: .leading, spacing: 13) {
      HStack(alignment: .top, spacing: 6) {
        VStack(alignment: .leading, spacing: 5) {
          if codes.isEmpty {
            Text("Disponible").font(.headline)
            Button(data.accounts.isEmpty ? "Agregar cuenta" : "Sin saldo disponible") { jump(.accounts) }
              .buttonStyle(.plain).font(.title2.bold())
          } else {
            Button {
              balanceHidden.toggle()
            } label: {
              Label("Disponible", systemImage: balanceHidden ? "eye.slash" : "eye")
                .font(.headline)
                .frame(minHeight: 36, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(balanceHidden ? "Mostrar saldo" : "Ocultar saldo")
            if codes.count == 1 || total != nil {
              let text = total.map { "≈ " + $0.text("DOP") } ?? balance(data, codes[0])
              Button {
                jump(.accounts)
              } label: {
                Text(balanceHidden ? "••••••" : text)
                  .font(.largeTitle.bold()).monospacedDigit()
                  .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.6)
              }
              .buttonStyle(.plain)
              .accessibilityLabel(
                balanceHidden ? "Saldo oculto"
                  : total.map { "Total estimado, " + $0.text("DOP") } ?? text)
              .accessibilityIdentifier("homeAvailableBalance")
            }
            if codes.count > 1 { rateButton(data) }
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if !size.isAccessibilitySize {
          HomeIllustration(asset: "PepperHome-wallet", size: codes.count > 1 ? 84 : 100)
        }
      }
      if codes.count > 1 {
        let row = size.isAccessibilitySize || codes.count > 2
          ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        row { ForEach(codes, id: \.self) { currencyBalance(data, $0) } }
      }
      if !balanceHidden { reserved(data) }
      Rectangle().fill(Color.white.opacity(0.23)).frame(height: 1)
      let split = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
      split {
        balanceAction("Por cobrar", amounts(shown) { incoming(data, $0) },
          symbol: "arrow.down.left", tab: .incomes)
        if !size.isAccessibilitySize {
          Rectangle().fill(Color.white.opacity(0.23)).frame(width: 1, height: 42)
        }
        balanceAction("Por pagar", amounts(shown) { outgoing(data, $0) },
          symbol: "arrow.up.right", tab: .commitments)
      }
    }
    .padding(19)
    .foregroundStyle(.white)
    .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 30))
  }

  private func balance(_ data: Dashboard, _ code: String) -> String {
    data.positions.first { $0.currency == code }?.available_balance.text(code) ?? "—"
  }

  /// One line per currency that has something, or a single line when none does.
  private func amounts(_ codes: [String], _ value: (String) -> Amount?) -> [String] {
    let known = codes.compactMap { code in value(code).map { (code, $0) } }
    let used = known.filter { $0.1.value != 0 }
    return (used.isEmpty ? Array(known.prefix(1)) : used).map { $0.1.text($0.0) }
      + (known.isEmpty ? ["—"] : [])
  }

  private var month: String { String(ProductDraft.day(.now).prefix(7)) }

  private func period(_ data: Dashboard, _ code: String) -> Projection.Period? {
    data.projections.first { $0.currency == code }?.periods.first { $0.month == month }
  }

  private func incoming(_ data: Dashboard, _ code: String) -> Amount? { period(data, code)?.income }

  private func outgoing(_ data: Dashboard, _ code: String) -> Amount {
    period(data, code)?.committed
      ?? Amount(
        value: data.pending(code)
          .filter { ($0.included ?? true) && ($0.overdue || $0.due_date.hasPrefix(month)) }
          .reduce(0) { $0 + $1.remaining.value })
  }

  /// The rate behind the total, or how to add it. Absent while the API does not offer rates.
  @ViewBuilder private func rateButton(_ data: Dashboard) -> some View {
    if let consolidated = data.consolidated, let code = data.foreignCurrency {
      let rate = consolidated.missing.isEmpty ? data.rate(code) : nil
      Button {
        editingRate = true
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          VStack(alignment: .leading, spacing: 1) {
            if let rate {
              Text("Estimado · " + rate.text)
              Text("Tasa del " + LocalDay.text(rate.updated_at).lowercased())
            } else {
              Text(code == "USD" ? "Agregar tasa del dólar" : "Agregar tasa de " + code)
                .fontWeight(.semibold)
              Text("Para ver tu total en pesos")
            }
          }
          Image(systemName: rate == nil ? "plus.circle" : "pencil")
        }
        .font(.footnote).foregroundStyle(Color.white.opacity(0.9))
        .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("Cambia la tasa con la que se estima tu total")
      .accessibilityIdentifier("homeRate")
    }
  }

  private func currencyBalance(_ data: Dashboard, _ code: String) -> some View {
    Button {
      jump(.accounts)
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(code == "DOP" ? "Pesos" : code == "USD" ? "Dólares" : code)
          .font(.caption).foregroundStyle(Color.white.opacity(0.85))
        Text(balanceHidden ? "••••" : balance(data, code))
          .font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .padding(.horizontal, 12).padding(.vertical, 7)
      .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
    }.buttonStyle(.plain).accessibilityIdentifier("homeBalance-" + code)
  }

  /// Money that is held but not counted, by currency.
  @ViewBuilder private func reserved(_ data: Dashboard) -> some View {
    let others = data.balanceCurrencies.compactMap { code in
      data.positions.first { $0.currency == code && $0.third_party_funds.value > 0 }?
        .third_party_funds.text(code)
    }
    let pending = data.balanceCurrencies.compactMap { code in
      data.positions.first { $0.currency == code && $0.pending_classification.value > 0 }?
        .pending_classification.text(code)
    }
    if !others.isEmpty {
      Text("Sin contar " + others.joined(separator: " y ") + " de terceros")
        .font(.subheadline).foregroundStyle(Color.white.opacity(0.85))
    }
    if !pending.isEmpty {
      Text("Por identificar · " + pending.joined(separator: " y "))
        .font(.footnote).foregroundStyle(Color.white.opacity(0.85))
    }
  }

  private func balanceAction(_ title: String, _ amounts: [String], symbol: String, tab: PepperTab) -> some View {
    Button {
      jump(tab)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.subheadline.weight(.semibold))
          .frame(width: 30, height: 30).background(.white.opacity(0.16), in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.caption).foregroundStyle(Color.white.opacity(0.85))
          ForEach(balanceHidden ? ["••••"] : amounts, id: \.self) { amount in
            Text(amount).font(.subheadline.bold()).monospacedDigit().minimumScaleFactor(0.7)
          }
        }
        Spacer(minLength: 0)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  private func expenseTile(_ data: Dashboard) -> some View {
    let activity = data.monthActivity
    let totals = activity.map { Movement.expenseTotals($0) }
    let spent = (totals ?? [:]).filter { $0.value != 0 }
    // The line follows the currency with the most spending, compared in pesos when there is a rate.
    let weight = { (code: String) -> Decimal in
      (spent[code] ?? 0) * (code == "DOP" ? 1 : data.rate(code)?.rate.value ?? 0)
    }
    let ordered = spent.keys.sorted { (weight($0), $1) > (weight($1), $0) }
    let code = ordered.first ?? data.balanceCurrencies.first ?? model.currency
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
        Text(totals.map { Amount(value: $0[code] ?? 0).text(code) } ?? "—")
          .font(.title3.bold()).monospacedDigit().minimumScaleFactor(0.7)
        ForEach(ordered.dropFirst(), id: \.self) { other in
          Text(Amount(value: spent[other] ?? 0).text(other))
            .font(.subheadline.bold()).monospacedDigit().minimumScaleFactor(0.7)
        }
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

  private func secondaryLinks(_ data: Dashboard) -> some View {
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
        ForecastView(projections: data.projections)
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
          "¿Cerrar la sesión de Popps?", isPresented: $confirmLogout, titleVisibility: .visible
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
