import SwiftUI

struct IncomeDays: View {
  let income: RecurringIncome
  var body: some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 8) {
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
      Text(value).fontWeight(.semibold).foregroundStyle(Color.ink)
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
            Button("Pedírselo a Potts", action: ask).buttonStyle(PepperPrimaryButton())
          }.padding(20).background(.background, in: RoundedRectangle(cornerRadius: 24))
        }
        ForEach(store.items) { item in
          NavigationLink(value: IncomeRoute.detail(item.id)) {
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Text(item.description).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
              }
              Text(item.money).font(.title2.bold()).monospacedDigit()
              Text(item.cadence + " · " + item.account).foregroundStyle(.secondary)
              if let next = item.upcoming().first {
                Label(
                  "Próximo cobro · " + LocalDay.text(next, format: "d MMM yyyy"),
                  systemImage: "calendar"
                ).font(.subheadline)
              }
            }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
              .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
              .accessibilityElement(children: .combine)
          }.buttonStyle(.plain)
        }
      }.padding(18)
    }.background(Color(.systemGroupedBackground)).navigationTitle("Ingresos recurrentes")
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
                  Text(item.account).bold()
                }
                Image(systemName: "chevron.right").font(.caption)
              }.frame(minHeight: 48)
            }.foregroundStyle(Color.pepper)
          }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
          let dates = item.upcoming()
          if !dates.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
              Text("Próximos cobros").font(.headline)
              ForEach(dates, id: \.self) { date in
                LabeledContent(LocalDay.text(date, format: "d MMM yyyy"), value: item.money).frame(
                  minHeight: 44)
              }
            }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
          }
          if let error = store.error { Text(error).foregroundStyle(Color.pepperError) }
          if store.saving { ProgressView() }
          Button("Detener ingreso", role: .destructive) { stopping = true }.frame(minHeight: 48)
            .confirmationDialog(
              "¿Detener ingreso?", isPresented: $stopping, titleVisibility: .visible
            ) {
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
        }.padding(18).padding(.bottom, 24).disabled(store.saving)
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
    }.hidePotts(stopping || selecting).background(Color(.systemGroupedBackground)).navigationTitle(
      "Ingreso recurrente"
    )
    .navigationBarTitleDisplayMode(.inline)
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
