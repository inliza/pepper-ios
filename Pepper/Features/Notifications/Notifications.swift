import Foundation

/// What happened lately: changes an outside assistant made and payments that are due.
struct Notifications: Decodable, Sendable {
  struct Item: Decodable, Identifiable, Sendable, Equatable {
    let id, kind, title, body, at: String
    let unread: Bool
    var isPayment: Bool { kind == "payment" }
  }
  let items: [Item]

  var payments: [Item] { items.filter(\.isPayment) }
  var activity: [Item] { items.filter { !$0.isPayment } }

  /// Those after the last look. `seen` is the look of this session, which the server may not know yet.
  func new(after seen: Date?) -> [Item] {
    items.filter { item in
      guard item.unread else { return false }
      guard let seen, let at = PottsDecision.date(item.at) else { return true }
      return at > seen
    }
  }
  var newest: Item? {
    items.max { (PottsDecision.date($0.at) ?? .distantPast) < (PottsDecision.date($1.at) ?? .distantPast) }
  }
}

extension DashboardRepository {
  func seeNotifications(through: String) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") { return }
    #endif
    try await save("notifications/seen", body: ["through": through])
  }
}

extension DashboardModel {
  var newNotifications: Int { data?.notifications?.new(after: notificationsSeen).count ?? 0 }

  /// Clears the bell now. If the server cannot be told, they are new again the next time the app opens.
  func seeNotifications() async {
    guard let list = data?.notifications, newNotifications > 0, let newest = list.newest else { return }
    notificationsSeen = PottsDecision.date(newest.at)
    try? await repository.seeNotifications(through: newest.at)
  }
}

#if DEBUG && targetEnvironment(simulator)
  enum DemoNotifications {
    static var current: Notifications? {
      guard let json = ProcessInfo.processInfo.environment["PEPPER_TEST_NOTIFICATIONS"] else {
        return Notifications(items: [])
      }
      return try? JSONDecoder().decode(Notifications.self, from: Data(json.utf8))
    }
  }
#endif
