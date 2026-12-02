import XCTest
@testable import NuestrasEscapadas

/// Vuestro año en escapadas: los números del anuario.
final class PruebasAnoEnEscapadas: XCTestCase {

    private func fecha(_ ano: Int, _ mes: Int, _ dia: Int) -> Date {
        var c = DateComponents()
        c.year = ano; c.month = mes; c.day = dia; c.hour = 12
        return Calendar.current.date(from: c) ?? Date()
    }

    private func viaje(_ id: String, _ destino: String, pais: String,
                       desde: Date, hasta: Date, nota: Int = 0) -> Escapada {
        var e = Escapada()
        e.id = id
        e.titulo = "Viaje \(id)"
        e.destino = destino
        e.paisCodigo = pais
        e.fechaInicio = desde
        e.fechaFin = hasta
        e.valoracion.experienciaCiudad = nota
        return e
    }

    private var viajes: [Escapada] {
        [
            viaje("a", "Madrid", pais: "ES", desde: fecha(2024, 4, 1), hasta: fecha(2024, 4, 3)),
            viaje("b", "Madrid", pais: "ES", desde: fecha(2025, 5, 10), hasta: fecha(2025, 5, 12), nota: 4),
            viaje("c", "Roma", pais: "IT", desde: fecha(2025, 5, 20), hasta: fecha(2025, 5, 24), nota: 5),
            viaje("d", "Cuenca", pais: "ES", desde: fecha(2025, 8, 1), hasta: fecha(2025, 8, 2), nota: 5),
            // Nochevieja: 30 y 31 cuentan en 2025, el 1 de enero no.
            viaje("e", "Oporto", pais: "PT", desde: fecha(2025, 12, 30), hasta: fecha(2026, 1, 1)),
        ]
    }

    func testAnosDelMasRecienteAlMasAntiguo() {
        XCTAssertEqual(ResumenAno.anos(viajes), [2025, 2024])
    }

    func testNumerosDelAno() {
        let r = ResumenAno.calcular(ano: 2025, escapadas: viajes,
                                    retos: { $0 == "c" ? 3 : 1 },
                                    gastado: { _ in 100 })
        XCTAssertEqual(r.viajes.map(\.id), ["b", "c", "d", "e"])
        XCTAssertEqual(r.dias, 3 + 5 + 2 + 3)
        XCTAssertEqual(r.paises, 3)
        XCTAssertEqual(r.retos, 1 + 3 + 1 + 1)
        XCTAssertEqual(r.gastado, 400)
        // Roma y Cuenca empatan a 5: gana la primera del año.
        XCTAssertEqual(r.mejor?.id, "c")
        XCTAssertEqual(r.mesFavorito, "mayo")
        XCTAssertEqual(r.sellos.map(\.clave), ["ciudad-madrid", "ciudad-roma", "pais-ES", "ciudad-oporto"])
        // Madrid ya se consiguió en 2024: son nuevos Roma, España y Oporto.
        XCTAssertEqual(r.sellosNuevos, 3)
    }

    func testAnoSinViajes() {
        let r = ResumenAno.calcular(ano: 2023, escapadas: viajes, retos: { _ in 0 }, gastado: { _ in 0 })
        XCTAssertTrue(r.viajes.isEmpty)
        XCTAssertNil(r.mejor)
        XCTAssertNil(r.mesFavorito)
        XCTAssertEqual(r.sellosNuevos, 0)
    }
}
