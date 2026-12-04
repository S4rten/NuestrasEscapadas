import XCTest
@testable import NuestrasEscapadas

/// Varios espacios en el mismo iPhone y las cuentas de un grupo de amigos.
@MainActor
final class PruebasEspacios: XCTestCase {

    // MARK: Ayudas

    private func gasto(_ id: String, _ importe: Double, pagado: String, entre: [String] = [],
                       porcentaje: Double = 50) -> Gasto {
        var g = Gasto()
        g.id = id
        g.escapadaId = "e1"
        g.importe = importe
        g.importeOriginal = importe
        g.pagadoPorId = pagado
        g.repartoEntre = entre
        g.porcentajePagador = porcentaje
        return g
    }

    private func pago(_ de: String, _ a: String, _ importe: Double) -> PagoPareja {
        var p = PagoPareja()
        p.escapadaId = "e1"
        p.deId = de
        p.aId = a
        p.importe = importe
        return p
    }

    private let todos = ["ana", "eric", "luis"]

    // MARK: Reparto de un gasto

    func testParteConRepartoEntre() {
        let g = gasto("g1", 90, pagado: "ana", entre: ["ana", "luis"])
        XCTAssertEqual(g.parte(de: "ana"), 45, accuracy: 0.001)
        XCTAssertEqual(g.parte(de: "luis"), 45, accuracy: 0.001)
        XCTAssertEqual(g.parte(de: "eric"), 0, accuracy: 0.001)
    }

    func testParteEnParejaSigueIgual() {
        let g = gasto("g1", 100, pagado: "ana", porcentaje: 70)
        XCTAssertEqual(g.parte(de: "ana"), 70, accuracy: 0.001)
        XCTAssertEqual(g.parte(de: "eric"), 30, accuracy: 0.001)
    }

    func testGastoAntiguoSinRepartoEntre() throws {
        let json = #"{"id":"g","escapadaId":"e1","concepto":"Cena","importe":40,"pagadoPorId":"ana","porcentajePagador":50}"#
        let g = try JSONDecoder().decode(Gasto.self, from: Data(json.utf8))
        XCTAssertEqual(g.repartoEntre, [])
        let vuelta = try JSONDecoder().decode(Gasto.self, from: JSONEncoder().encode(gasto("g2", 10, pagado: "a", entre: ["a", "b"])))
        XCTAssertEqual(vuelta.repartoEntre, ["a", "b"])
    }

    func testParticipantesDeGastosSinLista() {
        XCTAssertEqual(CuentasGrupo.participantes(gasto("g", 10, pagado: "ana"), todos: todos), todos,
                       "A medias (los de antes): entre todos")
        XCTAssertEqual(CuentasGrupo.participantes(gasto("g", 10, pagado: "ana", porcentaje: 100), todos: todos), ["ana"],
                       "Solo de quien paga")
        XCTAssertEqual(CuentasGrupo.participantes(gasto("g", 10, pagado: "ana", porcentaje: 0), todos: todos), ["eric", "luis"],
                       "Todo de los demás")
        XCTAssertEqual(CuentasGrupo.participantes(gasto("g", 10, pagado: "ana", entre: ["luis"]), todos: todos), ["luis"])
    }

    // MARK: Saldos y pagos para quedar en paz

    func testSaldosSumanCero() {
        let gastos = [
            gasto("g1", 90, pagado: "ana", entre: todos),
            gasto("g2", 30, pagado: "luis", entre: ["eric", "luis"]),
            gasto("g3", 12.5, pagado: "eric")
        ]
        let s = CuentasGrupo.saldos(gastos: gastos, pagos: [pago("eric", "ana", 10)], personas: todos)
        XCTAssertEqual(s.values.reduce(0, +), 0, accuracy: 0.001)
        // Ana: pagó 90, le tocan 30 + 4,17 = 34,17, recibió 10 → 45,83
        XCTAssertEqual(s["ana"] ?? 0, 90 - 30 - 12.5 / 3 - 10, accuracy: 0.001)
    }

    func testTransferenciasDejanEnPaz() {
        let gastos = [
            gasto("g1", 90, pagado: "ana", entre: todos),
            gasto("g2", 60, pagado: "luis", entre: todos),
            gasto("g3", 33.33, pagado: "eric", entre: ["eric", "ana"])
        ]
        var saldos = CuentasGrupo.saldos(gastos: gastos, pagos: [], personas: todos)
        let pagos = CuentasGrupo.transferencias(saldos)
        XCTAssertLessThanOrEqual(pagos.count, todos.count - 1)
        for p in pagos {
            XCTAssertGreaterThan(p.importe, 0)
            saldos[p.de, default: 0] += p.importe
            saldos[p.a, default: 0] -= p.importe
        }
        for (id, s) in saldos {
            XCTAssertEqual(s, 0, accuracy: 0.011, id)
        }
    }

    func testTransferenciaSencilla() {
        let pagos = CuentasGrupo.transferencias(["ana": 60, "eric": -30, "luis": -30])
        XCTAssertEqual(pagos, [
            Transferencia(de: "eric", a: "ana", importe: 30),
            Transferencia(de: "luis", a: "ana", importe: 30)
        ])
        XCTAssertTrue(CuentasGrupo.transferencias(["ana": 0.004, "eric": -0.004]).isEmpty, "Menos de un céntimo no cuenta")
    }

