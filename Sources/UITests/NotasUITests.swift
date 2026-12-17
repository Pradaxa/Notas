import XCTest
final class NotasUITests: XCTestCase {
    func testInicioYCajon() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 10))
        shot(app, "01-inicio")
        app.buttons["menu"].tap()
        XCTAssertTrue(app.navigationBars["Notas"].waitForExistence(timeout: 5))
        shot(app, "02-cajon")
        // Deslizar primera fila a izquierda: debe salir Eliminar nativo
        let cell = app.cells.firstMatch
        if cell.exists { cell.swipeLeft() }
        shot(app, "03-cajon-deslizar")
    }
    func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways; add(a)
    }
}
