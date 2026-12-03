import XCTest
@testable import NuestrasEscapadas

/// Reparto de gastos, saldar cuentas entre los dos y copia de seguridad.
/// (Las cuentas de quién debe a quién están en PruebasResumenGastos.)
final class PruebasCuentasYCopia: XCTestCase {
    private let yo = "yo"
    private let pareja = "pareja"

    private func gasto(_ importe: Double, pagaYo: Bool, porcentaje: Double = 50) -> Gasto {
        var g = Gasto()
        g.importe = importe
        g.importeOriginal = importe
        g.pagadoPorId = pagaYo ? yo : pareja
        g.porcentajePagador = porcentaje
        return g
    }

    // MARK: Modos de reparto

    func testModosDeRepartoIdaYVuelta() {
        for modo in ModoReparto.allCases {
            guard let p = modo.porcentaje else { continue }
            XCTAssertEqual(ModoReparto.para(p), modo, modo.etiqueta)
        }
        XCTAssertEqual(ModoReparto.para(70), .personalizado)
        XCTAssertNil(ModoReparto.personalizado.porcentaje)
    }

    func testTextoCortoDelReparto() {
        XCTAssertNil(textoRepartoCorto(50))                       // a medias: no se dice nada
        XCTAssertEqual(textoRepartoCorto(100), "Solo de quien pagó")
        XCTAssertEqual(textoRepartoCorto(0), "Todo de la otra persona")
        XCTAssertEqual(textoRepartoCorto(70), "Reparto 70 / 30")
        XCTAssertEqual(textoRepartoCorto(33.4), "Reparto 33 / 67")   // siempre suma 100
    }

    func testPartesSumanElTotal() {
        for pct in stride(from: 0.0, through: 100.0, by: 5.0) {
            let g = gasto(87.35, pagaYo: true, porcentaje: pct)
            XCTAssertEqual(g.parte(de: yo) + g.parte(de: pareja), 87.35, accuracy: 0.0001, "\(pct) %")
        }
    }

    // MARK: Saldar cuentas

    func testSaldarCuandoMeDeben() {
        let p = PagoPareja.paraSaldar(saldo: 42.5, miId: yo, parejaId: pareja, escapadaId: "roma")
        XCTAssertEqual(p.deId, pareja)       // paga quien debe
        XCTAssertEqual(p.aId, yo)
        XCTAssertEqual(p.importe, 42.5, accuracy: 0.0001)
        XCTAssertEqual(p.escapadaId, "roma")
    }

    func testSaldarCuandoDebo() {
        let p = PagoPareja.paraSaldar(saldo: -18.2, miId: yo, parejaId: pareja, escapadaId: "roma")
        XCTAssertEqual(p.deId, yo)
        XCTAssertEqual(p.aId, pareja)
        XCTAssertEqual(p.importe, 18.2, accuracy: 0.0001)
    }

    func testTrasSaldarQuedaisEnPaz() {
        // Importes con céntimos sueltos: el pago va redondeado y el saldo queda por debajo
        // de un céntimo, así que el botón «Saldar cuentas» desaparece.
        let gastos = [gasto(33.335, pagaYo: true), gasto(10.01, pagaYo: false, porcentaje: 70),
                      gasto(7.77, pagaYo: true, porcentaje: 0)]
        let antes = ResumenGastos(gastos: gastos, miId: yo)
        XCTAssertGreaterThan(abs(antes.saldo), 0.01)

        let pago = PagoPareja.paraSaldar(saldo: antes.saldo, miId: yo, parejaId: pareja, escapadaId: "x")
        XCTAssertEqual(pago.importe, (pago.importe * 100).rounded() / 100)   // céntimos exactos

        let mio = ResumenGastos(gastos: gastos, miId: yo, pagos: [pago])
        let suyo = ResumenGastos(gastos: gastos, miId: pareja, pagos: [pago])
        XCTAssertLessThan(abs(mio.saldo), 0.01)
        XCTAssertLessThan(abs(suyo.saldo), 0.01)
    }

    func testLosPagosNoSumanAlGasto() {
        let gastos = [gasto(100, pagaYo: true)]
        let pago = PagoPareja.paraSaldar(saldo: 50, miId: yo, parejaId: pareja, escapadaId: "x")
        let r = ResumenGastos(gastos: gastos, miId: yo, pagos: [pago])
        XCTAssertEqual(r.total, 100, accuracy: 0.0001)
    }

    // MARK: Datos antiguos o incompletos