    func testPersonasIncluyeQuienYaNoEsta() {
        let p = CuentasGrupo.personas(miembros: ["ana", "eric"],
                                      gastos: [gasto("g", 10, pagado: "marta", entre: ["ana", "pepe"])],
                                      pagos: [pago("luis", "ana", 5)])
        XCTAssertEqual(p, ["ana", "eric", "marta", "pepe", "luis"])
    }

    // MARK: Espacios

    func testEspacioGuardadoPorDefecto() throws {
        let json = #"{"codigo":"K7QM-X2PD-9TRW","miId":"yo","miNombre":"Eric"}"#
        let e = try JSONDecoder().decode(EspacioGuardado.self, from: Data(json.utf8))
        XCTAssertEqual(e.tipo, .pareja)
        XCTAssertEqual(e.tituloVisible, "Nuestras escapadas")
        XCTAssertEqual(e.emojiVisible, "💑")
        XCTAssertFalse(e.datosPorSubir)

        let grupo = EspacioGuardado(codigo: "AAAA-BBBB-CCCC", miId: "yo", miNombre: "Eric", titulo: "  Ibiza 2027 ", tipo: .grupo)
        XCTAssertEqual(grupo.tituloVisible, "Ibiza 2027")
        XCTAssertEqual(grupo.emojiVisible, "🍻")
        let vuelta = try JSONDecoder().decode(EspacioGuardado.self, from: JSONEncoder().encode(grupo))
        XCTAssertEqual(vuelta, grupo)
    }

    func testListaDeNombres() {
        XCTAssertEqual(Almacen.listaDeNombres([]), "")
        XCTAssertEqual(Almacen.listaDeNombres(["Ana"]), "Ana")
        XCTAssertEqual(Almacen.listaDeNombres(["Ana", "Luis"]), "Ana y Luis")
        XCTAssertEqual(Almacen.listaDeNombres(["Ana", "Luis", "Marta"]), "Ana, Luis y Marta")
    }

    func testUnGrupoNoSeCierraSolo() {
        XCTAssertFalse(Almacen.tocaCerrarSolo(personas: 2, cerrado: false, yaHecho: false, esGrupo: true))
        XCTAssertTrue(Almacen.tocaCerrarSolo(personas: 2, cerrado: false, yaHecho: false, esGrupo: false))
    }

    func testAvisosDeCadaEspacio() {
        let general = "escapadas."
        let deA = Avisos.prefijoEspacio("AAAA-BBBB-CCCC")
        XCTAssertTrue(Avisos.esDeEsteEspacio(deA + "vuelo-v1", prefijoGeneral: general, prefijoEspacio: deA))
        XCTAssertTrue(Avisos.esDeEsteEspacio("escapadas.vuelo-v1", prefijoGeneral: general, prefijoEspacio: deA),
                      "Los de antes de haber varios espacios se quitan al reprogramar")
        XCTAssertFalse(Avisos.esDeEsteEspacio(Avisos.prefijoEspacio("ZZZZ-YYYY-XXXX") + "vuelo-v1",
                                              prefijoGeneral: general, prefijoEspacio: deA),
                       "Los de otro espacio no se tocan")
        XCTAssertFalse(Avisos.esDeEsteEspacio("otra.cosa", prefijoGeneral: general, prefijoEspacio: deA))
    }

    func testCalendarioSoloQuitaLosDelEspacio() {
        let mapa = ["p1": "PAREJA", "p2": "AMIGOS"]
        XCTAssertEqual(Calendario.borradosDelEspacio(["p1", "p2", "p3"], espacios: mapa, espacio: "PAREJA", soloUnEspacio: false), ["p1"],
                       "Sin saber de qué espacio es p3, con varios espacios no se toca")
        XCTAssertEqual(Calendario.borradosDelEspacio(["p1", "p2", "p3"], espacios: mapa, espacio: "PAREJA", soloUnEspacio: true), ["p1", "p3"])
    }

    func testCopiasAutomaticasDeCadaEspacio() {
        let nombres = [
            "Escapadas-auto-K7QM-2026-12-01.json", "Escapadas-auto-K7QM-2026-11-24.json",
            "Escapadas-auto-K7QM-2026-11-17.json", "Escapadas-auto-K7QM-2026-11-10.json",
            "Escapadas-auto-2026-11-03.json",                       // de antes de haber varios espacios
            "Escapadas-auto-ZZZZ-2026-10-01.json",                  // de otro espacio
            "Escapadas-auto-2ABC-2026-01-01.json",                  // de otro, con código que empieza por número
            "mis notas.json"
        ]
        let sobran = CopiaAutomatica.copiasQueSobran(nombres, codigo: "K7QM-X2PD-9TRW", guardar: 4)
        XCTAssertEqual(sobran, ["Escapadas-auto-2026-11-03.json"])
        XCTAssertEqual(CopiaAutomatica.etiqueta("K7QM-X2PD-9TRW"), "K7QM")
    }
}
