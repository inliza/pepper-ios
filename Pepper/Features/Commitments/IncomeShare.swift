import SwiftUI

/// A recurring expense that is a percent of what comes in each month, such as tithe.
enum IncomeShare {
  /// Above 0 and up to 100, with two decimals at most.
  static func percent(_ text: String) -> String? {
    guard let value = ProductDraft.decimal(text, positive: true),
      let number = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")), number <= 100
    else { return nil }
    return NSDecimalNumber(decimal: number).stringValue
  }
  static func label(_ percent: Decimal) -> String {
    NSDecimalNumber(decimal: percent).stringValue + "%"
  }
}

struct IncomeShareField: View {
  @Binding var percent: String

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      PepperRow(label: "Porcentaje") {
        HStack(spacing: 4) {
          PepperNumericField(
            text: $percent, title: "Porcentaje de tus ingresos", suggested: true, placeholder: "10")
          Text("%").foregroundStyle(Color.welcomeCaption).accessibilityHidden(true)
        }
      }
      Text(
        "Popps lo calcula con lo que recibes cada mes y lo que falta por cobrar. El dinero de otros no cuenta."
      )
      .font(.footnote).foregroundStyle(Color.welcomeCaption)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
    }
  }
}
