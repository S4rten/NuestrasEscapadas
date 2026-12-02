import XCTest
@testable import NuestrasEscapadas

/// Presupuesto repartido por categorías (PresupuestoCategorias.swift › RepartoPresupuesto).
final class PruebasPresupuestoCategorias: XCTestCase {

    private func gasto(_ importe: Double, _ categoria: String) -> Gasto {
        var g = Gasto()
        g.importe = importe
        g.categoria = categoria
        return g
    }

    func testFilasSumanPorCategoria() {
        let gastos = [gasto(30, "Comida"), gasto(20, "Comida"), gasto(100, "Alojamiento")]
        let filas = RepartoPresupuesto.filas(gastos: gastos, reparto: ["Comida": 80])
        XCTAssertEqual(filas.map { $0.categoria }, [.comida, .alojamiento])
        let comida = filas[0]
        XCTAssertEqual(comida.gastado, 50, accuracy: 0.001)
        XCTAssertEqual(comida.previsto, 80, accuracy: 0.001)
        XCTAssertEqual(comida.restante, 30, accuracy: 0.001)
        XCTAssertFalse(comida.pasado)
        XCTAssertFalse(filas[1].tienePrevisto)
    }

    func testCategoriaConPresupuestoPeroSinGastosTambienSale() {
        let filas = RepartoPresupuesto.filas(gastos: [], reparto: ["Entradas": 60])
        XCTAssertEqual(filas.count, 1)
        XCTAssertEqual(filas.first?.categoria, .entradas)
        XCTAssertEqual(filas.first?.gastado ?? -1, 0, accuracy: 0.001)
    }

    func testPasarseDelPresupuesto() {
        let filas = RepartoPresupuesto.filas(gastos: [gasto(120, "Transporte")], reparto: ["Transporte": 100])
        XCTAssertTrue(filas[0].pasado)
        XCTAssertEqual(filas[0].restante, -20, accuracy: 0.001)
        XCTAssertEqual(filas[0].proporcion, 1.2, accuracy: 0.001)
    }

    func testJustoEnElLimiteNoEsPasarse() {
        let filas = RepartoPresupuesto.filas(gastos: [gasto(100, "Comida")], reparto: ["Comida": 100])
        XCTAssertFalse(filas[0].pasado)
    }

    func testCategoriasDesconocidasCuentanComoOtros() {
        // Como su icono: una categoría rara (de un dato antiguo) va a «Otros».
        let filas = RepartoPresupuesto.filas(gastos: [gasto(15, "Ocio"), gasto(5, "Otros")], reparto: [:])
        XCTAssertEqual(filas.count, 1)
        XCTAssertEqual(filas[0].categoria, .otros)
        XCTAssertEqual(filas[0].gastado, 20, accuracy: 0.001)
    }

    func testSinRepartir() {
        let reparto = ["Comida": 300.0, "Transporte": 150, "Inventada": 999, "Otros": -50]
        // Solo cuentan las categorías conocidas y las cantidades positivas.
        XCTAssertEqual(RepartoPresupuesto.repartido(reparto), 450, accuracy: 0.001)
        XCTAssertEqual(RepartoPresupuesto.sinRepartir(total: 600, reparto: reparto), 150, accuracy: 0.001)
        XCTAssertEqual(RepartoPresupuesto.sinRepartir(total: 400, reparto: reparto), -50, accuracy: 0.001)
    }

    func testLimpioQuitaLoQueNoSirve() {
        let limpio = RepartoPresupuesto.limpio(["Comida": 100.456, "Entradas": 0, "Inventada": 50, "Otros": -3])
        XCTAssertEqual(limpio.count, 1)
        XCTAssertEqual(limpio["Comida"] ?? 0, 100.46, accuracy: 0.0001)
    }

    func testLeerCantidadesDelFormulario() {
        XCTAssertEqual(RepartoPresupuesto.numero(""), 0)
        XCTAssertEqual(RepartoPresupuesto.numero("  "), 0)
        XCTAssertEqual(RepartoPresupuesto.numero("120"), 120)
        XCTAssertEqual(RepartoPresupuesto.numero("12,5"), 12.5)
        XCTAssertEqual(RepartoPresupuesto.numero("12.5"), 12.5)
        XCTAssertNil(RepartoPresupuesto.numero("doce"))
        XCTAssertNil(RepartoPresupuesto.numero("-5"))
    }

    func testEscribirCantidadesEnElFormulario() {
        XCTAssertEqual(RepartoPresupuesto.texto(0), "")
        XCTAssertEqual(RepartoPresupuesto.texto(300), "300")
        XCTAssertEqual(RepartoPresupuesto.texto(12.5), "12,50")
        // Lo que se escribe se vuelve a leer igual.
        XCTAssertEqual(RepartoPresupuesto.numero(RepartoPresupuesto.texto(87.25)), 87.25)
    }

    func testUnViajeAntiguoSinRepartoSeLeeVacio() throws {
        // Un documento de antes de existir el reparto (o creado en la web) no tiene el campo.
        let json = #"{"id":"v1","titulo":"Roma","presupuesto":900}"#
        let e = try JSONDecoder().decode(Escapada.self, from: Data(json.utf8))
        XCTAssertTrue(e.presupuestoCategorias.isEmpty)
        XCTAssertEqual(e.presupuesto, 900, accuracy: 0.001)
    }
}
