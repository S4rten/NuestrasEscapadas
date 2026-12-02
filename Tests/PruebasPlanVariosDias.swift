import XCTest
@testable import NuestrasEscapadas

/// Planes de varios días («3 días en Mérida»), PlanVariosDias.swift.
final class PruebasPlanVariosDias: XCTestCase {

    func testTextoDiasSeguidos() {
        XCTAssertEqual(PlanVariosDias.textoDias([3, 4, 5]), "Días 3 a 5")
        XCTAssertEqual(PlanVariosDias.textoDias([5, 3, 4]), "Días 3 a 5")
    }

    func testTextoDiasSueltos() {
        XCTAssertEqual(PlanVariosDias.textoDias([5, 2, 4]), "Días 2, 4 y 5")
        XCTAssertEqual(PlanVariosDias.textoDias([1, 3]), "Días 1 y 3")
    }

    func testUnSoloDiaNoLlevaTexto() {
        XCTAssertNil(PlanVariosDias.textoDias([2]))
        XCTAssertNil(PlanVariosDias.textoDias([2, 2]))
        XCTAssertNil(PlanVariosDias.textoDias([]))
    }

    func testLaCopiaEmpiezaDeCero() {
        var original = Actividad()
        original.escapadaId = "viaje"
        original.nombreSitio = "Mérida"
        original.dia = 1
        original.hora = Date()
        original.completada = true
        original.estrellas = 5
        original.repetiriamos = true

        let copia = PlanVariosDias.copia(de: original, dia: 3, grupo: "g1")
        XCTAssertNotEqual(copia.id, original.id)
        XCTAssertEqual(copia.dia, 3)
        XCTAssertEqual(copia.grupoDias, "g1")
        XCTAssertEqual(copia.nombreSitio, "Mérida")
        XCTAssertEqual(copia.escapadaId, "viaje")
        XCTAssertTrue(copia.todoElDia)
        XCTAssertNil(copia.hora)
        XCTAssertFalse(copia.completada)
        XCTAssertEqual(copia.estrellas, 0)
        XCTAssertFalse(copia.repetiriamos)
    }

    func testSinRepetirDejaUnoPorGrupo() {
        func plan(_ nombre: String, dia: Int, grupo: String = "") -> Actividad {
            var a = Actividad()
            a.nombreSitio = nombre
            a.dia = dia
            a.grupoDias = grupo
            return a
        }
        let planes = [
            plan("Mérida", dia: 3, grupo: "g1"),
            plan("Museo", dia: 2),
            plan("Mérida", dia: 2, grupo: "g1"),
            plan("Mérida", dia: 4, grupo: "g1"),
            plan("Cena", dia: 2)
        ]
        let resultado = PlanVariosDias.sinRepetir(planes)
        XCTAssertEqual(resultado.count, 3)
        XCTAssertEqual(resultado.filter { $0.nombreSitio == "Mérida" }.count, 1)
        // Se queda el del primer día del grupo.
        XCTAssertEqual(resultado.first { $0.nombreSitio == "Mérida" }?.dia, 2)
    }
}
