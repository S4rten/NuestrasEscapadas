import XCTest
@testable import NuestrasEscapadas

/// El reto sorpresa del día tiene que ser EL MISMO en los dos iPhones y en la web
/// (Escapadas-web › public/js/generadorRetos.js › retoDelDia). Los resultados
/// esperados se calcularon con el algoritmo de la web (djb2 + SplitMix64 + Fisher-Yates).
/// Si una de estas pruebas falla, la web y la app ya no coinciden.
final class PruebasRetoDelDia: XCTestCase {

    func testSplitMix64DaLosValoresDeReferencia() {
        // Primer número de SplitMix64 con semilla 0 (valor publicado del algoritmo).
        var g = GeneradorSemilla(semilla: 0)
        let primero: UInt64 = g.next()
        XCTAssertEqual(primero, 0xE220A8397B1DCDAF)
    }

    func testIgualQueLaWebConUnIdNormal() {
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "escapada-prueba", dia: 1), "🎲 Día 1: Foto con el transporte típico del lugar")
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "escapada-prueba", dia: 2), "🎲 Día 2: Foto de un músico o artista callejero")
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "escapada-prueba", dia: 3), "🎲 Día 3: Selfie de buenos días antes de desayunar")
    }

    func testIgualQueLaWebConUnIdDeFirestore() {
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "Kq3vX9pL2mN8", dia: 1), "🎲 Día 1: Selfie con el plato más raro que encontréis")
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "Kq3vX9pL2mN8", dia: 2), "🎲 Día 2: Foto del mercado o tienda más curiosa")
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "Kq3vX9pL2mN8", dia: 3), "🎲 Día 3: Foto del mejor postre del día")
    }

    func testIgualQueLaWebConAcentos() {
        // Los acentos cuentan byte a byte (UTF-8), igual que TextEncoder en la web.
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "Mérida 2026", dia: 1), "🎲 Día 1: Foto de las vistas desde vuestro alojamiento")
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "Mérida 2026", dia: 2), "🎲 Día 2: Selfie con un monumento al fondo y cara de sorpresa")
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: "Mérida 2026", dia: 3), "🎲 Día 3: Selfie de buenos días antes de desayunar")
    }

    func testViajesLargosVuelvenAEmpezar() {
        // Hay 30 retos: el día 31 repite el reto del día 1.
        let dia1 = RetosSorpresa.reto(escapadaId: "escapada-prueba", dia: 1)
        let dia31 = RetosSorpresa.reto(escapadaId: "escapada-prueba", dia: 31)
        XCTAssertEqual(dia1.replacingOccurrences(of: "Día 1:", with: ""), dia31.replacingOccurrences(of: "Día 31:", with: ""))
    }

    func testSiempreElMismoYSinRepetirEnUnMes() {
        let id = "otro-viaje"
        XCTAssertEqual(RetosSorpresa.reto(escapadaId: id, dia: 4), RetosSorpresa.reto(escapadaId: id, dia: 4))
        let textos = (1...30).map { dia in
            RetosSorpresa.reto(escapadaId: id, dia: dia).replacingOccurrences(of: "🎲 Día \(dia): ", with: "")
        }
        XCTAssertEqual(Set(textos).count, 30, "En 30 días no debería repetirse ningún reto")
    }

    func testLaListaTieneTreintaRetos() {
        // Si se añaden retos aquí, hay que añadirlos también en la web (y cambiar estas pruebas).
        XCTAssertEqual(RetosSorpresa.lista.count, 30)
    }
}
