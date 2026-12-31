import SwiftUI

struct IncomeDays: View {
  let income: RecurringIncome
  var body: some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 8) {
      if let weekday = income.weekday.flatMap(IncomeWeekday.init(rawValue:)) {
        Text(weekday.label).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
          .background(Color.pepperMint, in: RoundedRectangle(cornerRadius: 15))
      }
      ForEach(income.days, id: \.self) { day in
        Text("Día \(day)").font(.headline).frame(maxWidth: .infinity, minHeight: 48).background(
          Color.pepperMint, in: RoundedRectangle(cornerRadius: 15)
        ).accessibilityLabel("Cobro el día \(day)")
      }
    }
  }
}
struct IncomeSummary: View {
  let income: RecurringIncome
  var proposal = false
  var detail = false
  var body: some View {
    VStack(spacing: 6) {
      Text("Importe por cobro").font(.subheadline).foregroundStyle(.secondary)
      Text(income.money).font(.largeTitle.bold()).monospacedDigit().minimumScaleFactor(0.55)
        .lineLimit(1)
      IncomeDays(income: income)
      if !detail { row("Concepto", income.description) }
      row("Frecuencia", income.cadence)
      if !detail { row("Cuenta", income.account) }
      if proposal { row("Moneda", income.currency) }
      if proposal || detail { row(detail ? "Desde" : "Inicio", formatted(income.starts_on)) }
      if let date = income.effective_on, date > ProductDraft.day(.now) { row("Aplica desde", formatted(date)) }
      if detail, let end = income.ends_on { row("Hasta", formatted(end)) }
      if !proposal && !detail, let next = income.upcoming().first {
        row("Próximo cobro", formatted(next))
      }
    }
  }
  func formatted(_ day: String) -> String { LocalDay.text(day, format: "d MMM yyyy") }
  @ViewBuilder func row(_ label: String, _ value: String) -> some View {
    Divider()
    LabeledContent {
      Text(value).foregroundStyle(Color.ink)
    } label: {
      Text(label).foregroundStyle(.secondary)
    }.frame(minHeight: 32)
  }
}

