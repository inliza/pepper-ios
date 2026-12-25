import SwiftUI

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
