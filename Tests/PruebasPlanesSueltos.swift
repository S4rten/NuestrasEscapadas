import XCTest
@testable import NuestrasEscapadas

/// Planes de un día (teatro, cine…).
final class PruebasPlanesSueltos: XCTestCase {

    private func fecha(_ ano: Int, _ mes: Int, _ dia: Int, _ hora: Int = 0, _ minuto: Int = 0) -> Date {
        var c = DateComponents()
        c.year = ano; c.month = mes; c.day = dia; c.hour = hora; c.minute = minuto
        return Calendar.current.date(from: c) ?? Date()
    }

    func testUnirDiaYHora() {
        let unida = PlanSuelto.unir(dia: fecha(2026, 12, 14, 9, 15), hora: fecha(2000, 1, 1, 20, 30))
        XCTAssertEqual(unida, fecha(2026, 12, 14, 20, 30))
        XCTAssertEqual(PlanSuelto.unir(dia: fecha(2026, 12, 14, 9, 15), hora: nil), fecha(2026, 12, 14))
    }

    func testCuentaAtrasYPasado() {
        var p = PlanSuelto()
        p.fecha = Date()
        XCTAssertEqual(p.cuentaAtras, "Hoy")
        XCTAssertFalse(p.yaPasado)

        p.fecha = Date().inicioDelDia.sumando(dias: 1)
        XCTAssertEqual(p.cuentaAtras, "Mañana")

        p.fecha = Date().inicioDelDia.sumando(dias: 5)
        XCTAssertEqual(p.cuentaAtras, "En 5 días")

        p.fecha = Date().inicioDelDia.sumando(dias: -1)
        XCTAssertNil(p.cuentaAtras)
        XCTAssertTrue(p.yaPasado)
    }

    func testTextoCuandoEnEspanol() {
        var p = PlanSuelto()
        p.fecha = fecha(2026, 12, 12, 20, 30)   // sábado
        p.conHora = true
        let texto = p.textoCuando
        XCTAssertTrue(texto.contains("12"), texto)
        XCTAssertTrue(texto.contains("20:30"), texto)
        XCTAssertTrue(texto.lowercased().contains("dic"), texto)
        p.conHora = false
        XCTAssertFalse(p.textoCuando.contains("20:30"))
    }

    func testSeLeeAunqueFaltenCampos() throws {
        let json = #"{"id":"x1","titulo":"Cine"}"#.data(using: .utf8)!
        let p = try JSONDecoder().decode(PlanSuelto.self, from: json)
        XCTAssertEqual(p.id, "x1")
        XCTAssertEqual(p.titulo, "Cine")
        XCTAssertEqual(p.emoji, "🎭")
        XCTAssertFalse(p.conHora)
        XCTAssertEqual(p.lugar, "")
    }
}
