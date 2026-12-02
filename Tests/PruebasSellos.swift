import XCTest
@testable import NuestrasEscapadas

/// Sellos de viaje: qué sello le toca a cada destino y que todos los dibujos estén bien escritos.
final class PruebasSellos: XCTestCase {

    private func escapada(_ destino: String, pais: String = "", id: String = "prueba") -> Escapada {
        var e = Escapada()
        e.id = id
        e.destino = destino
        e.paisCodigo = pais
        var c = DateComponents()
        c.year = 2025; c.month = 3; c.day = 12
        e.fechaInicio = Calendar.current.date(from: c) ?? Date()
        e.fechaFin = e.fechaInicio
        return e
    }

    func testTodosLosDibujosSeLeenBien() {
        for c in CatalogoSellos.detalladas {
            guard let d = c.dibujo else { return XCTFail("\(c.nombre) no tiene dibujo") }
            let trazos = TrazoSVG.camino(d.trazos)
            XCTAssertNotNil(trazos, "Trazos mal escritos en \(c.nombre)")
            XCTAssertFalse(trazos?.isEmpty ?? true, "Trazos vacíos en \(c.nombre)")
            XCTAssertNotNil(TrazoSVG.camino(d.finos), "Finos mal escritos en \(c.nombre)")
        }
    }

    func testLasSencillasTienenIcono() {
        for c in CatalogoSellos.sencillas {
            XCTAssertNil(c.dibujo)
            XCTAssertFalse(c.simbolo?.isEmpty ?? true, "\(c.nombre) sin icono")
        }
    }

    func testNoHayNombresRepetidos() {
        var vistos: [String: String] = [:]
        for c in CatalogoSellos.ciudades {
            for n in [c.nombre] + c.alias {
                // El mismo nombre con y sin tilde en una ciudad vale; en dos ciudades distintas, no.
                let k = CatalogoSellos.normalizar(n)
                if let otra = vistos[k], otra != c.nombre {
                    XCTFail("«\(n)» está en \(c.nombre) y en \(otra)")
                }
                vistos[k] = c.nombre
            }
        }
    }

    func testTrazosMalEscritos() {
        XCTAssertNil(TrazoSVG.camino("M10 10 L20"))
        XCTAssertNil(TrazoSVG.camino("10 10"))
        XCTAssertNil(TrazoSVG.camino("M0 0 Z 4"))
        XCTAssertNil(TrazoSVG.camino("M0 0 A 5 5 0 0 1 10 10"))
        XCTAssertNotNil(TrazoSVG.camino("M0 0 q5 -4 10 0 t10 0 h4 v-2 z"))
        XCTAssertEqual(TrazoSVG.camino("M0 0 L10 20")?.boundingRect, CGRect(x: 0, y: 0, width: 10, height: 20))
    }

    func testCiudadDetallada() {
        let s = CatalogoSellos.sello(para: escapada("Roma, Italia", pais: "IT"))
        XCTAssertEqual(s?.titulo, "Roma")
        XCTAssertNotNil(s?.dibujo)
        XCTAssertEqual(s?.fecha, "12.03.2025")
        XCTAssertEqual(s?.clave, "ciudad-roma")
        XCTAssertFalse(s?.esDePais ?? true)
    }

    func testAliasSinTildesNiMayusculas() {
        XCTAssertEqual(CatalogoSellos.sello(para: escapada("new york"))?.titulo, "Nueva York")
        XCTAssertEqual(CatalogoSellos.sello(para: escapada("PARIS"))?.titulo, "París")
        XCTAssertEqual(CatalogoSellos.sello(para: escapada("Kyoto, Japón", pais: "jp"))?.titulo, "Kioto")
    }

    func testCiudadSencilla() {
        let s = CatalogoSellos.sello(para: escapada("Porto", pais: "PT"))
        XCTAssertEqual(s?.titulo, "Oporto")
        XCTAssertNil(s?.dibujo)
        XCTAssertEqual(s?.simbolo, "wineglass")
    }

    func testOtroPaisConElMismoNombreUsaElGenerico() {
        // Mérida (Yucatán) no es la Mérida del catálogo.
        let s = CatalogoSellos.sello(para: escapada("Mérida", pais: "MX"))
        XCTAssertEqual(s?.clave, "pais-MX")
        XCTAssertEqual(s?.subtitulo, "Mérida")
        XCTAssertEqual(s?.fecha, "2025")
        XCTAssertEqual(s?.forma, .perforado)
    }

    func testGenericoDePais() {
        let s = CatalogoSellos.sello(para: escapada("Cuenca, España", pais: "ES"))
        XCTAssertEqual(s?.titulo, "España")
        XCTAssertEqual(s?.subtitulo, "Cuenca")
        XCTAssertEqual(s?.simbolo, "sun.max")
        XCTAssertTrue(s?.esDePais ?? false)
    }

    func testSinPaisNiCiudadConocida() {
        let s = CatalogoSellos.sello(para: escapada("Albarracín"))
        XCTAssertEqual(s?.titulo, "Albarracín")
        XCTAssertEqual(s?.clave, "lugar-albarracin")
        XCTAssertNil(CatalogoSellos.sello(para: escapada("")))
    }

    func testMismoViajeMismoSello() {
        let a = CatalogoSellos.sello(para: escapada("Madrid", id: "abc"))
        let b = CatalogoSellos.sello(para: escapada("Madrid", id: "abc"))
        XCTAssertEqual(a, b)
        let giro = a?.giro ?? 99
        XCTAssertTrue((-6...6).contains(giro))
    }
}
