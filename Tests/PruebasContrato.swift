import XCTest
@testable import NuestrasEscapadas

/// El «contrato» entre el iPhone y la web: Tests/contrato.json tiene casos con su resultado
/// esperado, y la web pasa EL MISMO archivo con sus funciones (Escapadas-web › pruebas/).
/// Si una de estas pruebas falla, el iPhone y la web ya no calculan lo mismo.
@MainActor
final class PruebasContrato: XCTestCase {

    private func contrato() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle(for: PruebasContrato.self).url(forResource: "contrato", withExtension: "json"),
                                "Falta Tests/contrato.json en las pruebas")
        let objeto = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try XCTUnwrap(objeto as? [String: Any])
    }

    private func casos(_ clave: String) throws -> [[String: Any]] {
        let lista = try XCTUnwrap(try contrato()[clave] as? [[String: Any]], "Falta «\(clave)» en contrato.json")
        XCTAssertFalse(lista.isEmpty, "«\(clave)» no tiene casos")
        return lista
    }

    private func texto(_ caso: [String: Any], _ clave: String) throws -> String {
        try XCTUnwrap(caso[clave] as? String, "Falta «\(clave)»")
    }

    // MARK: Reto del día

    func testRetoDelDia() throws {
        for c in try casos("retoDelDia") {
            let id = try texto(c, "escapadaId")
            let dia = try XCTUnwrap(c["dia"] as? Int)
            let esperado = try texto(c, "texto")
            XCTAssertEqual(RetosSorpresa.reto(escapadaId: id, dia: dia), esperado, "\(id), día \(dia)")
        }
    }

    // MARK: Fotos de los planes de un día

    func testHashFotoPlan() throws {
        for c in try casos("hashFotoPlan") {
            let t = try texto(c, "texto")
            let esperado = try XCTUnwrap(c["hash"] as? NSNumber).uint32Value
            XCTAssertEqual(FotosPlan.hash(t), esperado, t)
        }
    }

    func testFotoDePlan() throws {
        for c in try casos("fotoDePlan") {
            var p = PlanSuelto()
            p.id = try texto(c, "id")
            p.emoji = try texto(c, "emoji")
            let esperado = try texto(c, "archivo")
            XCTAssertEqual(FotosPlan.archivo(p), esperado, p.emoji)
        }
    }

    func testNombresDeFoto() throws {
        for c in try casos("codificarNombreFoto") {
            let nombre = try texto(c, "nombre")
            let esperado = try texto(c, "resultado")
            XCTAssertEqual(FotosPlan.codificar(nombre), esperado)
        }
        for c in try casos("urlFoto") {
            let nombre = try texto(c, "nombre")
            let ancho = try XCTUnwrap(c["ancho"] as? Int)
            let esperado = try texto(c, "url")
            XCTAssertEqual(FotosPlan.url(nombre, ancho: ancho)?.absoluteString, esperado)
        }
        for c in try casos("paginaFoto") {
            let nombre = try texto(c, "nombre")
            let esperado = try texto(c, "url")
            XCTAssertEqual(FotosPlan.pagina(nombre)?.absoluteString, esperado)
        }
    }

    // MARK: Códigos de espacio

    func testCodigos() throws {
        for c in try casos("normalizarCodigo") {
            let entrada = try texto(c, "entrada")
            let esperado = try texto(c, "resultado")
            XCTAssertEqual(Sesion.normalizar(entrada), esperado, entrada)
        }
        for c in try casos("codigoValido") {
            let codigo = try texto(c, "codigo")
            let valido = try XCTUnwrap(c["valido"] as? Bool)
            XCTAssertEqual(Sesion.codigoValido(codigo), valido, codigo)
        }
    }

    // MARK: Qué tiene cada tipo de espacio (mismos nombres en los dos lados)

    func testCapacidades() throws {
        let tabla = try XCTUnwrap(try contrato()["capacidades"] as? [String: [String: Bool]])
        XCTAssertEqual(Set(tabla.keys), Set(TipoEspacio.allCases.map(\.rawValue)))
        for (nombre, esperadas) in tabla {
            let tipo = try XCTUnwrap(TipoEspacio(rawValue: nombre))
            var reales: [String: Bool] = [:]
            for hijo in Mirror(reflecting: CapacidadesEspacio.de(tipo)).children {
                if let clave = hijo.label, let valor = hijo.value as? Bool { reales[clave] = valor }
            }
            XCTAssertEqual(reales, esperadas, nombre)
        }
    }

    // MARK: Guardar solo lo cambiado (Almacen.guardar)

    func testCamposCambiados() throws {
        for c in try casos("camposCambiados") {
            let caso = try texto(c, "caso")
            let antes = try XCTUnwrap(c["antes"] as? [String: Any], caso)
            let despues = try XCTUnwrap(c["despues"] as? [String: Any], caso)
            let poner = try XCTUnwrap(c["poner"] as? [String: Any], caso)
            let quitar = try XCTUnwrap(c["quitar"] as? [String], caso)
            let r = Almacen.camposCambiados(antes: antes, despues: despues)
            XCTAssertEqual(r.poner as NSDictionary, poner as NSDictionary, caso)
            XCTAssertEqual(r.quitar, quitar, caso)
        }
    }

    // MARK: Hora del destino (misma hora de reloj en otra zona)

    func testMismaHoraDeReloj() throws {
        let iso = ISO8601DateFormatter()
        for c in try casos("mismaHoraDeReloj") {
            let caso = try texto(c, "caso")
            let textoInstante = try texto(c, "instante")
            let instante = try XCTUnwrap(iso.date(from: textoInstante), caso)
            let de = try XCTUnwrap(TimeZone(identifier: try texto(c, "de")), caso)
            let a = try XCTUnwrap(TimeZone(identifier: try texto(c, "a")), caso)
            let esperado = try texto(c, "resultado")
            XCTAssertEqual(iso.string(from: instante.mismaHoraDeReloj(de: de, a: a)), esperado, caso)
        }
    }
}
