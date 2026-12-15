import XCTest
@testable import NuestrasEscapadas

/// Qué se ve en cada tipo de espacio (Capacidades.swift).
@MainActor
final class PruebasCapacidades: XCTestCase {

    func testParejaYGrupoLoTienenTodo() {
        XCTAssertEqual(CapacidadesEspacio.de(.pareja), CapacidadesEspacio())
        XCTAssertEqual(CapacidadesEspacio.de(.grupo), CapacidadesEspacio())
        XCTAssertFalse(CapacidadesEspacio.de(.pareja).visados)
        XCTAssertFalse(CapacidadesEspacio.de(.pareja).agendaReuniones)
    }

    func testEmpresaSinLoLudico() {
        let c = CapacidadesEspacio.de(.empresa)
        XCTAssertTrue(c.visados)
        XCTAssertTrue(c.agendaReuniones)
        for (nombre, valor) in [("deseos", c.deseos), ("hucha", c.hucha), ("sello", c.sello),
                                ("pasaporteYAnuario", c.pasaporteYAnuario), ("retosYRecuerdo", c.retosYRecuerdo),
                                ("regalos", c.regalos), ("revista", c.revista), ("sorpresas", c.sorpresas),
                                ("yAhoraQue", c.yAhoraQue), ("opciones", c.opciones), ("ideas", c.ideas),
                                ("entradas", c.entradas), ("paradas", c.paradas), ("presupuesto", c.presupuesto),
                                ("gastosPorDia", c.gastosPorDia), ("planesDeUnDia", c.planesDeUnDia)] {
            XCTAssertFalse(valor, "En una empresa no debería verse: \(nombre)")
        }
    }
}
