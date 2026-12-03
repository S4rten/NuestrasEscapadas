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

    // MARK: Avisos y calendario

    func testAvisosDePlanConHora() {
        var p = PlanSuelto()
        p.id = "teatro"
        p.titulo = "Teatro"
        p.emoji = "🎭"
        p.conHora = true
        p.lugar = "Teatro Real"
        p.fecha = fecha(2026, 12, 12, 20, 30)
        let avisos = Avisos.avisosPlan(p)
        XCTAssertEqual(avisos.count, 2)
        XCTAssertEqual(avisos[0].id, "suelto1-teatro")
        XCTAssertEqual(avisos[0].fecha, fecha(2026, 12, 11, 20, 0))      // la víspera a las 20:00
        XCTAssertEqual(avisos[0].titulo, "Mañana: 🎭 Teatro")
        XCTAssertTrue(avisos[0].cuerpo.contains("Teatro Real"), avisos[0].cuerpo)
        XCTAssertEqual(avisos[1].id, "suelto0-teatro")
        XCTAssertEqual(avisos[1].fecha, fecha(2026, 12, 12, 19, 30))     // 1 h antes
        XCTAssertEqual(avisos[1].titulo, "🎭 Teatro en 1 h")
    }

    func testAvisosDePlanSinHora() {
        var p = PlanSuelto()
        p.id = "feria"
        p.titulo = "Feria"
        p.emoji = "🎉"
        p.conHora = false
        p.fecha = fecha(2026, 12, 12)
        let avisos = Avisos.avisosPlan(p)
        XCTAssertEqual(avisos.map(\.fecha), [fecha(2026, 12, 11, 20, 0), fecha(2026, 12, 12, 9, 0)])
        XCTAssertEqual(avisos[1].titulo, "Hoy: 🎉 Feria")
        XCTAssertFalse(avisos[1].cuerpo.contains(" en "), avisos[1].cuerpo)   // sin sitio, no dice «en»
    }

    func testTiempoSoloConSitioYUnaSemanaOMenos() {
        let hoy = fecha(2026, 12, 3, 10, 0)
        var p = PlanSuelto()
        p.fecha = fecha(2026, 12, 10, 20, 0)                     // dentro de 7 días
        XCTAssertFalse(TiempoPlan.toca(p, hoy: hoy))             // sin sitio
        p.lugar = "Teatro Real, Madrid"
        XCTAssertTrue(TiempoPlan.toca(p, hoy: hoy))
        p.fecha = fecha(2026, 12, 11, 20, 0)                     // dentro de 8 días
        XCTAssertFalse(TiempoPlan.toca(p, hoy: hoy))
        p.fecha = fecha(2026, 12, 3, 22, 0)                      // hoy
        XCTAssertTrue(TiempoPlan.toca(p, hoy: hoy))
        p.fecha = fecha(2026, 12, 2, 22, 0)                      // ayer
        XCTAssertFalse(TiempoPlan.toca(p, hoy: hoy))
    }

    // MARK: VoiceOver

    func testFraseDelPlanParaVoiceOver() {
        var p = PlanSuelto()
        p.titulo = "Teatro"
        p.lugar = "Teatro Real"
        p.conHora = true
        let dia = Date().inicioDelDia.sumando(dias: 5)
        p.fecha = Calendar.current.date(bySettingHour: 20, minute: 30, second: 0, of: dia) ?? dia
        let t = p.textoAccesible
        XCTAssertTrue(t.hasPrefix("Plan de un día: Teatro, en Teatro Real, "), t)
        XCTAssertTrue(t.contains("a las 20:30"), t)
        XCTAssertTrue(t.hasSuffix("Faltan 5 días."), t)
        XCTAssertFalse(t.contains(" d "), t)               // nada de «En 5 d»

        p.fecha = Date()
        XCTAssertTrue(p.textoAccesible.hasSuffix("Es hoy."))
        p.lugar = ""
        p.conHora = false
        XCTAssertFalse(p.textoAccesible.contains(", en "))
        XCTAssertFalse(p.textoAccesible.contains("a las"))
    }

    func testCuentaAtrasParaVoiceOver() {
        XCTAssertEqual(PlanSuelto.textoFaltan(dias: 2, horas: 3, minutos: 1), "Faltan 2 días, 3 horas y 1 minuto")
        XCTAssertEqual(PlanSuelto.textoFaltan(dias: 1, horas: 0, minutos: 5), "Faltan 1 día, 0 horas y 5 minutos")
        XCTAssertEqual(PlanSuelto.textoFaltan(dias: 0, horas: 1, minutos: 0), "Faltan 1 hora y 0 minutos")
        XCTAssertEqual(PlanSuelto.textoFaltan(dias: 0, horas: 0, minutos: 12), "Faltan 12 minutos")
    }

    @MainActor
    func testEventoDelCalendario() {
        var p = PlanSuelto()
        p.titulo = "Cine"
        p.emoji = "🎬"
        p.conHora = true
        p.fecha = fecha(2026, 12, 12, 18, 0)
        let conHora = Calendario.evento(de: p)
        XCTAssertEqual(conHora.titulo, "🎬 Cine")
        XCTAssertEqual(conHora.fin, fecha(2026, 12, 12, 20, 0))
        XCTAssertEqual(conHora.alarmaMinutos, 60)
        XCTAssertFalse(conHora.todoElDia)

        p.conHora = false
        let todoElDia = Calendario.evento(de: p)
        XCTAssertTrue(todoElDia.todoElDia)
        XCTAssertEqual(todoElDia.inicio, fecha(2026, 12, 12))
        XCTAssertNil(todoElDia.alarmaMinutos)
    }

    @MainActor
    func testFirmaCambiaSoloConLoQueSaleEnElEvento() {
        var p = PlanSuelto()
        p.titulo = "Cena"
        p.emoji = "🍽️"
        p.conHora = true
        p.fecha = fecha(2026, 12, 12, 21, 0)
        let antes = Calendario.firma(de: p)
        p.creadoEn = Date().addingTimeInterval(-999)             // no sale en el calendario
        XCTAssertEqual(Calendario.firma(de: p), antes)
        p.fecha = fecha(2026, 12, 12, 21, 30)                    // cambia la hora
        XCTAssertNotEqual(Calendario.firma(de: p), antes)
        p.fecha = fecha(2026, 12, 12, 21, 0)
        p.lugar = "Casa Lucio"                                   // cambia el sitio
        XCTAssertNotEqual(Calendario.firma(de: p), antes)
    }

    @MainActor
    func testPlanSinAnadirNoEstaDesactualizado() {
        var p = PlanSuelto()
        p.id = "nunca-anadido-\(UUID().uuidString)"
        XCTAssertNil(Calendario.fechaAnadida(plan: p.id))
        XCTAssertFalse(Calendario.desactualizado(p))
    }

    func testRegistroDelCalendarioSeGuardaYLee() throws {
        let r = RegistroCalendario(ids: ["a", "b"], titulos: ["🎭 Teatro"],
                                   desde: fecha(2026, 12, 12), hasta: fecha(2026, 12, 13), firma: "x")
        let datos = try JSONEncoder().encode(r)
        XCTAssertEqual(try JSONDecoder().decode(RegistroCalendario.self, from: datos), r)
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
