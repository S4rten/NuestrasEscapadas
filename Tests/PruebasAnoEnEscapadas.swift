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
        XCTAssertEqual(r.planes, 0)
    }

    // MARK: Planes de un día (solo la cifra)

    private func plan(_ id: String, _ fecha: Date) -> PlanSuelto {
        var p = PlanSuelto()
        p.id = id
        p.titulo = "Plan \(id)"
        p.fecha = fecha
        return p
    }

    func testPlanesDelAnoSoloComoCifra() {
        let planes = [
            plan("cine", fecha(2025, 2, 14)),
            plan("teatro", fecha(2025, 11, 3)),
            plan("cena", fecha(2024, 6, 1)),                      // otro año
            plan("futuro", Date().inicioDelDia.sumando(dias: 30)), // aún no ha pasado
        ]
        let r = ResumenAno.calcular(ano: 2025, escapadas: viajes, retos: { _ in 0 },
                                    gastado: { _ in 0 }, planes: planes)
        XCTAssertEqual(r.planes, 2)
        // No cambian ni las escapadas ni los sellos.
        XCTAssertEqual(r.viajes.count, 4)
        XCTAssertEqual(r.sellos.count, 4)
    }

    func testFraseDelAnuarioParaVoiceOver() {
        let r = ResumenAno.calcular(ano: 2025, escapadas: viajes, retos: { _ in 1 }, gastado: { _ in 0 },
                                    planes: [plan("cine", fecha(2025, 2, 14))])
        let t = r.textoAccesible
        XCTAssertTrue(t.hasPrefix("Anuario de 2025: 4 escapadas, 13 días fuera, 3 países y 4 retos."), t)
        XCTAssertTrue(t.contains("Y 1 plan de un día."), t)
        XCTAssertTrue(t.contains("Sellos: "), t)
        XCTAssertTrue(t.contains("El mes más viajero: mayo."), t)
    }

    @MainActor   // son funciones de la pantalla (View)
    func testFrasesDelPasaporteParaVoiceOver() throws {
        XCTAssertEqual(PasaporteSellosView.textoResumen(sellos: 1, paises: 1, deCatalogo: 1, total: 73),
                       "1 sello de 1 país. 1 de 73 ciudades del catálogo.")
        XCTAssertEqual(PasaporteSellosView.textoResumen(sellos: 5, paises: 0, deCatalogo: 2, total: 73),
                       "5 sellos. 2 de 73 ciudades del catálogo.")

        let madrid = Pasaporte.sellos(viajes).first { $0.id == "ciudad-madrid" }
        let texto = PasaporteSellosView.textoSello(try XCTUnwrap(madrid))
        XCTAssertTrue(texto.contains("Conseguido 2 veces"), texto)   // 2024 y 2025
        XCTAssertTrue(texto.contains("Viaje a 2024"), texto)
    }

    // MARK: Aviso del 31 de diciembre

    func testAvisoDelAnuario() {
        let hoy = fecha(2025, 6, 1)
        let aviso = Avisos.avisoAnuario(escapadas: viajes, hoy: hoy)
        XCTAssertEqual(aviso?.id, "anuario-2025")
        XCTAssertEqual(aviso?.titulo, "📖 Ya está vuestro 2025 en escapadas")
        XCTAssertEqual(aviso?.abrir, "anuario")
        XCTAssertTrue(aviso?.cuerpo.hasPrefix("4 escapadas") ?? false, aviso?.cuerpo ?? "")
        var c = DateComponents()
        c.year = 2025; c.month = 12; c.day = 31; c.hour = 19
        XCTAssertEqual(aviso?.fecha, Calendar.current.date(from: c))
    }

    func testSinEscapadasEseAnoNoHayAviso() {
        XCTAssertNil(Avisos.avisoAnuario(escapadas: viajes, hoy: fecha(2023, 3, 1)))
        XCTAssertNil(Avisos.avisoAnuario(escapadas: [], hoy: fecha(2025, 3, 1)))
    }
}
