import SwiftUI

struct AccountsList: View {
  let model: DashboardModel
  @State private var selected: ProductKind?
  @State private var addingParty = false
  @State private var added: String?
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack {
          Text("Cuentas").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
          Spacer()
          Menu {
            ForEach(ProductKind.allCases) { kind in
              Button {
                selected = kind
              } label: {
                Label(kind.label, systemImage: kind.icon)
                Text(kind.hint)
              }
            }
            Button {
              added = nil
              addingParty = true
            } label: {
              Label("Tercero", systemImage: "person.2")
              Text("Dinero que guardas para otra persona o negocio")
            }
          } label: {
            Image(systemName: "plus").font(.title3.bold()).frame(width: 44, height: 44)
              .background(Color.pepperMint, in: Circle())
          }.accessibilityLabel("Agregar producto").disabled(model.data == nil)
        }
        if let added {
          Label("Listo. \(added) está agregado.", systemImage: "checkmark")
            .font(.subheadline.bold()).foregroundStyle(Color.pepper)
        }
        if let data = model.data {
          if data.accounts.isEmpty {
            ForEach(ProductKind.allCases) { kind in
              Button {
                selected = kind
              } label: {
                HStack(spacing: 14) {
                  Image(systemName: kind.icon).font(.title3).frame(width: 32)
                  VStack(alignment: .leading) {
                    Text(kind.label).bold().foregroundStyle(Color.ink)
                    Text(kind.hint).font(.subheadline).foregroundStyle(Color.welcomeCaption)
                  }
                  Spacer()
                  Image(systemName: "plus")
                }.contentShape(Rectangle())
              }
              Divider()
            }
          } else {
            group("Tu dinero", ["bank", "cash"], data)
            group("Tarjetas de crédito", ["credit_card"], data)
            group("Préstamos", ["loan"], data)
            group("Por cobrar", ["receivable"], data)
          }
          PartyMoney(data: data)
        } else if model.error == nil {
          ProgressView()
        }
        if let message = model.error { Text(message).foregroundStyle(Color.pepperError) }
      }.padding(22)
    }
    .refreshable { await model.reload() }
    .hidePotts(selected != nil || addingParty)
    .sheet(item: $selected) { ProductSheet(model: model, kind: $0) }
    .sheet(isPresented: $addingParty) {
      PartySheet(model: model) {
        added = $0
        AccessibilityNotification.Announcement("Listo. \($0) está agregado.").post()
      }
    }
  }

  @ViewBuilder private func group(_ title: String, _ kinds: [String], _ data: Dashboard)
    -> some View
  {
    let rows = data.accounts.filter { kinds.contains($0.kind) }
    if !rows.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        Text(title).font(.subheadline.bold()).foregroundStyle(Color.welcomeCaption).padding(
          .bottom, 6)
        if title == "Tu dinero" {
          ForEach(data.ownTotals.keys.sorted(), id: \.self) { code in
            Text(Amount(value: data.ownTotals[code] ?? 0).text(code)).font(.title2.bold()).padding(
              .vertical, 4)
          }
        }
        ForEach(rows, id: \.key) { a in
          NavigationLink(value: a.key) {
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text(a.name).font(.headline)
                Text(
                  [
                    data.banks.first(where: { $0.id == a.institution_id })?.name,
                    a.last_four_digits, a.currency,
                  ].compactMap { $0 }.joined(separator: " · ")
                )
                .font(.subheadline).foregroundStyle(Color.welcomeCaption)
                if a.kind == "loan" && !data.loans.contains(where: { $0.account_id == a.id }) {
                  Text("Completar cuotas").font(.caption.bold()).foregroundStyle(Color.pepper)
                }
              }
              Spacer()
              Text(a.amountLabel).font(.subheadline.bold()).multilineTextAlignment(.trailing)
            }.padding(.vertical, 14).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Divider()
        }
      }
    }
  }
}

struct ProductDetail: View {
  let model: DashboardModel
  let key: String
  @State private var completing = false
  var body: some View {
    List {
      if let data = model.data, let a = data.accounts.first(where: { $0.key == key }) {
        Section {
          Text(data.label(a)).font(.headline)
          Text(a.amountLabel).font(.title2.bold())
          if let limit = a.credit_limit {
            LabeledContent("Límite", value: limit.text(a.currency))
            LabeledContent("Crédito disponible", value: a.balance?.text(a.currency) ?? "—")
          }
          if ["bank", "credit_card", "loan"].contains(a.kind) {
            NavigationLink("Editar institución") { InstitutionEditor(model: model, account: a) }
          }
        }
        if a.kind == "loan" {
          Section("Cuotas") {
            if let loan = data.loans.first(where: { $0.account_id == a.id }) {
              LabeledContent("Cuota mensual", value: a.currency + " " + loan.installment)
              LabeledContent("Tasa anual", value: loan.annual_rate + " %")
              LabeledContent("Primer vencimiento", value: loan.next_due_date)
              if let last = loan.last_due_date { LabeledContent("Última cuota", value: last) }
            } else {
              Button("Completar cuotas") { completing = true }
                .sheet(isPresented: $completing) {
                  ProductSheet(model: model, kind: .loan, existing: a)
                }
            }
          }
        }
        AccountActivity(account: a, model: model, data: data)
      }
    }.hidePotts(completing).navigationTitle("Detalle").refreshable { await model.reload() }
  }
}
