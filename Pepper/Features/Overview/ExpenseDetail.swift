import SwiftUI

struct MovementReceipt: View {
  private let original: Movement
  let category: String?
  let data: Dashboard
  let personal: Bool
  /// With the names just saved, before the list is read again.
  @State private var edited: Movement?
  @State private var editing = false
  /// Of the user, by id. Nil until they are read.
  @State private var names: [String: String]?
  @Environment(\.dismiss) private var dismiss
  @Environment(DashboardModel.self) private var model: DashboardModel?

  init(expense: Movement, category: String?, data: Dashboard, personal: Bool = true) {
    original = expense
    self.category = category
    self.data = data
    self.personal = personal
  }
  private var expense: Movement { edited ?? original }
  private var categoryName: String? {
    guard let id = expense.category_id else { return nil }
    return names?[id] ?? (id == original.category_id ? category : nil)
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        VStack(spacing: 8) {
          ConceptIcon(name: expense.name, category: expense.hint(categoryName), size: 102)
          Text(expense.name).font(.title3)
          Text(expense.receiptAmount(personal: personal))
            .font(.largeTitle.bold()).monospacedDigit()
          Text(categoryName ?? expense.receiptType)
            .font(.subheadline)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.pepperCardPaper, in: Capsule())
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 28)
        .frame(maxWidth: .infinity)
        .background(Color.pepperSand, in: ReceiptShape())
        VStack(spacing: 0) {
          if let place = expense.place { receiptRow(place.label, value: place.name) }
          if expense.isExpense, !expense.isThirdPartyMovement {
            if expense.category_id == nil {
              receiptRow("Categoría", value: "Sin categoría")
            } else if let categoryName {
              receiptRow("Categoría", value: categoryName)
            }
          }
          receiptRow("Fecha", value: LocalDay.text(expense.occurred_at, format: "d 'de' MMMM 'de' yyyy"))
          let account = data.accounts.first { $0.id == expense.account_id && $0.currency == expense.currency }
          if expense.destination_account_id != nil {
            receiptRow("Cuenta", value: data.route(expense))
          } else {
            receiptRow(expense.kind == "income" ? "Entró en" : "Salió de",
              value: account.map(data.label) ?? "Cuenta no disponible")
          }
          if personal, let share = expense.personal_amount, share.value != expense.amount.value {
            receiptRow("Importe del movimiento", value: expense.amount.text(expense.currency))
          }
          if !personal, let share = expense.personal_amount,
            ["income", "expense"].contains(expense.kind), share.value != expense.amount.value
          {
            receiptRow("Parte personal", value: share.text(expense.currency))
          }
        }
        Button("Listo") { dismiss() }.buttonStyle(PepperPrimaryButton())
      }.padding(20).foregroundStyle(Color.ink)
    }
    .background(Color.pepperHomeSurface).clearsMenu().navigationTitle("Movimiento").navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .toolbar {
      if model != nil, expense.canEditWords {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Editar") { editing = true }.tint(.pepper)
        }
      }
    }
    .task {
      guard expense.isExpense, names == nil, let model else { return }
      names = await model.repository.expenseReferenceData().categoryNames
    }
    .sheet(isPresented: $editing) {
      if let model { MovementWordsSheet(item: expense, model: model) { edited = $0 } }
    }
    .hidePotts()
  }

  private func receiptRow(_ title: String, value: String) -> some View {
    VStack(spacing: 0) {
      LabeledContent {
        Text(value).foregroundStyle(Color.ink)
      } label: {
        Text(title).foregroundStyle(Color.welcomeCaption)
      }.padding(.vertical, 14)
      Divider()
    }
  }
}

extension Movement {
  var isThirdPartyMovement: Bool {
    ["income", "expense"].contains(kind) && personal_amount?.value == 0
  }

  var receiptType: String {
    if isThirdPartyMovement { return "Dinero de terceros" }
    switch kind {
    case "income": return "Ingreso"
    case "transfer": return "Traspaso"
    case "exchange": return "Cambio de moneda"
    case "card_payment": return "Pago de tarjeta"
    case "loan_payment": return "Pago de préstamo"
    default: return "Gasto"
    }
  }

  func receiptAmount(personal: Bool) -> String {
    let value = personal ? personal_amount ?? amount : amount
    let sign = kind == "income" ? "+" : ["transfer", "exchange"].contains(kind) ? "" : "−"
    return sign + value.text(currency)
  }
}

private struct ReceiptShape: Shape {
  func path(in rect: CGRect) -> Path {
    let radius = min(30, rect.width / 2)
    let notchCount = max(1, Int(rect.width / 16))
    let step = rect.width / CGFloat(notchCount)
    let bottom = rect.maxY - 6
    return Path { path in
      path.move(to: CGPoint(x: rect.minX, y: rect.minY + radius))
      path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: rect.origin)
      path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
      path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius),
        control: CGPoint(x: rect.maxX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
      for i in (0..<notchCount).reversed() {
        path.addLine(to: CGPoint(x: rect.minX + (CGFloat(i) + 0.5) * step, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + CGFloat(i) * step, y: bottom))
      }
      path.closeSubpath()
    }
  }
}