    func testGastoConCamposQueFaltan() throws {
        let json = #"{"id":"g1","importe":20,"pagadoPorId":"yo","unidades":0}"#.data(using: .utf8)!
        let g = try JSONDecoder().decode(Gasto.self, from: json)
        XCTAssertEqual(g.id, "g1")
        XCTAssertEqual(g.importeOriginal, 20)          // si falta, el mismo importe
        XCTAssertEqual(g.codigoDivisa, "EUR")
        XCTAssertEqual(g.tasaAEuros, 1)
        XCTAssertEqual(g.categoria, "Otros")
        XCTAssertEqual(g.porcentajePagador, 50)        // a medias
        XCTAssertEqual(g.unidades, 1)                  // nunca menos de 1
        XCTAssertFalse(g.esDeReserva)
    }

    func testPagoConCamposQueFaltan() throws {
        let json = #"{"id":"p1","importe":12.5}"#.data(using: .utf8)!
        let p = try JSONDecoder().decode(PagoPareja.self, from: json)
        XCTAssertEqual(p.id, "p1")
        XCTAssertEqual(p.importe, 12.5)
        XCTAssertEqual(p.deId, "")
        XCTAssertEqual(p.aId, "")
    }

    // MARK: Copia de seguridad

    private func copiaDePrueba() -> CopiaSeguridad {
        var c = CopiaSeguridad()
        c.codigo = "ABC123"
        c.creadaEn = Date(timeIntervalSince1970: 1_790_000_000)
        var e = Escapada()
        e.id = "roma"
        e.titulo = "Roma"
        e.destino = "Roma"
        c.escapadas = [e]
        var g = gasto(55.5, pagaYo: true, porcentaje: 70)
        g.id = "g1"
        g.escapadaId = "roma"
        g.codigoDivisa = "EUR"
        c.gastos = [g]
        c.pagos = [PagoPareja.paraSaldar(saldo: 10, miId: yo, parejaId: pareja, escapadaId: "roma")]
        var plan = PlanSuelto()
        plan.id = "teatro"
        plan.titulo = "Teatro"
        plan.fecha = Date(timeIntervalSince1970: 1_795_000_000)
        plan.conHora = true
        plan.creadoEn = Date(timeIntervalSince1970: 1_790_000_100)   // en segundos justos: se compara exacto
        c.planes = [plan]
        c.fotos = ["reto1": Data([0xFF, 0xD8, 0xFF, 0xE0])]
        return c
    }

    func testCopiaIdaYVuelta() throws {
        let original = copiaDePrueba()
        let datos = try CopiaSeguridad.codificador().encode(original)
        let leida = try CopiaSeguridad.decodificador().decode(CopiaSeguridad.self, from: datos)

        XCTAssertEqual(leida.codigo, "ABC123")
        XCTAssertEqual(leida.creadaEn, original.creadaEn)
        XCTAssertEqual(leida.escapadas.map(\.id), ["roma"])
        XCTAssertEqual(leida.escapadas.first?.titulo, "Roma")
        XCTAssertEqual(leida.gastos.first?.importe, 55.5)
        XCTAssertEqual(leida.gastos.first?.porcentajePagador, 70)
        XCTAssertEqual(leida.gastos.first?.escapadaId, "roma")
        XCTAssertEqual(leida.pagos.first?.deId, pareja)
        XCTAssertEqual(leida.planes, original.planes)
        XCTAssertEqual(leida.fotos["reto1"], Data([0xFF, 0xD8, 0xFF, 0xE0]))
        XCTAssertEqual(leida.totalElementos, original.totalElementos)
        XCTAssertEqual(leida.totalElementos, 4)      // escapada + gasto + pago + plan
    }

    func testCopiaAntiguaSinLoNuevoSeAbre() throws {
        // Una copia de antes de existir los planes, los coches, las huchas…
        let datos = try CopiaSeguridad.codificador().encode(copiaDePrueba())
        var objeto = try XCTUnwrap(try JSONSerialization.jsonObject(with: datos) as? [String: Any])
        for clave in ["planes", "coches", "regalos", "entradas", "huchas", "aportaciones", "opciones"] {
            objeto.removeValue(forKey: clave)
        }
        let antigua = try JSONSerialization.data(withJSONObject: objeto)
        let c = try CopiaSeguridad.decodificador().decode(CopiaSeguridad.self, from: antigua)
        XCTAssertNil(c.planes)
        XCTAssertEqual(c.escapadas.count, 1)
        XCTAssertEqual(c.totalElementos, 3)          // escapada + gasto + pago
    }

    func testArchivoQueNoEsUnaCopia() {
        let raro = #"{"hola":"adios"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try CopiaSeguridad.decodificador().decode(CopiaSeguridad.self, from: raro))
    }
}
