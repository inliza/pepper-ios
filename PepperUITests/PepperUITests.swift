import XCTest

final class PepperUITests: XCTestCase {
    @MainActor func testOpenExpenses() {
        let app = XCUIApplication()
        app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
        app.launch()
        if app.buttons["googleLogin"].waitForExistence(timeout: 3) {
            app.buttons["googleLogin"].tap()
        }
        XCTAssertTrue(app.staticTexts["Hola, Lizardo"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Hola, Lizardo"].waitForExistence(timeout: 8))
        app.tabBars.buttons["Potts"].tap()
        XCTAssertTrue(app.staticTexts["Potts"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Gastos"].tap()
        XCTAssertTrue(app.staticTexts["Almuerzo"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Inicio"].tap()
        app.buttons["Cerrar sesión"].tap()
        app.buttons["Sí, cerrar sesión"].tap()
        XCTAssertTrue(app.buttons["googleLogin"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ponle orden a tu dinero"].exists)
        XCTAssertEqual(app.buttons["googleLogin"].label, "Continuar con Google")
    }
}