struct IncomesList: View {
  let store: IncomeStore
  let ask: () -> Void
  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        if let error = store.error {
          Text(error).foregroundStyle(Color.pepperError)
          Button("Reintentar") { Task { await store.reload() } }.frame(minHeight: 44)
        }
        if store.loading {
          ProgressView("Cargando ingresos…")
        } else if store.items.isEmpty && store.error == nil {
          VStack(spacing: 16) {
            Image(systemName: "calendar.badge.plus").font(.largeTitle).foregroundStyle(Color.pepper)
              .accessibilityHidden(true)
            Text("Aún no tienes ingresos recurrentes.").font(.headline)
            Button("Pedírselo a Pepper", action: ask).buttonStyle(PepperPrimaryButton())
          }.padding(20).background(Color.pepperSoft, in: RoundedRectangle(cornerRadius: 24))
        }
        ForEach(store.items) { item in
          NavigationLink(value: IncomeRoute.detail(item.id)) {
            VStack(alignment: .leading, spacing: 10) {
              HStack(spacing: 11) {
                ConceptIcon(name: item.description, category: "ingreso")
                Text(item.description)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
              }
              Text(item.money).monospacedDigit()
              Text(
                item.cadence + " · "
                  + (item.account_id == nil ? "Sin cuenta asignada" : item.account)
              ).foregroundStyle(.secondary)
            }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
              .padding(16).background(Color.pepperSoft, in: RoundedRectangle(cornerRadius: 24))
              .accessibilityElement(children: .combine)
          }.buttonStyle(.plain)
        }
      }.padding(18)
    }.background(Color.pepperHomeSurface).clearsMenu().navigationTitle("Ingresos recurrentes")
      .navigationBarTitleDisplayMode(.inline)
      .refreshable { await store.reload() }
  }
}
struct IncomeDetail: View {
  let store: IncomeStore
  let dashboard: DashboardModel
  let id: String
  @State private var selecting = false
  @State private var stopping = false
  @State private var editing = false
  @State private var projection: [IncomeProjection]?
  @State private var projectionFailed = false
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    ScrollView {
      if let item = store.items.first(where: { $0.id == id }) {
        VStack(spacing: 16) {
          VStack(spacing: 10) {
            Text(item.description).font(.title2.bold())
            IncomeSummary(income: item, detail: true)
            Divider()
            Button {
              store.error = nil
              selecting = true
            } label: {
              HStack {
                if item.account_id == nil {
                  Label("Agregar cuenta", systemImage: "plus")
                  Spacer()
                } else {
                  Text("Cuenta")
                  Spacer()
                  Text(item.account)
                }
                Image(systemName: "chevron.right").font(.caption)
              }.frame(minHeight: 48)
            }.foregroundStyle(Color.pepper)
          }.padding(16).background(Color.pepperSoft, in: RoundedRectangle(cornerRadius: 24))
          projectionCard
          if let error = store.error { Text(error).foregroundStyle(Color.pepperError) }
          if store.saving { ProgressView() }
        }.padding(18).padding(.bottom, 24).disabled(store.saving)
          .task(id: dashboard.revision) { await loadProjection(item) }
          .sheet(isPresented: $editing) {
            RecurringIncomeEditor(rule: item, repository: dashboard.repository) {
              await store.reload()
              if let current = store.items.first(where: { $0.id == id }) {
                await loadProjection(current)
              }
              await dashboard.reload()
            }
          }
          .sheet(isPresented: $selecting) {
            PepperSheet(title: "Cuenta del ingreso", saving: store.saving, message: store.error) {
              Text("Es donde esperas el depósito. No cambia tu saldo.").foregroundStyle(.secondary)
                .padding(.bottom, 12)
              ForEach(item.choices(dashboard.data?.accounts ?? []), id: \.key) { wallet in
                choice(
                  wallet.name + (wallet.last_four_digits.map { " · " + $0 } ?? "") + " · "
                    + wallet.currency, wallet, item)
              }
              choice("Ninguna en específico", nil, item)
              if store.saving { ProgressView() }
            }.interactiveDismissDisabled(store.saving)
          }
      }
    }.hidePotts(stopping || selecting || editing).background(Color.pepperHomeSurface).clearsMenu().navigationTitle(
      "Ingreso recurrente"
    )
    .navigationBarTitleDisplayMode(.inline)
    .refreshable {
      // It also reads the projection again.
      await dashboard.reload()
      await store.reload()
    }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        PepperActionsMenu {
          Button { editing = true } label: { Label("Editar", systemImage: "pencil") }
          PepperStopAction { stopping = true }
        }.disabled(store.saving || !store.items.contains { $0.id == id })
      }
    }
    .confirmationDialog("¿Detener ingreso?", isPresented: $stopping, titleVisibility: .visible) {
      Button("Detener ingreso", role: .destructive) {
        Task {
          if await store.stop(id) {
            dismiss()
            await dashboard.reload()
          }
        }
      }
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text("No se borrarán los depósitos ya registrados.")
    }
  }
  private var projectionCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      SectionTitle("Próximos cobros")
      Text("Proyección según tu calendario").font(.footnote).foregroundStyle(Color.welcomeCaption)
      if let projection {
        if projection.isEmpty { Text("Sin cobros próximos").font(.subheadline) }
        ForEach(projection) { item in
          LabeledContent(LocalDay.text(item.expected_on, format: "d MMM yyyy"),
            value: item.amount.text(item.currency)).frame(minHeight: 37)
        }
      } else if projectionFailed {
        Text("No se pudo consultar la proyección.").font(.subheadline)
      } else {
        ProgressView()
      }
    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
      .background(.background, in: RoundedRectangle(cornerRadius: 22))
  }

  private func loadProjection(_ item: RecurringIncome) async {
    do {
      let value = try await dashboard.repository.incomeProjection(item)
      if !Task.isCancelled { projection = value; projectionFailed = false }
    } catch {
      if !Task.isCancelled { projection = nil; projectionFailed = true }
    }
  }

  @ViewBuilder func choice(_ label: String, _ wallet: Wallet?, _ item: RecurringIncome) -> some View
  {
    Button {
      if wallet?.id == item.account_id {
        selecting = false
        return
      }
      Task {
        if await store.assign(id, to: wallet) {
          selecting = false
          await dashboard.reload()
        }
      }
    } label: {
      HStack {
        Text(label)
        Spacer()
        if wallet?.id == item.account_id {
          Image(systemName: "checkmark").foregroundStyle(Color.pepper)
        }
      }
      .frame(minHeight: 52).contentShape(Rectangle())
    }.disabled(store.saving).accessibilityAddTraits(
      wallet?.id == item.account_id ? .isSelected : [])
    Divider()
  }
}
