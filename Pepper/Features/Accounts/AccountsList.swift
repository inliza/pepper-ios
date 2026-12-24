import SwiftUI

struct AccountsList: View {
  let model: DashboardModel
  let name: String
  @State private var selected: ProductKind?
  @State private var addingParty = false
  @State private var added: String?
  @State private var expanded = false
  @State private var transferring = false
  @State private var notice = TransactionUndo()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var size
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack {
          Text("Cuentas").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
          Spacer()
          if TransferDraft.accounts(model.data?.accounts ?? []).count > 1 {
            Button { transferring = true } label: {
              Image(systemName: "arrow.left.arrow.right").font(.body.bold())
                .frame(width: 44, height: 44).background(Color.pepperSoft, in: Circle())
            }.accessibilityLabel("Transferir entre cuentas")
          }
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
              .background(Color.pepperSoft, in: Circle())
          }.accessibilityLabel("Agregar producto").disabled(model.data == nil)
        }
        if let added {
          Label(confirmation(for: added), systemImage: "checkmark")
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
            wallet(data)
            products("Tarjetas y préstamos", kinds: ["credit_card", "loan"], data: data)
            products("Por cobrar", kinds: ["receivable"], data: data)
          }
          PartyMoney(data: data)
        } else if model.error == nil {
          ProgressView()
        }
        if let message = model.error { Text(message).foregroundStyle(Color.pepperError) }
      }.padding(20).foregroundStyle(Color.ink)
    }.background(Color.pepperHomeSurface)
    .refreshable { await model.reload() }
    .safeAreaInset(edge: .top, spacing: 0) {
      TransactionUndoBanner(undo: notice) {}.padding(.horizontal, 20)
    }
    .hidePotts(selected != nil || addingParty || transferring)
    .sheet(isPresented: $transferring) {
      TransferSheet(model: model) { notice.present($0, for: nil) }
    }
    .sheet(item: $selected) { ProductSheet(model: model, kind: $0) }
    .sheet(isPresented: $addingParty) {
      PartySheet(model: model) {
        added = $0
        AccessibilityNotification.Announcement(confirmation(for: $0)).post()
      }
    }
  }

  private func confirmation(for party: String) -> String {
    "Listo, \(name). \(party) está agregado."
  }

  @ViewBuilder private func wallet(_ data: Dashboard) -> some View {
    let rows = data.accounts.filter { ["bank", "cash"].contains($0.kind) }
    if !rows.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Tu dinero").font(.subheadline).foregroundStyle(Color.welcomeCaption)
          Spacer()
          if rows.count > 1 && !size.isAccessibilitySize {
            Button {
              toggleWallet()
            } label: {
              Label(expanded ? "Contraer" : "Expandir", systemImage: expanded ? "chevron.up" : "square.stack")
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }.buttonStyle(.plain).accessibilityIdentifier("walletToggle")
          }
        }
        ForEach(data.ownTotals.keys.sorted(), id: \.self) { code in
          Text(Amount(value: data.ownTotals[code] ?? 0).text(code))
            .font(.largeTitle.bold()).monospacedDigit()
        }
        if expanded || size.isAccessibilitySize || rows.count == 1 {
          VStack(spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.element.key) { index, account in
              NavigationLink(value: account.key) {
                accountCard(account, index: index)
              }.buttonStyle(.plain).accessibilityIdentifier("walletAccount-" + account.key)
            }
          }
        } else {
          Button {
            toggleWallet()
          } label: {
            VStack(spacing: -70) {
              ForEach(Array(rows.prefix(3).enumerated()), id: \.element.key) { index, account in
                accountCard(account, index: index, compact: index < min(rows.count, 3) - 1)
              }
            }
          }.buttonStyle(.plain)
            .accessibilityLabel("Expandir cuentas")
            .accessibilityValue("\(rows.count)")
        }
      }
    }
  }

  private func toggleWallet() {
    withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.8)) {
      expanded.toggle()
    }
  }

  private func accountCard(_ account: Wallet, index: Int, compact: Bool = false) -> some View {
    let palette: [Color] = [.pepperGreen, .pepperSandStrong, .pepperMintStrong]
    let tone = index % palette.count
    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(account.name).font(.headline)
        Spacer(minLength: 4)
        Text(account.last_four_digits.map { "••" + $0 } ?? account.currency)
          .font(.subheadline).foregroundStyle(tone == 0 ? .white.opacity(0.84) : Color.welcomeCaption)
      }
      if !compact {
        Text(account.amountLabel).font(.title2.bold()).monospacedDigit()
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 16).padding(.vertical, compact ? 9 : 14)
    .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
    .foregroundStyle(tone == 0 ? .white : Color.ink)
    .background(palette[tone], in: RoundedRectangle(cornerRadius: 24))
    .contentShape(RoundedRectangle(cornerRadius: 24))
  }

  @ViewBuilder private func products(_ title: String, kinds: [String], data: Dashboard) -> some View {
    let rows = kinds.flatMap { kind in data.accounts.filter { $0.kind == kind } }
    if !rows.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
        ForEach(rows, id: \.key) { account in
          NavigationLink(value: account.key) {
            VStack(alignment: .leading, spacing: 8) {
              LabeledContent {
                Text(account.amountLabel).font(.subheadline.bold()).monospacedDigit()
              } label: {
                VStack(alignment: .leading, spacing: 3) {
                  Text(account.name).font(.headline)
                  let bank = data.banks.first { $0.id == account.institution_id }?.name
                  Text([bank, account.last_four_digits.map { "••" + $0 }, account.currency]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(Color.welcomeCaption)
                }
              }
              if let limit = account.credit_limit, let debt = account.debt, limit.value > 0 {
                ProgressView(value: min(1, NSDecimalNumber(decimal: debt / limit.value).doubleValue))
                  .tint(Color.pepper)
                  .accessibilityLabel("Crédito utilizado")
                Text("Crédito disponible " + (account.balance?.text(account.currency) ?? "—"))
                  .font(.footnote).foregroundStyle(Color.welcomeCaption)
              }
              if account.kind == "loan" && !data.loans.contains(where: { $0.account_id == account.id }) {
                Text("Completar cuotas").font(.caption.bold()).foregroundStyle(Color.pepper)
              }
            }.padding(.vertical, 8).contentShape(Rectangle())
          }.buttonStyle(.plain)
          if account.key != rows.last?.key { Divider() }
        }
      }
    }
  }
}

