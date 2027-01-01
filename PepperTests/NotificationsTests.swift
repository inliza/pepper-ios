import XCTest

@testable import Pepper

@MainActor
final class NotificationsTests: XCTestCase {
  private let json = """
    {"unread":2,"items":[
     {"id":"change:1","kind":"change","title":"ChatGPT hizo un cambio","body":"Gasto · RD$150","at":"2026-05-20T14:00:00.123Z","unread":true},
     {"id":"payment:1","kind":"payment","title":"Hoy toca pagar Internet","body":"RD$2,500","at":"2026-05-20T04:00:00.000Z","unread":true},
     {"id":"connection:1","kind":"connection","title":"ChatGPT se conectó a Popps","body":"Solo puede consultar tus datos.","at":"2026-05-01T14:00:00.000Z","unread":false}]}
    """

  func testWhatIsNew() throws {
    let list = try JSONDecoder().decode(Notifications.self, from: Data(json.utf8))
    XCTAssertEqual(list.payments.map(\.id), ["payment:1"])
    XCTAssertEqual(list.activity.map(\.id), ["change:1", "connection:1"])
    XCTAssertEqual(list.new(after: nil).count, 2)
    XCTAssertEqual(list.newest?.id, "change:1")
    XCTAssertEqual(list.new(after: PottsDecision.date("2026-05-20T10:00:00.000Z")).map(\.id), ["change:1"])
    XCTAssertTrue(list.new(after: PottsDecision.date(list.newest!.at)).isEmpty)
  }

  func testAnOldReadingDoesNotBringThemBack() throws {
    let list = try JSONDecoder().decode(Notifications.self, from: Data(json.utf8))
    let model = DashboardModel(repository: AppDependencies.live.dashboard)
    XCTAssertEqual(model.newNotifications, 0)
    model.show(Dashboard(notifications: list))
    XCTAssertEqual(model.newNotifications, 2)
    model.notificationsSeen = PottsDecision.date(list.newest!.at)
    // Read before the server knew that they were seen.
    model.show(Dashboard(notifications: list))
    XCTAssertEqual(model.newNotifications, 0)
  }
}
