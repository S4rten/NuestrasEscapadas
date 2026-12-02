import XCTest
@testable import NuestrasEscapadas

/// Pasaporte de sellos y aviso de «¡Sello conseguido!».
final class PruebasPasaporte: XCTestCase {

    /// Escapada que acabó hace `haceDias` días (negativo = aún no ha pasado).
    private func viaje(_ id: String, _ destino: String, pais: String = "", haceDias: Int) -> Escapada {
        var e = Escapada()
        e.id = id
        e.titulo = "Viaje \(id)"
        e.destino = destino
        e.paisCodigo = pais
        e.fechaFin = Date().inicioDelDia.sumando(dias: -haceDias)
        e.fechaInicio = e.fechaFin.sumando(dias: -2)
        return e
    }

    func testSellosEnOrdenYSinRepetir() {
        let viajes = [
            viaje("c", "Roma", pais: "IT", haceDias: 10),
            viaje("a", "Madrid", pais: "ES", haceDias: 400),
            viaje("b", "Roma, Italia", pais: "IT", haceDias: 200),
            viaje("d", "Cuenca", pais: "ES", haceDias: 5),
            viaje("e", "Tokio", pais: "JP", haceDias: -30),     // aún no
        ]
        let sellos = Pasaporte.sellos(viajes)
        XCTAssertEqual(sellos.map(\.id), ["ciudad-madrid", "ciudad-roma", "pais-ES"])
        XCTAssertEqual(sellos[1].veces, 2)
        XCTAssertEqual(sellos[1].escapadas.map(\.id), ["b", "c"])
        XCTAssertEqual(Pasaporte.ciudadesDelCatalogo(sellos), 2)
    }

    func testLasQueFaltan() {
        let sellos = Pasaporte.sellos([viaje("a", "Madrid", pais: "ES", haceDias: 30)])
        let faltan = Pasaporte.faltan(sellos)
        XCTAssertEqual(faltan.count, CatalogoSellos.ciudades.count - 1)
        XCTAssertFalse(faltan.contains { $0.nombre == "Madrid" })
    }

    func testPrimeraVezSoloLosRecientes() {
        let viajes = [
            viaje("viejo", "Madrid", haceDias: 300),
            viaje("nuevo", "Roma", haceDias: 3),
            viaje("futuro", "París", haceDias: -10),
        ]
        let vistos = RegistroSellos.vistosIniciales(viajes)
        XCTAssertEqual(vistos, ["viejo"])
        XCTAssertEqual(RegistroSellos.pendientes(viajes, vistos: vistos).map(\.id), ["nuevo"])
    }

    func testPendientesEnOrdenYSinLosVistos() {
        let viajes = [
            viaje("b", "Roma", haceDias: 2),
            viaje("a", "Madrid", haceDias: 20),
            viaje("c", "Lisboa", haceDias: 1),
            viaje("muyViejo", "Oslo", haceDias: 200),
        ]
        let pendientes = RegistroSellos.pendientes(viajes, vistos: ["c"])
        XCTAssertEqual(pendientes.map(\.id), ["a", "b"])
    }

    func testSelloDeMuestraSinFecha() {
        guard let roma = CatalogoSellos.ciudades.first(where: { $0.nombre == "Roma" }) else {
            return XCTFail("Roma no está en el catálogo")
        }
        let s = CatalogoSellos.selloDeMuestra(roma)
        XCTAssertEqual(s.clave, "ciudad-roma")
        XCTAssertEqual(s.fecha, "··.··.····")
        XCTAssertNotNil(s.dibujo)
    }
}
