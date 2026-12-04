import XCTest
@testable import NuestrasEscapadas

/// Admin del espacio: quién lo es en los espacios de antes y qué se borra al borrar el espacio.
@MainActor
final class PruebasAdminEspacio: XCTestCase {

    private func acceso(_ id: String, hace dias: Double) -> Acceso {
        var a = Acceso()
        a.id = id
        a.creadoEn = Date(timeIntervalSince1970: 1_700_000_000 - dias * 86_400)
        return a
    }

    func testElMasAntiguoEsElQueLlevaMasTiempo() {
        let lista = [acceso("b", hace: 3), acceso("a", hace: 10), acceso("c", hace: 1)]
        XCTAssertEqual(Almacen.iPhoneMasAntiguo(lista), "a")
        XCTAssertNil(Almacen.iPhoneMasAntiguo([]))
    }

    func testEmpateEnLaFechaDecideElUID() {
        // Todos los iPhones tienen que elegir el mismo.
        let lista = [acceso("z", hace: 5), acceso("m", hace: 5)]
        XCTAssertEqual(Almacen.iPhoneMasAntiguo(lista), "m")
        XCTAssertEqual(Almacen.iPhoneMasAntiguo(Array(lista.reversed())), "m")
    }

    func testFaltaAdmin() {
        let lista = [acceso("a", hace: 2), acceso("b", hace: 1)]
        XCTAssertTrue(Almacen.faltaAdmin(admin: "", accesos: lista))
        XCTAssertFalse(Almacen.faltaAdmin(admin: "a", accesos: lista))
        // Su iPhone ya no está dentro (reinstaló la app o se le quitó el acceso).
        XCTAssertTrue(Almacen.faltaAdmin(admin: "viejo", accesos: lista))
    }

    func testAlBorrarElEspacioNoSeOlvidaNingunaColeccion() {
        let nombres = Almacen.coleccionesDelEspacio
        for c in Coleccion.allCases where c != .accesos {
            XCTAssertTrue(nombres.contains(c.rawValue), "Falta \(c.rawValue)")
        }
        XCTAssertTrue(nombres.contains("miembros"))
        XCTAssertTrue(nombres.contains("solicitudes"))
        // Los accesos van aparte, al final (si no, el admin no podría seguir borrando).
        XCTAssertFalse(nombres.contains(Coleccion.accesos.rawValue))
        XCTAssertEqual(Set(nombres).count, nombres.count)
    }
}
