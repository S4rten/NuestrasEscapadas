import XCTest
@testable import NuestrasEscapadas

/// Las cuentas de quién debe a quién (VistaGastos / Modelos.swift › ResumenGastos).
final class PruebasResumenGastos: XCTestCase {
    private let yo = "yo"
    private let pareja = "pareja"

    private func gasto(_ importe: Double, pagaYo: Bool, porcentaje: Double = 50) -> Gasto {
        var g = Gasto()
        g.importe = importe
        g.pagadoPorId = pagaYo ? yo : pareja
        g.porcentajePagador = porcentaje
        return g
    }

    private func pago(_ importe: Double, deMi: Bool) -> PagoPareja {
        var p = PagoPareja()
        p.importe = importe
        p.deId = deMi ? yo : pareja
        p.aId = deMi ? pareja : yo
        return p
    }

    func testSinGastosTodoACero() {
        let r = ResumenGastos(gastos: [], miId: yo)
        XCTAssertEqual(r.total, 0)
        XCTAssertEqual(r.saldo, 0)
        XCTAssertEqual(r.pagadoPorPareja, 0)
    }

    func testPagoYoAMedias() {
        // Pago 100 € a medias: mi pareja me debe 50 €.
        let r = ResumenGastos(gastos: [gasto(100, pagaYo: true)], miId: yo)
        XCTAssertEqual(r.total, 100, accuracy: 0.001)
        XCTAssertEqual(r.pagadoPorMi, 100, accuracy: 0.001)
        XCTAssertEqual(r.miParte, 50, accuracy: 0.001)
        XCTAssertEqual(r.saldo, 50, accuracy: 0.001)
    }

    func testPagaMiParejaAMedias() {
        // Paga mi pareja 60 € a medias: le debo 30 € (saldo negativo).
        let r = ResumenGastos(gastos: [gasto(60, pagaYo: false)], miId: yo)
        XCTAssertEqual(r.pagadoPorPareja, 60, accuracy: 0.001)
        XCTAssertEqual(r.saldo, -30, accuracy: 0.001)
    }

    func testVariosGastosSeCompensan() {
        let gastos = [gasto(100, pagaYo: true), gasto(60, pagaYo: false)]
        let r = ResumenGastos(gastos: gastos, miId: yo)
        XCTAssertEqual(r.total, 160, accuracy: 0.001)
        XCTAssertEqual(r.miParte, 80, accuracy: 0.001)
        XCTAssertEqual(r.saldo, 20, accuracy: 0.001)
    }

    func testLasDosVistasCuadran() {
        // Lo que yo veo a favor es justo lo que mi pareja ve en contra.
        let gastos = [gasto(100, pagaYo: true), gasto(60, pagaYo: false, porcentaje: 70), gasto(12.5, pagaYo: true, porcentaje: 0)]
        let pagos = [pago(10, deMi: false)]
        let mio = ResumenGastos(gastos: gastos, miId: yo, pagos: pagos)
        let suyo = ResumenGastos(gastos: gastos, miId: pareja, pagos: pagos)
        XCTAssertEqual(mio.saldo, -suyo.saldo, accuracy: 0.001)
        XCTAssertEqual(mio.miParte + suyo.miParte, mio.total, accuracy: 0.001)
    }

    func testPorcentajesExtremos() {
        // 100 %: el gasto es solo de quien paga. 0 %: es todo del otro.
        let soloMio = ResumenGastos(gastos: [gasto(40, pagaYo: true, porcentaje: 100)], miId: yo)
        XCTAssertEqual(soloMio.saldo, 0, accuracy: 0.001)
        let todoMio = ResumenGastos(gastos: [gasto(30, pagaYo: false, porcentaje: 0)], miId: yo)
        XCTAssertEqual(todoMio.miParte, 30, accuracy: 0.001)
        XCTAssertEqual(todoMio.saldo, -30, accuracy: 0.001)
    }

    func testPorcentajeFueraDeRangoSeLimita() {
        // Un dato raro (150 %) cuenta como 100 %, nunca como parte negativa.
        let g = gasto(50, pagaYo: false, porcentaje: 150)
        XCTAssertEqual(g.parte(de: pareja), 50, accuracy: 0.001)
        XCTAssertEqual(g.parte(de: yo), 0, accuracy: 0.001)
    }

    func testSaldarConUnPagoDejaACero() {
        // Me deben 50 €; mi pareja me los paga: quedamos en paz.
        let r = ResumenGastos(gastos: [gasto(100, pagaYo: true)], miId: yo, pagos: [pago(50, deMi: false)])
        XCTAssertEqual(r.pagosRecibidos, 50, accuracy: 0.001)
        XCTAssertEqual(r.saldo, 0, accuracy: 0.001)

        // Y al revés: debo 30 € y los pago yo.
        let r2 = ResumenGastos(gastos: [gasto(60, pagaYo: false)], miId: yo, pagos: [pago(30, deMi: true)])
        XCTAssertEqual(r2.pagosHechos, 30, accuracy: 0.001)
        XCTAssertEqual(r2.saldo, 0, accuracy: 0.001)
    }
}
