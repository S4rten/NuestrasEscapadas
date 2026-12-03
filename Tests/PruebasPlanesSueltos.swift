import XCTest
@testable import NuestrasEscapadas

/// Planes de un día (teatro, cine…).
final class PruebasPlanesSueltos: XCTestCase {

    private func fecha(_ ano: Int, _ mes: Int, _ dia: Int, _ hora: Int = 0, _ minuto: Int = 0) -> Date {
        var c = DateComponents()
        c.year = ano; c.month = mes; c.day = dia; c.hour = hora; c.minute = minuto
        return Calendar.current.date(from: c) ?? Date()
    }

    func testUnirDiaYHora() {
        let unida = PlanSuelto.unir(dia: fecha(2026, 12, 14, 9, 15), hora: fecha(2000, 1, 1, 20, 30))
        XCTAssertEqual(unida, fecha(2026, 12, 14, 20, 30))
        XCTAssertEqual(PlanSuelto.unir(dia: fecha(2026, 12, 14, 9, 15), hora: nil), fecha(2026, 12, 14))
    }

    func testCuentaAtrasYPasado() {
        var p = PlanSuelto()
        p.fecha = Date()
        XCTAssertEqual(p.cuentaAtras, "Hoy")
        XCTAssertFalse(p.yaPasado)

        p.fecha = Date().inicioDelDia.sumando(dias: 1)
        XCTAssertEqual(p.cuentaAtras, "Mañana")

        p.fecha = Date().inicioDelDia.sumando(dias: 5)
        XCTAssertEqual(p.cuentaAtras, "En 5 días")

        p.fecha = Date().inicioDelDia.sumando(dias: -1)
        XCTAssertNil(p.cuentaAtras)
        XCTAssertTrue(p.yaPasado)
    }

    func testTextoCuandoEnEspanol() {
        var p = PlanSuelto()
        p.fecha = fecha(2026, 12, 12, 20, 30)   // sábado
        p.conHora = true
        let texto = p.textoCuando
        XCTAssertTrue(texto.contains("12"), texto)
        XCTAssertTrue(texto.contains("20:30"), texto)
        XCTAssertTrue(texto.lowercased().contains("dic"), texto)
        p.conHora = false
        XCTAssertFalse(p.textoCuando.contains("20:30"))
    }

    func testPlanesYEscapadasJuntosPorFecha() {
        var roma = Escapada()
        roma.id = "roma"
        roma.fechaInicio = fecha(2026, 12, 20)
        var lisboa = Escapada()
        lisboa.id = "lisboa"
        lisboa.fechaInicio = fecha(2027, 2, 1)

        var teatro = PlanSuelto()
        teatro.id = "teatro"
        teatro.fecha = fecha(2026, 12, 12, 20, 30)          // antes de Roma: arriba del todo
        var cena = PlanSuelto()
        cena.id = "cena"
        cena.fecha = fecha(2026, 12, 20, 21, 0)             // el mismo día que sale Roma: antes
        var cine = PlanSuelto()
        cine.id = "cine"
        cine.fecha = fecha(2027, 1, 10, 18, 0)              // entre Roma y Lisboa

        let linea = ElementoProximo.ordenar(escapadas: [lisboa, roma], planes: [cine, teatro, cena])
        XCTAssertEqual(linea.map(\.id),
                       ["plan-teatro", "plan-cena", "escapada-roma", "plan-cine", "escapada-lisboa"])
        XCTAssertEqual(linea.firstIndex { !$0.esPlan }, 2)
        XCTAssertEqual(linea[2].escapada?.id, "roma")
    }

    // MARK: Fotos (deben coincidir con la web: Escapadas-web/public/js/vistas/planes.js)

    func testHashComoEnLaWeb() {
        // Valores calculados con el mismo algoritmo que la web (h = h*31 + código, 32 bits sin signo).
        XCTAssertEqual(FotosPlan.hash("abc"), 96354)
        XCTAssertEqual(FotosPlan.hash("Kq3vX9pL2mN8"), 1010551051)
        XCTAssertEqual(FotosPlan.hash("plan-teatro-2026"), 1795494666)
        XCTAssertEqual(FotosPlan.hash(""), 0)
    }

    func testFotoSegunEmojiYId() {
        var p = PlanSuelto()
        p.id = "Kq3vX9pL2mN8"           // hash % 4 = 3, % 8 = 3, % 3 = 1
        p.emoji = "🎭"
        XCTAssertEqual(FotosPlan.archivo(p), "Театр оперы и балета. Зал.jpg")
        p.emoji = "🍽️"
        XCTAssertEqual(FotosPlan.archivo(p), "Restaurant room of Amantaka luxury Resort & Hotel in Luang Prabang Laos.jpg")
        p.emoji = "🤷"                  // sin fotos: las de 📍
        XCTAssertEqual(FotosPlan.archivo(p), "Piwna Street in Warsaw - christmas lights.jpg")
    }

    func testTodosLosEmojisTienenFotos() {
        for e in PlanSuelto.emojis {
            XCTAssertFalse(FotosPlan.lista[e]?.isEmpty ?? true, "\(e) no tiene fotos")
        }
    }

    func testURLComoEncodeURIComponent() {
        XCTAssertEqual(FotosPlan.url("Pavé de veau aux morilles.jpg", ancho: 500)?.absoluteString,
                       "https://commons.wikimedia.org/wiki/Special:FilePath/Pav%C3%A9%20de%20veau%20aux%20morilles.jpg?width=500")
        XCTAssertEqual(FotosPlan.codificar("2 Manhattan cocktails, bird's eye view (1).jpg"),
                       "2%20Manhattan%20cocktails%2C%20bird's%20eye%20view%20(1).jpg")
        XCTAssertEqual(FotosPlan.pagina("Castro Theatre, San Francisco.jpg")?.absoluteString,
                       "https://commons.wikimedia.org/wiki/File:Castro_Theatre%2C_San_Francisco.jpg")
        XCTAssertNil(FotosPlan.url("", ancho: 500))
    }

    func testSeLeeAunqueFaltenCampos() throws {
        let json = #"{"id":"x1","titulo":"Cine"}"#.data(using: .utf8)!
        let p = try JSONDecoder().decode(PlanSuelto.self, from: json)
        XCTAssertEqual(p.id, "x1")
        XCTAssertEqual(p.titulo, "Cine")
        XCTAssertEqual(p.emoji, "🎭")
        XCTAssertFalse(p.conHora)
        XCTAssertEqual(p.lugar, "")
    }
}
