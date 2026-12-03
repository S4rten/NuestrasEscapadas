import XCTest
@testable import NuestrasEscapadas

/// Google Maps por defecto, el día nuevo, borrar escapadas grandes, los planes que borra
/// el otro y el sitio elegido de los planes de un día.
final class PruebasMapasYArreglos: XCTestCase {

    private func fecha(_ ano: Int, _ mes: Int, _ dia: Int, _ hora: Int = 0, _ minuto: Int = 0) -> Date {
        var c = DateComponents()
        c.year = ano; c.month = mes; c.day = dia; c.hour = hora; c.minute = minuto
        return Calendar.current.date(from: c) ?? Date()
    }

    // MARK: Google Maps por defecto

    func testGoogleMapsPorDefecto() {
        let d = UserDefaults.standard
        let antes = d.string(forKey: AppMapas.clave)
        defer { d.set(antes, forKey: AppMapas.clave) }

        d.removeObject(forKey: AppMapas.clave)
        XCTAssertEqual(AppMapas.preferida, .google)
        let ruta = urlRuta(destino: "Estación de Atocha")?.absoluteString ?? ""
        XCTAssertTrue(ruta.hasPrefix("https://www.google.com/maps/dir/?api=1&destination="), ruta)

        d.set("apple", forKey: AppMapas.clave)
        XCTAssertEqual(AppMapas.preferida, .apple)
        XCTAssertTrue(urlRuta(destino: "Estación de Atocha")?.absoluteString.hasPrefix("https://maps.apple.com/") ?? false)

        d.set("otra", forKey: AppMapas.clave)                  // algo raro: Google Maps
        XCTAssertEqual(AppMapas.preferida, .google)

        XCTAssertEqual(AppMapas.enOrden(preferida: .google), [.google, .apple])
        XCTAssertEqual(AppMapas.enOrden(preferida: .apple), [.apple, .google])
    }

    func testEnlacesDeMapas() {
        let lugar = LugarMapa(nombre: "Teatro Real, Madrid", latitud: 40.418, longitud: -3.71)
        XCTAssertEqual(lugar.url(en: .google)?.absoluteString,
                       "https://www.google.com/maps/dir/?api=1&destination=40.418000,-3.710000")
        XCTAssertEqual(lugar.url(en: .apple)?.absoluteString,
                       "https://maps.apple.com/?daddr=40.418000,-3.710000")

        XCTAssertEqual(urlMapa(consulta: "Casa Lucio", en: .google)?.absoluteString,
                       "https://www.google.com/maps/search/?api=1&query=Casa%20Lucio")
        XCTAssertEqual(urlMapa(consulta: "Casa Lucio", en: .apple)?.absoluteString,
                       "https://maps.apple.com/?q=Casa%20Lucio")
    }

    // MARK: Un día nuevo

    @MainActor
    func testUnDiaNuevoSeApunta() {
        let almacen = Almacen()
        let hoy = almacen.dia
        XCTAssertEqual(hoy, Date().inicioDelDia)
        almacen.comprobarDia(hoy.addingTimeInterval(2 * 3600))       // el mismo día: no cambia
        XCTAssertEqual(almacen.dia, hoy)
        let manana = hoy.sumando(dias: 1)
        almacen.comprobarDia(manana.addingTimeInterval(60))          // pasada la medianoche
        XCTAssertEqual(almacen.dia, manana)
    }

    // MARK: Borrar una escapada grande

    func testTandasDeComoMucho400() {
        XCTAssertTrue(Almacen.tandas([Int](), de: 400).isEmpty)
        XCTAssertEqual(Almacen.tandas([1, 2, 3, 4, 5], de: 2), [[1, 2], [3, 4], [5]])

        let todo = Array(0..<801)
        let tandas = Almacen.tandas(todo, de: 400)
        XCTAssertEqual(tandas.map(\.count), [400, 400, 1])
        XCTAssertEqual(tandas.last?.last, 800)               // lo último (la escapada) va en la última tanda
        XCTAssertEqual(tandas.flatMap { $0 }, todo)          // sin perder nada ni cambiar el orden
    }

    // MARK: Planes que borra el otro

    func testPlanesBorradosPorElOtro() {
        var a = PlanSuelto()
        a.id = "a"
        let claves = [
            "planes_calendario_a_registro",          // sigue existiendo
            "planes_calendario_b_registro",          // lo ha borrado el otro
            "planes_calendario_b",                   // la fecha en que se añadió (no cuenta dos veces)
            "planes_calendario_c",                   // de una versión antigua, sin registro
            "escapadas_calendario_d_registro",       // una escapada, no un plan
            "planes_calendario__registro",           // sin id
            "otra_cosa"
        ]
        XCTAssertEqual(Calendario.idsBorrados(claves: claves, planes: [a]), ["b"])
        XCTAssertEqual(Calendario.idsBorrados(claves: claves, planes: []), ["a", "b"])
    }

    // MARK: El sitio elegido de los planes de un día

    func testSitioElegidoSoloSiNoHaCambiadoElTexto() {
        var p = PlanSuelto()
        p.lugar = "Teatro Real"
        p.latitud = 40.418
        p.longitud = -3.71
        p.direccion = "Plaza de Isabel II, Madrid"
        p.lugarSituado = "Teatro Real"
        XCTAssertEqual(p.sitioElegido?.latitud, 40.418)
        XCTAssertEqual(p.sitioElegido?.direccion, "Plaza de Isabel II, Madrid")

        p.lugar = "Teatro de la Zarzuela"                    // cambiado desde la web: el punto ya no vale
        XCTAssertNil(p.sitioElegido)

        p.lugar = "Teatro Real"
        p.latitud = nil
        XCTAssertNil(p.sitioElegido)
    }

    func testSitioDelPlanSeGuardaYSeLee() throws {
        var p = PlanSuelto()
        p.id = "cine1"
        p.titulo = "Cine"
        p.lugar = "Cines Callao"
        p.latitud = 40.42
        p.longitud = -3.706
        p.direccion = "Plaza del Callao, 3, Madrid"
        p.lugarSituado = "Cines Callao"
        p.fecha = Date(timeIntervalSince1970: 1_800_000_000)
        p.creadoEn = Date(timeIntervalSince1970: 1_800_000_000)
        let datos = try JSONEncoder().encode(p)
        XCTAssertEqual(try JSONDecoder().decode(PlanSuelto.self, from: datos), p)

        // Un plan de antes (sin estos campos): sin sitio elegido.
        let json = #"{"id":"x","titulo":"Cine","lugar":"Cines Callao"}"#.data(using: .utf8)!
        let viejo = try JSONDecoder().decode(PlanSuelto.self, from: json)
        XCTAssertNil(viejo.latitud)
        XCTAssertEqual(viejo.direccion, "")
        XCTAssertNil(viejo.sitioElegido)
    }

    @MainActor
    func testElCalendarioLlevaLaDireccionDelSitioElegido() {
        var p = PlanSuelto()
        p.titulo = "Ópera"
        p.lugar = "Teatro Real"
        p.conHora = true
        p.fecha = fecha(2026, 12, 20, 20, 0)
        XCTAssertEqual(Calendario.evento(de: p).lugar, "Teatro Real")

        p.latitud = 40.418
        p.longitud = -3.71
        p.direccion = "Plaza de Isabel II, Madrid"
        p.lugarSituado = "Teatro Real"
        XCTAssertEqual(Calendario.evento(de: p).lugar, "Teatro Real, Plaza de Isabel II, Madrid")
    }
}
