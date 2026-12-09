import XCTest
@testable import NuestrasEscapadas

/// Hora del destino (Escapada.zonaHoraria, ZonaHoraria.swift): en un viaje con zona, las
/// horas de los planes son las de allí. Estas pruebas dan lo mismo esté el simulador en la
/// zona horaria que esté.
@MainActor
final class PruebasHoraDestino: XCTestCase {

    private let tokio = TimeZone(identifier: "Asia/Tokyo")!

    private func viaje(zona: String) -> Escapada {
        var e = Escapada()
        e.fechaInicio = Escapada.aMediodia(Date())
        e.fechaFin = e.fechaInicio.sumando(dias: 3)
        e.zonaHoraria = zona
        return e
    }

    /// Lo que marca un selector de hora del iPhone (hora:minuto) el día 1 del viaje.
    private func selector(_ e: Escapada, _ hora: Int, _ minuto: Int = 0) -> Date {
        e.fechaParaDia(1).conHora(hora, minuto)
    }

    private func calendario(_ zona: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zona
        return cal
    }

    func testUnPlanALasDiezEsALasDiezDeAlli() {
        let e = viaje(zona: "Asia/Tokyo")
        let guardada = e.fecha(delDia: 1, reloj: selector(e, 10, 30))
        let alli = calendario(tokio)
        let c = alli.dateComponents([.hour, .minute], from: guardada)
        XCTAssertEqual(c.hour, 10)
        XCTAssertEqual(c.minute, 30)
        // Y es el mismo día del viaje también allí.
        XCTAssertEqual(calendario(.current).dateComponents([.year, .month, .day], from: e.fechaParaDia(1)),
                       alli.dateComponents([.year, .month, .day], from: guardada))
    }

    func testAlAbrirElSelectorSaleLaMismaHora() {
        let e = viaje(zona: "Asia/Tokyo")
        let guardada = e.fecha(delDia: 1, reloj: selector(e, 9, 15))
        let enSelector = e.horaParaSelector(guardada)
        let c = Calendar.current.dateComponents([.hour, .minute], from: enSelector)
        XCTAssertEqual(c.hour, 9)
        XCTAssertEqual(c.minute, 15)
        // Se enseña como en un reloj de allí (lo mismo que marca el selector).
        XCTAssertEqual(e.textoHora(guardada), guardada.hora(en: tokio))
        XCTAssertEqual(e.textoHora(guardada), enSelector.formatted(date: .omitted, time: .shortened))
    }

    func testUnViajeSinZonaVaComoSiempre() {
        let e = viaje(zona: "")
        let reloj = selector(e, 18, 45)
        XCTAssertEqual(e.zona.identifier, TimeZone.current.identifier)
        XCTAssertEqual(e.fecha(delDia: 1, reloj: reloj), e.fechaParaDia(1).combinando(horaDe: reloj))
        XCTAssertEqual(e.horaParaSelector(reloj), reloj)
        XCTAssertEqual(e.textoHora(reloj), reloj.formatted(date: .omitted, time: .shortened))
    }

    func testTramoDeHorasEnLaHoraDeAlli() {
        let e = viaje(zona: "Asia/Tokyo")
        var a = Actividad()
        a.hora = e.fecha(delDia: 1, reloj: selector(e, 9))
        a.horaFin = e.fecha(delDia: 1, reloj: selector(e, 10, 30))
        let inicio = e.textoHora(a.hora!)
        let fin = e.textoHora(a.horaFin!)
        XCTAssertEqual(a.tramoHoras(en: e.zona), "\(inicio)–\(fin)")
    }

    func testLaLineaDelDiaSeOrdenaPorLaHoraQueSeVe() {
        // Un plan de las 10:00 de allí va antes que un tren de las 11:00 apuntado con la hora
        // del iPhone, se mire desde donde se mire.
        let e = viaje(zona: "Asia/Tokyo")
        let plan = EventoLinea(id: "p", hora: e.fecha(delDia: 1, reloj: selector(e, 10)), titulo: "Plan",
                               subtitulo: "", icono: "📍", actividadId: "p", completada: false, enlace: nil,
                               zona: e.zona)
        let tren = EventoLinea(id: "t", hora: selector(e, 11), titulo: "Tren", subtitulo: "", icono: "🚂",
                               actividadId: nil, completada: false, enlace: nil)
        XCTAssertLessThan(plan.horaParaOrdenar!, tren.horaParaOrdenar!)
        XCTAssertEqual(plan.textoHora, selector(e, 10).formatted(date: .omitted, time: .shortened))
        XCTAssertEqual(tren.textoHora, selector(e, 11).formatted(date: .omitted, time: .shortened))
    }

