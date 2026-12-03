import XCTest
@testable import NuestrasEscapadas

/// Listas agrupadas por escapada, tope de las fotos de los retos en memoria
/// y tiempo guardado en el iPhone.
final class PruebasRendimiento: XCTestCase {

    // MARK: Listas agrupadas por escapada

    private struct Cosa: Equatable {
        let escapada: String
        let orden: Int
    }

    func testAgruparEsLoMismoQueFiltrarYOrdenar() {
        let lista = [Cosa(escapada: "a", orden: 3), Cosa(escapada: "b", orden: 1),
                     Cosa(escapada: "a", orden: 1), Cosa(escapada: "a", orden: 2),
                     Cosa(escapada: "c", orden: 9)]
        let agrupado = Almacen.agrupar(lista, por: { $0.escapada }, orden: { $0.orden < $1.orden })
        for id in ["a", "b", "c", "nada"] {
            let aMano = lista.filter { $0.escapada == id }.sorted { $0.orden < $1.orden }
            XCTAssertEqual(agrupado[id] ?? [], aMano, id)
        }
        XCTAssertEqual(agrupado["a"]?.map(\.orden), [1, 2, 3])
        XCTAssertTrue(Almacen.agrupar([Cosa](), por: { $0.escapada }, orden: { $0.orden < $1.orden }).isEmpty)
    }

    @MainActor
    func testSinDatosLasListasEstanVacias() {
        let almacen = Almacen()
        XCTAssertTrue(almacen.vuelosDe("x").isEmpty)
        XCTAssertTrue(almacen.gastosDe("x").isEmpty)
        XCTAssertTrue(almacen.retosDe("x").isEmpty)
        XCTAssertTrue(almacen.cochesDe("x").isEmpty)
        XCTAssertTrue(almacen.regalosDe("x").isEmpty)
    }

    // MARK: Fotos de los retos en memoria

    func testFotosQueSobran() {
        let tamanos = ["a": 400, "b": 300, "c": 500, "d": 200]
        // Caben todas: no se suelta nada.
        XCTAssertEqual(Almacen.fotosQueSobran(orden: ["a", "b", "c", "d"], tamanos: tamanos, tope: 1400), [])
        // Se sueltan las más antiguas hasta caber.
        XCTAssertEqual(Almacen.fotosQueSobran(orden: ["a", "b", "c", "d"], tamanos: tamanos, tope: 1000), ["a"])
        XCTAssertEqual(Almacen.fotosQueSobran(orden: ["a", "b", "c", "d"], tamanos: tamanos, tope: 600), ["a", "b"])
        // La recién puesta no se suelta nunca, aunque ella sola pase del tope.
        XCTAssertEqual(Almacen.fotosQueSobran(orden: ["a", "b", "c", "d"], tamanos: tamanos, tope: 10), ["a", "b", "c"])
        XCTAssertEqual(Almacen.fotosQueSobran(orden: ["c"], tamanos: tamanos, tope: 10), [])
        XCTAssertEqual(Almacen.fotosQueSobran(orden: [], tamanos: [:], tope: 10), [])
    }

    func testElTopeDeFotosEsRazonable() {
        // Caben de sobra las fotos de una escapada (< 1 MB cada una).
        XCTAssertGreaterThanOrEqual(Almacen.topeFotosEnMemoria, 20 * 1024 * 1024)
        XCTAssertLessThanOrEqual(Almacen.topeFotosEnMemoria, 100 * 1024 * 1024)
    }

    // MARK: El tiempo guardado en el iPhone

    func testLaPrevisionSeGuardaYSeLee() throws {
        let p = PrevisionDia(codigo: 61, maxima: 18.4, minima: 9, probabilidadLluvia: 70)
        let guardada = ServicioTiempo.Guardada(cargadaEn: Date(timeIntervalSince1970: 1_800_000_000),
                                               dias: ["2027-01-05": p])
        let datos = try JSONEncoder().encode(["40.42,-3.70": guardada])
        let leida = try JSONDecoder().decode([String: ServicioTiempo.Guardada].self, from: datos)
        XCTAssertEqual(leida["40.42,-3.70"], guardada)
        XCTAssertEqual(leida["40.42,-3.70"]?.dias["2027-01-05"]?.descripcion, "Lluvia")

        let sinDatos = PrevisionDia(codigo: 0, maxima: nil, minima: nil, probabilidadLluvia: nil)
        let otra = try JSONDecoder().decode(PrevisionDia.self, from: JSONEncoder().encode(sinDatos))
        XCTAssertEqual(otra, sinDatos)
    }

    func testSoloSeGuardaLoQueSirve() {
        let ahora = Date(timeIntervalSince1970: 1_800_000_000)
        func g(_ diasAtras: Double) -> ServicioTiempo.Guardada {
            ServicioTiempo.Guardada(cargadaEn: ahora.addingTimeInterval(-diasAtras * 24 * 3600), dias: [:])
        }
        // Lo bajado hace más de 17 días ya no tiene ningún día útil.
        let v = ServicioTiempo.vigentes(["hoy": g(0), "ayer": g(1), "viejo": g(20)], ahora: ahora)
        XCTAssertEqual(Set(v.keys), ["hoy", "ayer"])

        // Como mucho 30 sitios: los más recientes.
        var muchos: [String: ServicioTiempo.Guardada] = [:]
        for i in 0..<40 { muchos["s\(i)"] = g(Double(i) / 10) }
        let quedan = ServicioTiempo.vigentes(muchos, ahora: ahora)
        XCTAssertEqual(quedan.count, ServicioTiempo.maximoGuardados)
        XCTAssertNotNil(quedan["s0"])
        XCTAssertNil(quedan["s39"])
    }
}
