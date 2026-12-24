import SwiftUI

struct InstitutionEditor: View {
  let model: DashboardModel
  let account: Wallet
  @Environment(\.dismiss) private var dismiss
  @State private var institution = ""
  @State private var digits = ""
  @State private var saving = false
  @State private var failed = false

  var body: some View {
    Form {
      InstitutionFields(banks: model.data?.banks ?? [], institution: $institution, digits: $digits)
      Text(
        "Se aplicará a todas las monedas de esta cuenta. Los movimientos anteriores mostrarán la asociación actual."
      )
      .font(.footnote)
      if failed { Text("No se pudo guardar la asociación.").foregroundStyle(Color.pepperError) }
      Button("Guardar asociación") {
        saving = true
        Task {
          do {
            try await model.repository.save(
              "accounts/" + account.id + "/identity",
              body: ["institution_id": institution, "last_four_digits": digits], method: "PATCH")
            await model.reload()
            dismiss()
          } catch { failed = true }
          saving = false
        }
      }.disabled(saving || institution.isEmpty || digits.wholeMatch(of: /[0-9]{4}/) == nil)
    }.pepperList().hidePotts().navigationTitle(account.name).onAppear {
      institution = account.institution_id ?? ""
      digits = account.last_four_digits ?? ""
    }
  }
}

struct InstitutionFields: View {
  let banks: [BankCatalog.Bank]
  @Binding var institution: String
  @Binding var digits: String

  var showDigits = true
  var body: some View {
    PepperRow(label: "Institución") {
      Picker("Institución", selection: $institution) {
        Text("Sin asignar").tag("")
        ForEach(banks) { bank in Text(bank.name).tag(bank.id) }
      }.labelsHidden()
    }
    if showDigits {
      PepperRow(label: "Últimos 4 dígitos") {
        TextField("Opcional", text: $digits)
          .keyboardType(.numberPad)
          .onChange(of: digits) { _, text in
            digits = String(text.filter { $0.isASCII && $0.isNumber }.prefix(4))
          }
      }
    }
    if banks.isEmpty {
      Text("No hay instituciones disponibles.").foregroundStyle(Color.pepperError)
    }
  }
}
