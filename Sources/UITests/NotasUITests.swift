import XCTest

final class NotasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCajonPorBotonYSeleccion() {
        let app = XCUIApplication()
        app.launch()
        let menu = app.buttons["menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        let origin = menu.frame.minX
        shot(app, "01-inicio")
        menu.tap()
        let compra = app.buttons["drawer-card-Compra"]
        XCTAssertTrue(compra.waitForExistence(timeout: 5))
        XCTAssertTrue(compra.isHittable)
        let close = app.buttons["close-drawer"]
        XCTAssertTrue(close.isHittable)
        XCTAssertGreaterThan(close.frame.minX, origin + app.frame.width * 0.6)
        XCTAssertLessThan(compra.frame.midX, close.frame.minX)
        shot(app, "02-cajon-bajo-inicio")
        compra.tap()
        XCTAssertTrue(app.staticTexts["Leche"].waitForExistence(timeout: 5))
        app.buttons["Cerrar"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertEqual(menu.frame.minX, origin, accuracy: 2)
    }

    func testGestoDeBordeYToqueParaCerrar() {
        let app = XCUIApplication()
        app.launch()
        let menu = app.buttons["menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.46))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.46))
        center.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(menu.isHittable)
        XCTAssertFalse(app.buttons["close-drawer"].exists)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.46)).withOffset(CGVector(dx: 2, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: end)
        let close = app.buttons["close-drawer"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["drawer-card-Hoy"].isHittable)
        shot(app, "03-cajon-gesto-borde")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.4)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(menu.isHittable)
    }

    func testAjustesYDatos() {
        let app = XCUIApplication()
        app.launch()
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Importar notas"].exists)
        XCTAssertTrue(app.buttons["Exportar notas"].exists)
        shot(app, "04-ajustes")
        app.buttons["Listo"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
