import Foundation

/// What the phone is asked to announce, and when.
struct ReminderSettings: Equatable, Sendable {
  var on = false
  /// Minutes after midnight.
  var minutes = 9 * 60
  /// Also the day before.
  var dayBefore = false
  var amounts = true
}

/// One notice for a day, however many payments it has.
struct Reminder: Equatable, Identifiable, Sendable {
  static let prefix = "pepper.payment."
  let id: String
  /// The day it shows, and the day of the payments it announces.
  let shows, due: String
  let names: [String]
  let title, body: String
}

enum ReminderPlan {
  /// A pending payment, as "Por pagar" lists it.
  struct Line: Equatable, Sendable {
    let day, name, currency: String
    let amount: Decimal
    var estimated = false
  }

  /// iOS keeps the nearest 64 notices of an app and drops the others.
  static let limit = 60

  /// Nil when the payments could not be read, so that what is scheduled stays.
  static func lines(_ data: Dashboard) -> [Line]? {
    guard let due = data.budget?.due else { return nil }
    return (due.items + due.later).filter { $0.to_pay.value > 0 }.map { item in
      Line(
        day: item.due_date,
        name: item.group == "cards" ? data.account(of: item)?.titled ?? item.description : item.description,
        currency: item.currency, amount: item.to_pay.value, estimated: item.estimated)
    }
  }

  static func reminders(_ lines: [Line], settings: ReminderSettings, now: Date = .now) -> [Reminder] {
    guard settings.on else { return [] }
    let days = Dictionary(grouping: lines, by: \.day)
    return days.keys.sorted().flatMap { day -> [Reminder] in
      (settings.dayBefore ? [true, false] : [false]).compactMap { early in
        let shows = early ? shift(day, by: -1) : day
        guard let shows, let date = date(shows, minutes: settings.minutes), date > now else { return nil }
        return reminder(days[day] ?? [], due: day, shows: shows, early: early, amounts: settings.amounts)
      }
    }.sorted { ($0.shows, $0.id) < ($1.shows, $1.id) }.prefix(limit).map { $0 }
  }

  private static func reminder(
    _ lines: [Line], due: String, shows: String, early: Bool, amounts: Bool
  ) -> Reminder {
    // A card owed in two currencies is one payment to remember.
    let names = lines.reduce(into: [String]()) { if !$0.contains($1.name) { $0.append($1.name) } }
    let day = early ? "Mañana" : "Hoy"
    let total = amounts ? total(lines) : nil
    let title = names.count == 1 ? "\(day) toca pagar \(names[0])" : "\(day) tienes \(names.count) pagos"
    let body: String
    if names.count == 1 {
      body = (total.map { $0 + ". " } ?? "") + "Cuando lo pagues, regístralo en Popps."
    } else {
      body = list(names) + (total.map { ". En total, " + $0 + "." } ?? ".")
    }
    return Reminder(
      id: Reminder.prefix + due + (early ? ".before" : ".due"), shows: shows, due: due, names: names,
      title: title, body: body)
  }

  /// Each currency on its own, without converting.
  private static func total(_ lines: [Line]) -> String {
    let codes = Set(lines.map(\.currency)).sorted()
    return codes.map { code in
      let rows = lines.filter { $0.currency == code }
      return (rows.contains(where: \.estimated) ? "≈\u{00A0}" : "")
        + Amount(value: rows.reduce(0) { $0 + $1.amount }).text(code)
    }.joined(separator: " y ")
  }

  static func list(_ names: [String]) -> String {
    let shown = names.count > 3 ? Array(names.prefix(2)) + ["\(names.count - 2) más"] : names
    guard let last = shown.last, shown.count > 1 else { return shown.first ?? "" }
    return shown.dropLast().joined(separator: ", ") + " y " + last
  }

  static func moment(_ day: String, minutes: Int) -> DateComponents? {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = ProductDraft.zone
    return DateComponents(
      calendar: calendar, timeZone: calendar.timeZone, year: parts[0], month: parts[1], day: parts[2],
      hour: minutes / 60, minute: minutes % 60)
  }

  private static func date(_ day: String, minutes: Int) -> Date? { moment(day, minutes: minutes)?.date }

  private static func shift(_ day: String, by days: Int) -> String? {
    // Noon, so that a change of hour never skips a day.
    date(day, minutes: 720).map { ProductDraft.day($0.addingTimeInterval(Double(days) * 86_400)) }
  }
}