struct ProductDetail: View {
  let model: DashboardModel
  let key: String
  @State private var completing = false
  @State private var editingInstitution = false
  @State private var transferring = false
  @State private var notice = TransactionUndo()
  private var transferable: Bool {
    let accounts = TransferDraft.accounts(model.data?.accounts ?? [])
    return accounts.count > 1 && accounts.contains { $0.key == key }
  }
  private var editable: Wallet? {
    model.data?.accounts.first {
      $0.key == key && ["bank", "credit_card", "loan"].contains($0.kind)
    }
  }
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
    }.hidePotts(completing || transferring).navigationTitle("Detalle").refreshable { await model.reload() }
      .toolbar {
        if editable != nil || transferable {
          ToolbarItem(placement: .topBarTrailing) {
            PepperActionsMenu {
              if transferable {
                Button { transferring = true } label: {
                  Label("Transferir", systemImage: "arrow.left.arrow.right")
                }
              }
              if editable != nil {
                Button { editingInstitution = true } label: {
                  Label("Editar institución", systemImage: "building.columns")
                }
              }
            }
          }
        }
      }
      .safeAreaInset(edge: .top, spacing: 0) {
        TransactionUndoBanner(undo: notice) {}.padding(.horizontal, 20)
      }
      .sheet(isPresented: $transferring) {
        TransferSheet(model: model, source: key) { notice.present($0, for: nil) }
      }
      .navigationDestination(isPresented: $editingInstitution) {
        if let editable { InstitutionEditor(model: model, account: editable) }
      }
  }
}
