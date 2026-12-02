import XCTest
@testable import NuestrasEscapadas

/// El sorteo de la pestaña Deseos (VistaDeseos.swift › SorteoDeseos).
final class PruebasSorteoDeseos: XCTestCase {
    private func deseo(_ titulo: String, votos: [String: Int] = [:]) -> Deseo {
        var d = Deseo()
        d.titulo = titulo
        d.votos = votos
        return d
    }

    func testPapeletasSegunLosVotos() {
        XCTAssertEqual(SorteoDeseos.papeletas(deseo("Sin votos")), 3)
        XCTAssertEqual(SorteoDeseos.papeletas(deseo("👍👍", votos: ["a": 1, "b": 1])), 5)
        XCTAssertEqual(SorteoDeseos.papeletas(deseo("👍", votos: ["a": 1])), 4)
        XCTAssertEqual(SorteoDeseos.papeletas(deseo("👎👎", votos: ["a": -1, "b": -1])), 1)
        // Nunca menos de una papeleta, aunque los votos fueran raros.
        XCTAssertEqual(SorteoDeseos.papeletas(deseo("Raro", votos: ["a": -9])), 1)
    }

    func testListaVaciaNoDevuelveNada() {
        XCTAssertNil(SorteoDeseos.elegir([]))
    }

    func testConUnSoloDeseoSaleEse() {
        let unico = deseo("Islandia")
        for _ in 0..<20 {
            XCTAssertEqual(SorteoDeseos.elegir([unico])?.id, unico.id)
        }
    }

    func testMismaSemillaMismoResultado() {
        let lista = [deseo("A"), deseo("B", votos: ["a": 1]), deseo("C", votos: ["a": -1])]
        var g1 = GeneradorSemilla(semilla: 42)
        var g2 = GeneradorSemilla(semilla: 42)
        for _ in 0..<50 {
            let primero = SorteoDeseos.elegir(lista, usando: &g1)?.id
            let segundo = SorteoDeseos.elegir(lista, usando: &g2)?.id
            XCTAssertEqual(primero, segundo)
        }
    }

    func testMasGanasSaleMasVeces() {
        // 5 papeletas contra 1: el querido debería salir ~5 de cada 6 veces (83 %).
        let querido = deseo("Japón", votos: ["a": 1, "b": 1])
        let pocoQuerido = deseo("Camping", votos: ["a": -1, "b": -1])
        var generador = GeneradorSemilla(semilla: 2026)
        let tiradas = 6000
        var vecesQuerido = 0
        for _ in 0..<tiradas {
            if SorteoDeseos.elegir([querido, pocoQuerido], usando: &generador)?.id == querido.id {
                vecesQuerido += 1
            }
        }
        let proporcion = Double(vecesQuerido) / Double(tiradas)
        XCTAssertEqual(proporcion, 5.0 / 6.0, accuracy: 0.03)
    }

    func testTodosPuedenSalir() {
        // Hasta el de 1 papeleta sale alguna vez.
        let lista = [deseo("A", votos: ["a": 1, "b": 1]), deseo("B"), deseo("C", votos: ["a": -1, "b": -1])]
        var generador = GeneradorSemilla(semilla: 7)
        var salidos = Set<String>()
        for _ in 0..<500 {
            if let d = SorteoDeseos.elegir(lista, usando: &generador) { salidos.insert(d.id) }
        }
        XCTAssertEqual(salidos.count, 3)
    }
}
