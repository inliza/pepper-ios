import XCTest

final class WalletUITests: XCTestCase {
  @MainActor func testCollapsedWalletShowsEveryAccount() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let names = ["Nómina", "Reserva", "Diaria", "Consultorio", "Ahorro"]
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      "["
      + names.enumerated().map { index, name in
        #"{"id":"w\#(index)","name":"\#(name)","kind":"bank","currency":"DOP","balance":"1000","personal_balance":"1000","last_four_digits":"000\#(index)"}"#
      }.joined(separator: ",") + "]"
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.tabBars.buttons["Cuentas"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Cuentas"].tap()
    let stack = app.buttons["Expandir cuentas"]
    XCTAssertTrue(stack.waitForExistence(timeout: 5))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Cuentas contraídas"
    shot.lifetime = .keepAlways
    add(shot)
    // One full card, and the heading of each of the other four.
    XCTAssertGreaterThan(stack.frame.height, 108 + 4 * 30)
    stack.tap()
    for index in names.indices {
      XCTAssertTrue(app.buttons["walletAccount-w\(index)DOP"].waitForExistence(timeout: 5))
    }
  }
}
