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

    func testVistaPreviaDeSeisElementosRespetaHuecoDeRejilla() {
        let app = freshApp()
        app.launchEnvironment["NOTAS_UI_TEST_CARD_PREVIEW"] = "1"
        app.launch()
        let top = app.descendants(matching: .any)["home-card-Casa de prueba"].firstMatch
        let list = app.descendants(matching: .any)["home-card-Lista de prueba"].firstMatch
        let note = app.descendants(matching: .any)["home-card-Nota de prueba"].firstMatch
        let below = app.descendants(matching: .any)["home-card-Tarjeta siguiente"].firstMatch
        XCTAssertTrue(top.waitForExistence(timeout: 10))
        XCTAssertTrue(list.exists && note.exists && below.exists)
        let first = list.staticTexts["Entrada de prueba 1"].firstMatch
        let sixth = list.staticTexts["Entrada de prueba 6"].firstMatch

        func assertGridGap() {
            XCTAssertGreaterThan(list.frame.minY - top.frame.maxY, 6)
            XCTAssertGreaterThan(note.frame.minX - list.frame.maxX, 6)
            XCTAssertGreaterThan(below.frame.minY - list.frame.maxY, 6)
            XCTAssertEqual(top.frame.height, list.frame.height, accuracy: 4)
            XCTAssertTrue(first.exists)
            XCTAssertTrue(list.frame.contains(first.frame))
            XCTAssertFalse(sixth.exists, "La miniatura cuadrada no puede dibujar la sexta fila fuera de su sitio")
        }

        shot(app, "25-rejilla-lista-de-seis")
        assertGridGap()
        XCTAssertTrue(list.staticTexts["6"].exists, "El contador conserva todos los elementos")
        list.press(forDuration: 0.7)
        let done = app.buttons["done-editing"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["resize-Lista de prueba"].firstMatch.exists)
        shot(app, "26-rejilla-lista-de-seis-edicion")
        assertGridGap()
        done.tap()
        list.tap()
        XCTAssertTrue(app.staticTexts["Entrada de prueba 6"].waitForExistence(timeout: 5))
        shot(app, "27-lista-completa")
    }

    func testArrastrarElementosConTiradorYPersistirOrden() {
        let app = freshApp()
        app.launchEnvironment["NOTAS_UI_TEST_REORDER"] = "1"
        app.launch()
        func open(_ name: String) {
            let menu = app.buttons["menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 10))
            menu.tap()
            let button = app.buttons["drawer-card-\(name)"]
            XCTAssertTrue(button.waitForExistence(timeout: 6))
            button.tap()
        }
        func grip(_ name: String) -> XCUIElement {
            app.descendants(matching: .any)["list-reorder-\(name)"].firstMatch
        }
        func assertOrder(_ names: [String]) {
            let rows = names.map { grip($0) }
            for row in rows { XCTAssertTrue(row.waitForExistence(timeout: 5)) }
            for (above, below) in zip(rows, rows.dropFirst()) {
                XCTAssertLessThan(above.frame.midY, below.frame.midY)
            }
        }
        let starting = ["Naranjas", "Aguacates", "Manzanas", "Arándanos"]
        open("Lista para ordenar")
        assertOrder(starting)
        shot(app, "28-tiradores-en-lista")
        let top = grip("Naranjas").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let bottom = grip("Arándanos").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        top.press(forDuration: 0.2, thenDragTo: bottom, withVelocity: .slow, thenHoldForDuration: 0.8)
        assertOrder(["Aguacates", "Manzanas", "Arándanos", "Naranjas"])
        XCTAssertGreaterThan(app.staticTexts["Para hacer zumo"].frame.midY, grip("Naranjas").frame.midY)
        shot(app, "29-reordenado-hacia-abajo")
        let up = grip("Arándanos").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let first = grip("Aguacates").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))
        up.press(forDuration: 0.15, thenDragTo: first, withVelocity: .default, thenHoldForDuration: 0.15)
        let final = ["Arándanos", "Aguacates", "Manzanas", "Naranjas"]
        assertOrder(final)
        app.terminate()
        app.launch()
        open("Lista para ordenar")
        assertOrder(final)
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Hecho")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Ya comprado"].waitForExistence(timeout: 5))
        let detail = app.scrollViews.containing(.textField, identifier: "note-title").firstMatch
        let listText = detail.staticTexts["Aguacates"]
        listText.tap()
        XCTAssertTrue(app.buttons["Eliminar"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Cerrar"].firstMatch.tap()
        open("Ideas")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "list-reorder-")).firstMatch.exists)
    }

    func testArrastrarHastaBordeDesplazaLaLista() {
        let app = freshApp()
        app.launchEnvironment["NOTAS_UI_TEST_REORDER"] = "edge"
        app.launch()
        app.buttons["menu"].tap()
        let button = app.buttons["drawer-card-Lista larga"]
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        button.tap()
        let handle = app.descendants(matching: .any)["list-reorder-Fila de prueba 1"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 6))
        let startY = app.staticTexts["Fila de prueba 9"].frame.midY
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.963))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 2.4)
        XCTAssertLessThan(app.staticTexts["Fila de prueba 9"].frame.midY, startY - 40)
        XCTAssertGreaterThan(handle.frame.midY, app.staticTexts["Fila de prueba 16"].frame.midY)
        shot(app, "30-autodesplazamiento-del-tirador")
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

    func testCerrarCajonDeslizandoConCabeceraLora() {
        let app = launchFreshApp()
        let menu = app.buttons["menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        XCTAssertTrue(app.staticTexts["drawer-title"].waitForExistence(timeout: 5))
        shot(app, "12-cabecera-notas-lora")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.44))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.41, dy: 0.44))
        start.press(forDuration: 0.06, thenDragTo: end)
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: menu)], timeout: 5)
        XCTAssertFalse(app.descendants(matching: .any)["close-drawer"].firstMatch.exists)
    }

    func testTecladoNoBloqueaScrollYConservaBorrador() {
        let app = freshApp()
        app.launchEnvironment["NOTAS_UI_TEST_LONG_HOME"] = "1"
        app.launch()
        let composer = app.descendants(matching: .any)["notas-composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        shot(app, "13-indicativo-sin-foco")
        composer.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        shot(app, "14-indicativo-con-foco")
        composer.typeText("Que quieres anotar")
        assertComposer("Que quieres anotar", composer: composer)
        shot(app, "15-primera-linea-escrita")
        let card = app.descendants(matching: .any)["home-card-Compra"].firstMatch
        let initialY = card.frame.minY
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.44, dy: 0.42))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.44, dy: 0.20))
        start.press(forDuration: 0.04, thenDragTo: end)
        XCTAssertLessThan(card.frame.minY, initialY - 25)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertTrue(composer.exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.112)).tap()
        XCTAssertFalse(app.buttons["Cerrar"].exists)
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)], timeout: 6)
        assertComposer("Que quieres anotar", composer: composer)
        composer.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        assertComposer("Que quieres anotar", composer: composer)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        shot(app, "16-vuelta-app-con-borrador")
    }

    func testTemaDeAjustesCambiaSinCerrarHoja() {
        let app = launchFreshApp()
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let light = app.buttons["Modo claro"]
        XCTAssertTrue(light.waitForExistence(timeout: 5))
        shot(app, "17-ajustes-claro")
        light.tap()
        let dark = app.buttons["Modo oscuro"]
        XCTAssertTrue(dark.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Ajustes"].exists)
        shot(app, "18-ajustes-oscuro")
        dark.tap()
        XCTAssertTrue(light.waitForExistence(timeout: 5))
    }

    func testDescartarNotaVaciaConservarTituloYEditarIcono() {
        let app = launchFreshApp()
        let add = app.buttons["add-note"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let close = app.buttons["Cerrar"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: add)], timeout: 5)
        XCTAssertFalse(app.descendants(matching: .any)["home-card-Nueva"].firstMatch.exists)
        add.tap()
        let title = app.textFields["note-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Prueba")
        close.tap()
        let card = app.descendants(matching: .any)["home-card-Prueba"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        let edit = app.buttons["edit-note"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let icons = app.buttons["note-icon-toggle"]
        XCTAssertTrue(icons.waitForExistence(timeout: 5))
        let cart = app.buttons["note-icon-cart.fill"]
        XCTAssertFalse(cart.exists)
        shot(app, "19-icono-plegado")
        icons.tap()
        XCTAssertTrue(cart.waitForExistence(timeout: 5))
        shot(app, "20-iconos-desplegados")
        cart.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: cart)], timeout: 5)
        app.buttons["Listo"].tap()
        close.tap()
        let ideas = app.descendants(matching: .any)["home-card-Ideas"].firstMatch
        XCTAssertTrue(ideas.waitForExistence(timeout: 5))
        ideas.tap()
        XCTAssertTrue(app.descendants(matching: .any)["note-block-editor"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Texto"].exists)
        shot(app, "21-nota-sin-boton-texto")
    }

    func testOrdenesDirectasEnAnotarRequierenConfirmacion() {
        let app = launchFreshApp()
        let composer = app.descendants(matching: .any)["notas-composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        let send = app.buttons["notas-send"]
        let source = app.descendants(matching: .any)["home-card-Compra"].firstMatch
        let destination = app.descendants(matching: .any)["home-card-Ideas"].firstMatch
        composer.tap()
        composer.typeText("Fusiona Compra en Ideas")
        send.tap()
        let merge = app.buttons["Fusionar notas"]
        XCTAssertTrue(merge.waitForExistence(timeout: 5))
        XCTAssertTrue(source.exists)
        shot(app, "22-confirmar-fusion")
        merge.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: source)], timeout: 5)
        let undo = app.buttons["banner-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        shot(app, "23-banner-con-deshacer")
        destination.tap()
        XCTAssertTrue(app.staticTexts["Leche"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["note-block-editor"].firstMatch.exists)
        app.buttons["Cerrar"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        composer.tap()
        composer.typeText("Borra Ideas")
        send.tap()
        let delete = app.buttons["Borrar nota"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        let cancel = app.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Cancelar", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(destination.exists)
        send.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: destination)], timeout: 5)
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
    }

    func testContenidoCompartidoYRespuestaIAJamásBorranNotas() {
        let app = freshApp()
        app.launchEnvironment["NOTAS_UI_TEST_AI"] = "untrusted-operations"
        app.launch()
        let shared = app.buttons["uitest-shared-command"]
        XCTAssertTrue(shared.waitForExistence(timeout: 10))
        shared.tap()
        let composer = app.descendants(matching: .any)["notas-composer"].firstMatch
        assertComposer("Borra Ideas", composer: composer)
        app.buttons["notas-send"].tap()
        let thinking = app.staticTexts["Pensando…"]
        XCTAssertTrue(thinking.waitForExistence(timeout: 5))
        shot(app, "24-pensando-luz-en-movimiento")
        XCTAssertTrue(app.staticTexts["Respuesta de prueba sin cambios"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["Borrar nota"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["home-card-Ideas"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["home-card-Hoy"].firstMatch.exists)
    }

    private func freshApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NOTAS_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["NOTAS_UI_TEST_APPEARANCE"] = "light"
        return app
    }

    private func launchFreshApp() -> XCUIApplication {
        let app = freshApp()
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
