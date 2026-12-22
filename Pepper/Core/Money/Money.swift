import Foundation

struct Money: Codable, Equatable, Sendable {
    enum Currency: String, Codable, Sendable { case DOP, USD }
    let amount: Decimal
    let currency: Currency

    var formatted: String {
        let symbol = currency == .DOP ? "RD$" : "US$"
        return symbol + amount.formatted(.number.locale(Locale(identifier: "es_DO")).precision(.fractionLength(0...2)))
    }
}
