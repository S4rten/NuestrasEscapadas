import XCTest
@testable import NuestrasEscapadas

/// Avisos repartidos entre espacios (Avisos.swift), fallos al guardar (FallosNube.swift),
/// cierres de la app (RegistroCierres.swift) y guardar solo lo cambiado (Almacen.guardar).
@MainActor
final class PruebasNubeYAvisos: XCTestCase {

    // MARK: Avisos: el tope de iOS (64) repartido entre espacios

    func testEspacioDeCadaAviso() {
        XCTAssertEqual(Avisos.espacioDelAviso("escapadas.@K7QM-X2PD-9TRW.vuelo-1"), "K7QM-X2PD-9TRW")
        XCTAssertNil(Avisos.espacioDelAviso("escapadas.vuelo-1"))          // de antes, sin espacio
        XCTAssertNil(Avisos.espacioDelAviso("escapadas.@.vuelo-1"))
        XCTAssertNil(Avisos.espacioDelAviso("otra.cosa"))
    }

    func testCupoDeAvisosDeEsteEspacio() {
        XCTAssertEqual(Avisos.cupo(maximo: 60, otros: 0, espacios: 1), 60)     // solo este: todo
        XCTAssertEqual(Avisos.cupo(maximo: 60, otros: 10, espacios: 2), 50)    // lo que queda libre
        XCTAssertEqual(Avisos.cupo(maximo: 60, otros: 55, espacios: 2), 30)    // como poco, su parte
        XCTAssertEqual(Avisos.cupo(maximo: 60, otros: 60, espacios: 3), 20)
    }

    func testSeQuitanLosMasLejanosDeQuienSePasaDeSuParte() {
        let ahora = Date()
        func aviso(_ espacio: String, _ n: Int) -> Avisos.AvisoPendiente {
            Avisos.AvisoPendiente(id: "escapadas.@\(espacio).a\(n)", espacio: espacio,
                                  fecha: ahora.addingTimeInterval(Double(n) * 3600))
        }
        // Otro espacio con 50 avisos y este quiere 30 (su parte de 60 entre 2): sobran los 20 más lejanos.
        let otros = (1...50).map { aviso("BBBB", $0) }
        let sobran = Avisos.otrosQueSobran(otros, propios: 30, maximo: 60)
        XCTAssertEqual(Set(sobran), Set((31...50).map { "escapadas.@BBBB.a\($0)" }))
        // Si cabe todo, no se quita nada.
        XCTAssertTrue(Avisos.otrosQueSobran(Array(otros.prefix(20)), propios: 30, maximo: 60).isEmpty)
    }

    // MARK: Fallos al guardar, en claro

    func testMensajesDeLosFallosDeLaNube() {
        let d = "FIRFirestoreErrorDomain"
        XCTAssertTrue(FalloNube.mensaje(dominio: d, codigo: 7, descripcion: "x").contains("no lo ha permitido"))
        XCTAssertTrue(FalloNube.mensaje(dominio: d, codigo: 5, descripcion: "x").contains("ya no existe"))
        XCTAssertTrue(FalloNube.mensaje(dominio: d, codigo: 8, descripcion: "x").contains("límite gratuito"))
        XCTAssertTrue(FalloNube.mensaje(dominio: d, codigo: 14, descripcion: "x").contains("no contesta"))
        XCTAssertEqual(FalloNube.mensaje(dominio: d, codigo: 99, descripcion: "raro"), "raro")
        XCTAssertEqual(FalloNube.mensaje(dominio: NSURLErrorDomain, codigo: 7, descripcion: "otro"), "otro")
        let f = FalloNube(accion: "guardar", error: NSError(domain: d, code: 5, userInfo: nil))
        XCTAssertTrue(f.texto.hasPrefix("No se pudo guardar: ya no existe"), f.texto)
    }

    // MARK: Cierres de la app, en claro

    func testSenalesDeCierreEnClaro() {
        XCTAssertTrue(RegistroCierres.textoSenal(11).contains("SIGSEGV"))
        XCTAssertTrue(RegistroCierres.textoSenal(10).contains("SIGBUS"))
        XCTAssertTrue(RegistroCierres.textoSenal(9).contains("SIGKILL"))
        XCTAssertTrue(RegistroCierres.textoSenal(5).contains("SIGTRAP"))
        XCTAssertEqual(RegistroCierres.textoSenal(nil), "Sin señal")
        XCTAssertEqual(RegistroCierres.textoSenal(42), "Señal 42")
    }

    // MARK: Guardar solo lo cambiado (los casos de texto, en el contrato con la web)

    func testCamposCambiadosConFechas() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let igual = Almacen.camposCambiados(antes: ["hora": t], despues: ["hora": Date(timeIntervalSince1970: 1_800_000_000)])
        XCTAssertTrue(igual.poner.isEmpty && igual.quitar.isEmpty)
        let cambiada = Almacen.camposCambiados(antes: ["hora": t, "dia": 2], despues: ["hora": t.addingTimeInterval(60), "dia": 2])
        XCTAssertEqual(Array(cambiada.poner.keys), ["hora"])
        XCTAssertEqual(cambiada.quitar, [])
    }
}
