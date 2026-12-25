import SwiftUI

enum EntryType: String, Identifiable {
  case account, income
  var id: String { rawValue }
}

struct EntryForm: View {
  let model: DashboardModel
  let type: EntryType
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var amount = ""
  @State private var selection = ""
  @State private var saving = false
  @State private var error: String?
  @State private var confirm = false
  @State private var externalID = UUID().uuidString
  private var wallets: [Wallet] {
    model.data?.accounts.filter { ["bank", "cash"].contains($0.kind) } ?? []
  }
  private var wallet: Wallet? { wallets.first { $0.key == selection } }

  var body: some View {
    if type == .account {
      ProductSheet(model: model, kind: .bank)
    } else if wallets.isEmpty {
      PepperSheet(title: "Registrar ingreso") {
        Text("Primero agrega una cuenta bancaria o efectivo desde Productos.").padding()
      }
    } else {
      PepperSheet(
        title: "Registrar ingreso", action: "Registrar ingreso", saving: saving,
        disabled: wallet == nil || ProductDraft.decimal(amount, positive: true) == nil
          || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 100,
        message: error, submit: { confirm = true }
      ) {
        PepperAmount(
          label: "Monto recibido hoy", currency: wallet?.currency ?? model.currency, amount: $amount
        ).padding(.bottom, 18)
        PepperRow(label: "Destino") {
          Picker("Destino", selection: $selection) {
            Text("Elige una cuenta").tag("")
            ForEach(wallets, id: \.key) { a in
              Text((model.data?.label(a) ?? a.name) + " · " + a.currency).tag(a.key)
            }
          }.labelsHidden()
        }
        PepperRow(label: "Concepto") { TextField("Ingreso", text: $name) }
      }
      .confirmationDialog(
        "\(name) · \(wallet?.currency ?? "") \(amount) en \(wallet?.name ?? "")",
        isPresented: $confirm, titleVisibility: .visible
      ) {
        Button("Confirmar") { Task { await save() } }
      }
    }
  }
  private func save() async {
    guard let wallet, let value = ProductDraft.decimal(amount, positive: true), !saving else {
      return
    }
    saving = true
    defer { saving = false }
    do {
      try await model.repository.save(
        "transactions",
        body: [
          "kind": "income", "description": name, "account_id": wallet.id,
          "currency": wallet.currency, "amount": value, "external_id": externalID,
          "occurred_at": Date().ISO8601Format(),
        ])
      await model.reload()
      dismiss()
    } catch {
      self.error = "No pudimos confirmar el registro. Revisa tus datos antes de reintentar."
    }
  }
}