    func testLasFechasDelViajeVanAMediodia() {
        let f = Escapada.aMediodia(Date())
        XCTAssertEqual(Calendar.current.component(.hour, from: f), 12)
        XCTAssertTrue(Calendar.current.isDateInToday(f))
    }

    func testLaZonaSeLeeDeLaNube() throws {
        let sin = try JSONDecoder().decode(Escapada.self, from: Data(#"{"id":"x","titulo":"Roma"}"#.utf8))
        XCTAssertEqual(sin.zonaHoraria, "")
        let con = try JSONDecoder().decode(Escapada.self, from: Data(#"{"id":"x","zonaHoraria":"Asia/Tokyo"}"#.utf8))
        XCTAssertEqual(con.zona.identifier, "Asia/Tokyo")
    }

    // MARK: Reservas (trenes, alojamientos, entradas y coche) con la hora de allí

    func testUnTrenDeLasDiezSaleALasDiezDeAlli() {
        let e = viaje(zona: "Asia/Tokyo")
        var formulario = TrenViaje()
        formulario.fechaHoraSalida = selector(e, 10)
        formulario.fechaHoraLlegada = selector(e, 12, 30)
        let guardado = e.deReloj(formulario)
        let alli = calendario(tokio)
        let sale = alli.dateComponents([.hour, .minute], from: guardado.fechaHoraSalida)
        let llega = alli.dateComponents([.hour, .minute], from: guardado.fechaHoraLlegada)
        XCTAssertEqual(sale.hour, 10)
        XCTAssertEqual(sale.minute, 0)
        XCTAssertEqual(llega.hour, 12)
        XCTAssertEqual(llega.minute, 30)
        // Al volver a abrir el formulario sale lo mismo que se puso, y se enseña igual.
        XCTAssertEqual(e.enReloj(guardado).fechaHoraSalida, formulario.fechaHoraSalida)
        XCTAssertEqual(e.enReloj(guardado).fechaHoraLlegada, formulario.fechaHoraLlegada)
        XCTAssertEqual(e.textoHora(guardado.fechaHoraSalida), formulario.fechaHoraSalida.formatted(date: .omitted, time: .shortened))
    }

    func testIdaYVueltaDeLasHorasDeCadaReserva() {
        let e = viaje(zona: "America/New_York")
        let alli = calendario(e.zona)

        var h = Alojamiento()
        h.entrada = selector(e, 15)
        h.salida = e.fechaParaDia(3).conHora(11)
        let hotel = e.deReloj(h)
        XCTAssertEqual(alli.component(.hour, from: hotel.entrada), 15)
        XCTAssertEqual(alli.component(.hour, from: hotel.salida), 11)
        XCTAssertEqual(e.enReloj(hotel).entrada, h.entrada)
        XCTAssertEqual(e.enReloj(hotel).salida, h.salida)

        var en = Entrada()
        en.fecha = selector(e, 20, 15)
        XCTAssertEqual(alli.component(.minute, from: e.deReloj(en).fecha), 15)
        XCTAssertEqual(e.enReloj(e.deReloj(en)).fecha, en.fecha)

        var c = CocheAlquiler()
        c.recogida = selector(e, 9)
        c.devolucion = e.fechaParaDia(3).conHora(18)
        let coche = e.deReloj(c)
        XCTAssertEqual(alli.component(.hour, from: coche.recogida), 9)
        XCTAssertEqual(alli.component(.hour, from: coche.devolucion), 18)
        XCTAssertEqual(e.enReloj(coche).recogida, c.recogida)
        XCTAssertEqual(e.enReloj(coche).devolucion, c.devolucion)
    }

    func testEnUnViajeSinZonaLasReservasNoCambian() {
        let e = viaje(zona: "")
        var t = TrenViaje()
        t.fechaHoraSalida = selector(e, 7, 45)
        t.fechaHoraLlegada = selector(e, 9, 5)
        XCTAssertEqual(e.deReloj(t).fechaHoraSalida, t.fechaHoraSalida)
        XCTAssertEqual(e.enReloj(t).fechaHoraLlegada, t.fechaHoraLlegada)
        XCTAssertNil(e.zonaSiTiene)
        XCTAssertNil(e.notaHoraDestino)
    }

    func testLasReservasSalenElDiaYALaHoraDeAlli() {
        // Las 23:30 de Nueva York ya son el día siguiente en Europa: el tren tiene que salir el
        // día 1, a las 23:30 y después de la entrada de las 20:00.
        var e = viaje(zona: "America/New_York")
        e.id = "e1"
        var t = TrenViaje()
        t.id = "t1"
        t.escapadaId = "e1"
        t.estacionOrigen = "Penn Station"
        t.estacionDestino = "Boston"
        t.fechaHoraSalida = selector(e, 23, 30)
        t.fechaHoraLlegada = e.fechaParaDia(2).conHora(3, 30)
        var en = Entrada()
        en.id = "n1"
        en.escapadaId = "e1"
        en.nombre = "Musical"
        en.conHora = true
        en.fecha = selector(e, 20)
        let a = Almacen()
        XCTAssertTrue(a.ponerParaPruebas([e], en: .escapadas))
        XCTAssertTrue(a.ponerParaPruebas([e.deReloj(t)], en: .trenes))
        XCTAssertTrue(a.ponerParaPruebas([e.deReloj(en)], en: .entradas))

        let dia1 = a.eventos(de: e, dia: 1)
        let tren = dia1.first { $0.id == "tren-t1" }
        XCTAssertEqual(tren?.textoHora, selector(e, 23, 30).formatted(date: .omitted, time: .shortened))
        XCTAssertFalse(a.eventos(de: e, dia: 2).contains { $0.id == "tren-t1" })
        let orden = dia1.map(\.id)
        XCTAssertNotNil(orden.firstIndex(of: "ticket-n1"))
        XCTAssertLessThan(orden.firstIndex(of: "ticket-n1") ?? 99, orden.firstIndex(of: "tren-t1") ?? -1)
    }

    func testUnPlanDeAlliNoSaleAntesDeLlegarPorLaHora() {
        // El vuelo de ida llega a las 8:00 de Tokio el día 1. Un plan a las 11:00 de allí está
        // bien; uno a las 7:00 no (aún estáis volando).
        var e = viaje(zona: "Asia/Tokyo")
        e.id = "e1"
        var v = Vuelo()
        v.id = "v1"
        v.escapadaId = "e1"
        v.origen = "MAD"
        v.destino = "NRT"
        v.trayecto = "Ida"
        v.zonaSalida = "Europe/Madrid"
        v.zonaLlegada = "Asia/Tokyo"
        v.fechaHoraLlegada = e.horaDeSelector(selector(e, 8))
        v.fechaHoraSalida = v.fechaHoraLlegada.addingTimeInterval(-14 * 3600)
        func plan(_ id: String, _ hora: Int) -> Actividad {
            var p = Actividad()
            p.id = id
            p.escapadaId = "e1"
            p.nombreSitio = id
            p.dia = 1
            p.hora = e.fecha(delDia: 1, reloj: selector(e, hora))
            return p
        }
        let a = Almacen()
        XCTAssertTrue(a.ponerParaPruebas([e], en: .escapadas))
        XCTAssertTrue(a.ponerParaPruebas([v], en: .vuelos))
        XCTAssertTrue(a.ponerParaPruebas([plan("luego", 11), plan("temprano", 7)], en: .actividades))

        let ids = a.revisar(e).puntos.map(\.id)
        XCTAssertFalse(ids.contains { $0.contains("luego") }, "\(ids)")
        XCTAssertTrue(ids.contains { $0.hasSuffix("temprano-v1") }, "\(ids)")
    }
}
