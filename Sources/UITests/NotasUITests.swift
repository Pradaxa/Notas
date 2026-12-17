import XCTest

final class NotasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCajonPorBotonYSeleccion() {
        let app = launchFreshApp()
        let menu = app.buttons["menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        let origin = menu.frame.minX
        shot(app, "01-inicio")
        menu.tap()
        let compra = app.buttons["drawer-card-Compra"]
        XCTAssertTrue(compra.waitForExistence(timeout: 5))
        XCTAssertTrue(compra.isHittable)
        let close = app.descendants(matching: .any)["close-drawer"].firstMatch
        XCTAssertTrue(close.isHittable)
        XCTAssertGreaterThan(close.frame.minX, origin + app.windows.firstMatch.frame.width * 0.6)
        XCTAssertLessThan(compra.frame.midX, close.frame.minX)
        shot(app, "02-cajon-bajo-inicio")
        compra.tap()
        XCTAssertTrue(app.staticTexts["Leche"].waitForExistence(timeout: 5))
        app.buttons["Cerrar"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertEqual(menu.frame.minX, origin, accuracy: 2)
    }

    func testGestoDeBordeYToqueParaCerrar() {
        let app = launchFreshApp()
        let menu = app.buttons["menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.46))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.46))
        center.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(menu.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["close-drawer"].firstMatch.exists)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.46)).withOffset(CGVector(dx: 2, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: end)
        let close = app.descendants(matching: .any)["close-drawer"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["drawer-card-Hoy"].isHittable)
        shot(app, "03-cajon-gesto-borde")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.4)).tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: menu)], timeout: 6)
        XCTAssertFalse(close.exists)
    }

    func testAjustesYDatos() {
        let app = launchFreshApp()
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

    func testTiradorInferiorDerechoEncajaYPersiste() {
        let app = launchFreshApp()
        let card = app.descendants(matching: .any)["home-card-Compra"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let initial = card.frame
        card.press(forDuration: 0.7)
        let done = app.buttons["done-editing"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let handle = app.descendants(matching: .any)["resize-Compra"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(handle.frame.midX, card.frame.midX)
        XCTAssertGreaterThan(handle.frame.midY, card.frame.midY)
        shot(app, "05-tirador-y-listo")

        let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.06, thenDragTo: grip.withOffset(CGVector(dx: initial.width * 0.7, dy: 0)))
        XCTAssertGreaterThan(card.frame.width, initial.width * 1.7)
        XCTAssertEqual(card.frame.height, initial.height, accuracy: 8)
        shot(app, "06-nota-ancha")
        let wideGrip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        wideGrip.press(forDuration: 0.06, thenDragTo: wideGrip.withOffset(CGVector(dx: -initial.width * 0.75, dy: 0)))
        XCTAssertEqual(card.frame.width, initial.width, accuracy: 8)
        let squareGrip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        squareGrip.press(forDuration: 0.06, thenDragTo: squareGrip.withOffset(CGVector(dx: 0, dy: initial.height * 0.75)))
        XCTAssertGreaterThan(card.frame.height, initial.height * 1.7)
        XCTAssertEqual(card.frame.width, initial.width, accuracy: 8)
        shot(app, "07-nota-alta")
        done.tap()
        XCTAssertFalse(handle.exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(card.frame.height, initial.height * 1.7)
    }

    func testReordenarCajonCambiaInicioYDeslizarRevelaPapelera() {
        let app = launchFreshApp()
        let menu = app.buttons["menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        let ideasHome = app.descendants(matching: .any)["home-card-Ideas"].firstMatch
        let hoyHome = app.descendants(matching: .any)["home-card-Hoy"].firstMatch
        XCTAssertGreaterThan(ideasHome.frame.minY, hoyHome.frame.minY)
        menu.tap()
        let ideas = app.buttons["drawer-card-Ideas"]
        let hoy = app.buttons["drawer-card-Hoy"]
        XCTAssertTrue(ideas.waitForExistence(timeout: 5))
        XCTAssertTrue(hoy.isHittable)
        ideas.swipeLeft()
        XCTAssertTrue(app.buttons["Eliminar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["close-drawer"].firstMatch.exists)
        shot(app, "08-cajon-papelera")
        // Cancelar la acción sin borrar la nota.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let handle = app.descendants(matching: .any)["drawer-reorder-Ideas"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let destination = hoy.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.35))
        grip.press(forDuration: 0.35, thenDragTo: destination)
        XCTAssertLessThan(ideas.frame.minY, hoy.frame.minY)
        shot(app, "09-cajon-reordenado")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertLessThan(ideasHome.frame.minY, hoyHome.frame.minY)
    }

    func testCompartirWebConNotasCerradaYAbierta() {
        let app = XCUIApplication()
        app.launchEnvironment["NOTAS_UI_TEST_STORE"] = UUID().uuidString
        app.terminate()
        let first = "https://example.com/primera?a=1&b=2#ancla"
        app.open(webShareURL(first))
        let composer = app.descendants(matching: .any)["notas-composer"].firstMatch
        assertComposer(first, composer: composer)
        shot(app, "10-enlace-inicio-frio")
        // XCUIApplication.open relanza el proceso. Para probar la recepción en
        // caliente, el simulador entrega el NSUserActivity sin reabrir la app.
        let second = "https://example.net/segunda"
        app.launchEnvironment["NOTAS_UI_TEST_WEB_ACTIVITY"] = second
        app.launch()
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("Borrador")
        let callback = app.buttons["uitest-web-activity"]
        callback.tap()
        assertComposer("Borrador\n" + second, composer: composer)
        callback.tap()
        assertComposer("Borrador\n" + second, composer: composer)
        shot(app, "11-enlace-notas-abierta")
    }

    private func webShareURL(_ page: String) -> URL {
        var parts = URLComponents()
        parts.scheme = "pradaxanotas"
        parts.host = "uitest-web-share"
        parts.queryItems = [URLQueryItem(name: "url", value: page)]
        return parts.url!
    }

    private func assertComposer(_ expected: String, composer: XCUIElement) {
        let check = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND value == %@", expected), object: composer)
        wait(for: [check], timeout: 12)
    }

    func testEnterContinuaGuionYNoCambiaTextoNormal() {
        let app = launchFreshApp()
        let composer = app.descendants(matching: .any)["notas-composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("Normal\nOtra linea\n- Pan")
        assertComposer("Normal\nOtra linea\n- Pan", composer: composer)
        composer.typeText("\n")
        assertComposer("Normal\nOtra linea\n- Pan\n- ", composer: composer)
        composer.typeText("Leche")
        assertComposer("Normal\nOtra linea\n- Pan\n- Leche", composer: composer)
        composer.typeText("\n")
        assertComposer("Normal\nOtra linea\n- Pan\n- Leche\n- ", composer: composer)
        composer.typeText("\n")
        assertComposer("Normal\nOtra linea\n- Pan\n- Leche\n", composer: composer)
    }

    private func launchFreshApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NOTAS_UI_TEST_STORE"] = UUID().uuidString
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
