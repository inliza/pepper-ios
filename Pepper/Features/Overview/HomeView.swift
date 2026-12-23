import SwiftUI

struct HomeView: View {
  let name: String
  let logout: () -> Void
  @Bindable var model: DashboardModel
  let incomes: IncomeStore
  let jump: (PepperTab) -> Void
  @State private var profile = false
  @State private var confirmLogout = false
  @Environment(\.scenePhase) private var phase
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Text(name.isEmpty ? "Hola" : "Hola, \(name)").font(.largeTitle.bold())
              .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
              profile = true
            } label: {
              Image(systemName: "person.circle").font(.title2).frame(width: 44, height: 44)
            }.accessibilityLabel("Perfil")
          }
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
            let position = data.positions.first { $0.currency == code }
            Button {
              jump(.accounts)
            } label: {
              VStack(alignment: .leading, spacing: 10) {
                Text("Tu dinero disponible").font(.headline)
                Text(
                  position?.available_balance.text(code)
                    ?? (data.accounts.isEmpty ? "Agregar cuenta" : "Sin saldo disponible")
                ).font(.largeTitle.bold()).minimumScaleFactor(0.6)
                if let p = position {
                  if p.third_party_funds.value > 0 {
                    Text("Sin contar " + p.third_party_funds.text(code) + " de terceros")
                  }
                  if p.pending_classification.value > 0 {
                    Text("Por identificar · " + p.pending_classification.text(code))
                  }
                }
              }.frame(maxWidth: .infinity, alignment: .leading).padding(22).foregroundStyle(.white)
                .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 24))
            }.buttonStyle(.plain)
            Text("Cobros y pagos").font(.headline)
            VStack(spacing: 12) {
              let next = incomes.items.filter { $0.currency == code }.compactMap { income in
                income.upcoming().first.map { ($0, income) }
              }.min { $0.0 < $1.0 }
              Button {
                jump(.incomes)
              } label: {
                block(
                  "Próximo cobro",
                  next.map { LocalDay.text($0.0) + " · " + $0.1.description }
                    ?? (incomes.error ?? "Sin cobros programados"), next?.1.money)
              }
              Divider()
              let bills = data.pending(code).filter { $0.included ?? true }
              Button {
                jump(.commitments)
              } label: {
                block(
                  "Por pagar",
                  String(bills.count) + (bills.count == 1 ? " compromiso" : " compromisos"),
                  Amount(value: bills.reduce(0) { $0 + $1.remaining.value }).text(code))
              }
            }.buttonStyle(.plain).card()
            NavigationLink {
              ActivityView(data: data, repository: model.repository)
            } label: {
              VStack(spacing: 12) {
                HStack {
                  Text("Últimos movimientos").font(.headline)
                  Spacer()
                  Text("Ver todos").font(.subheadline).foregroundStyle(Color.pepper)
                }
                VStack(spacing: 4) {
                  if let items = data.activity {
                    if items.isEmpty { Text("Sin movimientos") }
                    ForEach(items.prefix(3)) { item in
                      LedgerRow(item: item, data: data)
                      if item.id != items.prefix(3).last?.id { Divider() }
                    }
                  } else {
                    Text("No se pudieron cargar los movimientos.")
                  }
                }.card()
              }
            }.buttonStyle(.plain)
            VStack(spacing: 10) {
              NavigationLink {
                GoalsView(repository: model.repository)
              } label: {
                access("Metas", "scope")
              }
              Divider()
              if let alerts = data.alerts {
                NavigationLink {
                  InboxList(repository: model.repository, initial: alerts)
                } label: {
                  access(
                    "Bandeja · " + String(alerts.items.count) + (alerts.has_more ? "+" : ""),
                    "envelope")
                }
              } else {
                Text("Bandeja no disponible")
              }
              Divider()
              NavigationLink {
                ForecastView(projection: data.projections.first { $0.currency == code })
              } label: {
                access("Evolución", "chart.line.uptrend.xyaxis")
              }
            }.card()
          } else if model.loading {
            ProgressView()
          }
        }.padding(.horizontal, 18).padding(.bottom, 18)
      }.background(Color(.systemGroupedBackground)).refreshable { await model.reload() }
        .onChange(of: phase) { _, next in if next == .active { Task { await model.reload() } } }
        .hidePotts(profile || confirmLogout)
        .sheet(isPresented: $profile) {
          PepperSheet(title: "Perfil") {
            Text(name.isEmpty ? "Google" : name).font(.title2.bold()).padding()
            Button("Cerrar sesión", role: .destructive) { confirmLogout = true }.padding()
              .confirmationDialog(
                "¿Cerrar la sesión de Pepper?", isPresented: $confirmLogout,
                titleVisibility: .visible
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
  }
  func access(_ text: String, _ icon: String) -> some View {
    HStack {
      Label(text, systemImage: icon)
      Spacer()
      Image(systemName: "chevron.right")
    }.frame(minHeight: 44)
  }
  func block(_ title: String, _ detail: String, _ amount: String?) -> some View {
    LabeledContent {
      if let amount { Text(amount).bold().foregroundStyle(Color.ink) }
    } label: {
      Text(title).bold()
      Text(detail).font(.footnote)
    }.multilineTextAlignment(.leading).frame(minHeight: 48).contentShape(Rectangle())
  }
}

extension View {
  func card() -> some View {
    frame(maxWidth: .infinity, alignment: .leading).padding(18).background(
      .background, in: RoundedRectangle(cornerRadius: 20))
  }
}
