import XCTest
@testable import NuestrasEscapadas

/// Deshacer al borrar, planes sorpresa, avisos que llevan a su sitio y el cierre
/// automático del espacio.
@MainActor
final class PruebasIdeasNuevas: XCTestCase {

    // MARK: Ayudas

    private func plan(_ id: String = "p1", creador: String = "eric", sorpresa: Bool = true,
                      fecha: Date, conHora: Bool = true, horas: Int = 3, pista: String = "") -> PlanSuelto {
        var p = PlanSuelto()
        p.id = id
        p.titulo = "Cena en El Celler"
        p.emoji = "🍽️"
        p.fecha = fecha
        p.conHora = conHora
        p.lugar = "Girona"
        p.notas = "Mesa a las 21:00"
        p.latitud = 41.98
        p.longitud = 2.82
        p.direccion = "Calle Can Sunyer 48"
        p.lugarSituado = "Girona"
        p.creadoPorId = creador
        p.esSorpresa = sorpresa
        p.pistaSorpresa = pista
        p.horasRevelarAntes = horas
        return p
    }

    // MARK: Deshacer al borrar

    func testTodasLasColeccionesGuardanCopiaParaDeshacer() {
        let a = Almacen()
        var g = Gasto()
        g.id = "g1"
        XCTAssertTrue(a.ponerParaPruebas([g], en: .gastos))
        let entrada = Almacen.tabla.first { $0.coleccion == .gastos }
        XCTAssertNotNil(entrada?.copia(a, "g1"), "Lo que está en la app se puede volver a crear")
        XCTAssertNil(entrada?.copia(a, "no-existe"), "Lo que no está no deja copia")
    }

    func testSinEspacioNoHayNadaQueDeshacer() {
        let a = Almacen()
        a.borrarConDeshacer(id: "g1", de: .gastos, texto: "Gasto borrado")
        XCTAssertNil(a.ultimoBorrado)
        a.deshacerBorrado()                     // no pasa nada
        XCTAssertNil(a.ultimoBorrado)
        XCTAssertGreaterThan(Almacen.segundosDeshacer, 2)
    }

    // MARK: Plan sorpresa

    func testSorpresaTapadaParaElOtro() {
        let ahora = Date()
        let p = plan(fecha: ahora.addingTimeInterval(2 * 24 * 3600), pista: "  ropa cómoda ")
        XCTAssertTrue(p.sorpresaOculta(para: "ana", ahora: ahora))
        XCTAssertFalse(p.sorpresaOculta(para: "eric", ahora: ahora), "Quien la prepara la ve")

        let visto = p.paraVer(miId: "ana", ahora: ahora)
        XCTAssertTrue(visto.tapado)
        XCTAssertEqual(visto.id, p.id)
        XCTAssertEqual(visto.fecha, p.fecha, "El día y la hora sí se ven")
        XCTAssertEqual(visto.titulo, "Plan sorpresa")
        XCTAssertEqual(visto.emoji, "🎁")
        XCTAssertEqual(visto.lugar, "")
        XCTAssertEqual(visto.direccion, "")
        XCTAssertNil(visto.latitud)
        XCTAssertNil(visto.longitud)
        XCTAssertEqual(visto.notas, "💡 Pista: ropa cómoda")

        XCTAssertEqual(p.paraVer(miId: "eric", ahora: ahora), p)
    }

    func testSorpresaSinPistaNiCreadorOSinMarcar() {
        let ahora = Date()
        let futuro = ahora.addingTimeInterval(2 * 24 * 3600)
        XCTAssertEqual(plan(fecha: futuro).paraVer(miId: "ana", ahora: ahora).notas, "")
        XCTAssertFalse(plan(creador: "", fecha: futuro).sorpresaOculta(para: "ana", ahora: ahora),
                       "Sin saber quién la hizo, no se tapa")
        XCTAssertFalse(plan(sorpresa: false, fecha: futuro).sorpresaOculta(para: "ana", ahora: ahora))
    }

    func testMomentoDeRevelacion() {
        let cal = Calendar.current
        let dia = cal.date(bySettingHour: 20, minute: 30, second: 0, of: Date().sumando(dias: 10))!
        let conHora = plan(fecha: dia, horas: 3)
        XCTAssertEqual(conHora.momentoRevelacion, dia.addingTimeInterval(-3 * 3600))
        XCTAssertTrue(conHora.sorpresaOculta(para: "ana", ahora: dia.addingTimeInterval(-3 * 3600 - 60)))
        XCTAssertFalse(conHora.sorpresaOculta(para: "ana", ahora: dia.addingTimeInterval(-3 * 3600 + 60)),
                       "Pasado el momento, ya se ve")

        let sinHora = plan(fecha: dia, conHora: false, horas: 12)
        XCTAssertEqual(sinHora.momentoRevelacion, dia.inicioDelDia.addingTimeInterval(-12 * 3600))
        XCTAssertTrue(sinHora.textoRevelacion.hasPrefix("Se desvela el "))
        XCTAssertTrue(PlanSuelto.opcionesRevelar.contains(3))
    }

    func testSorpresaSeGuardaYSeLeeSinTapado() throws {
        var p = plan(fecha: Date().addingTimeInterval(86400), horas: 6, pista: "llevad bañador")
        p.tapado = true
        let datos = try JSONEncoder().encode(p)
        let texto = String(decoding: datos, as: UTF8.self)
        XCTAssertFalse(texto.contains("tapado"), "La copia tapada nunca se guarda")
        let leido = try JSONDecoder().decode(PlanSuelto.self, from: datos)
        XCTAssertTrue(leido.esSorpresa)
        XCTAssertEqual(leido.pistaSorpresa, "llevad bañador")
        XCTAssertEqual(leido.horasRevelarAntes, 6)
        XCTAssertFalse(leido.tapado)
    }

    func testPlanAntiguoSinCamposDeSorpresa() throws {
        let json = #"{"id":"viejo","titulo":"Cine","emoji":"🎬","fecha":0,"conHora":false,"lugar":"","notas":"","creadoPorId":"eric","creadoEn":0}"#
        let p = try JSONDecoder().decode(PlanSuelto.self, from: Data(json.utf8))
        XCTAssertFalse(p.esSorpresa)
        XCTAssertEqual(p.pistaSorpresa, "")
        XCTAssertEqual(p.horasRevelarAntes, 3)
    }

    func testAvisosDeUnaSorpresaNoLaDestapan() {
        let fecha = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: Date().sumando(dias: 5))!
        let a = Almacen()
        XCTAssertTrue(a.ponerParaPruebas([plan(fecha: fecha)], en: .planes))

        let deAna = Avisos.compartido.construirAvisos(almacen: a, miId: "ana")
        XCTAssertFalse(deAna.isEmpty)
        for aviso in deAna {
            XCTAssertFalse(aviso.titulo.contains("Celler") || aviso.cuerpo.contains("Celler"), aviso.id)
            XCTAssertFalse(aviso.titulo.contains("Girona") || aviso.cuerpo.contains("Girona"), aviso.id)
            XCTAssertEqual(aviso.abrir, "plan|p1")
        }
        XCTAssertTrue(deAna.contains { $0.id == "sorpresa-p1" }, "Le avisa cuando se desvela")

        let deEric = Avisos.compartido.construirAvisos(almacen: a, miId: "eric")
        XCTAssertFalse(deEric.contains { $0.id == "sorpresa-p1" }, "Quien la prepara no necesita ese aviso")
    }

    func testAvisoDeRevelacion() {
        let p = plan(fecha: Date().addingTimeInterval(5 * 86400))
        let aviso = Avisos.avisoRevelacion(p)
        XCTAssertEqual(aviso?.id, "sorpresa-p1")
        XCTAssertEqual(aviso?.fecha, p.momentoRevelacion)
        XCTAssertFalse(aviso?.cuerpo.contains("Celler") ?? true)
        XCTAssertNil(Avisos.avisoRevelacion(plan(sorpresa: false, fecha: Date())))
    }

    // MARK: Avisos que llevan a su sitio

    func testDestinoDeAvisoIdaYVuelta() {
        let destinos: [DestinoAviso] = [.anuario, .plan("p1"), .escapada("e1", .reservas), .escapada("e2", .lista), .escapada("e3", .plan)]
        for d in destinos {
            XCTAssertEqual(DestinoAviso(texto: d.texto), d, d.texto)
        }
        XCTAssertEqual(DestinoAviso.escapada("e1", .reservas).texto, "escapada|e1|Reservas")
        XCTAssertEqual(DestinoAviso(texto: "escapada|e1|Inventada"), .escapada("e1", .plan))
        XCTAssertNil(DestinoAviso(texto: ""))
        XCTAssertNil(DestinoAviso(texto: "plan|"))
        XCTAssertNil(DestinoAviso(texto: "escapada|e1"))
        XCTAssertNil(DestinoAviso(texto: "otra|cosa"))
    }

    func testPestanaDeCadaAviso() {
        for id in ["vuelo-v1-3h", "tren-t1", "checkin-h1", "checkout-h1", "ticket-x", "cocheR-c1", "cocheD-c1"] {
            XCTAssertEqual(Avisos.pestana(paraAviso: id), .reservas, id)
        }
        XCTAssertEqual(Avisos.pestana(paraAviso: "maleta-e1"), .lista)
        XCTAssertEqual(Avisos.pestana(paraAviso: "regalos-e1"), .lista)
        XCTAssertEqual(Avisos.pestana(paraAviso: "cuenta-e1-7"), .plan)
    }

    func testAvisosDeUnaEscapadaAbrenSuFicha() {
        let inicio = Date().inicioDelDia.sumando(dias: 20)
        var e = Escapada()
        e.id = "e1"
        e.titulo = "Roma"
        e.destino = "Roma"
        e.fechaInicio = inicio
        e.fechaFin = inicio.sumando(dias: 3)
        var v = Vuelo()
        v.id = "v1"
        v.escapadaId = "e1"
        v.origen = "BCN"
        v.destino = "FCO"
        v.fechaHoraSalida = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: inicio) ?? inicio
        v.fechaHoraLlegada = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: inicio) ?? inicio
        let a = Almacen()
        XCTAssertTrue(a.ponerParaPruebas([e], en: .escapadas))
        XCTAssertTrue(a.ponerParaPruebas([v], en: .vuelos))

        let avisos = Avisos.compartido.construirAvisos(almacen: a, miId: "eric")
        XCTAssertFalse(avisos.isEmpty)
        for aviso in avisos {
            guard let abrir = aviso.abrir, case .escapada(let id, let pestana)? = DestinoAviso(texto: abrir) else {
                XCTFail("Aviso sin sitio al que ir: \(aviso.id)")
                continue
            }
            XCTAssertEqual(id, "e1")
            XCTAssertEqual(pestana, Avisos.pestana(paraAviso: aviso.id), aviso.id)
        }
        XCTAssertTrue(avisos.contains { $0.id.hasPrefix("vuelo-") && $0.abrir == "escapada|e1|Reservas" })
    }

    // MARK: Cierre automático del espacio

    func testCierreAutomatico() {
        XCTAssertTrue(Almacen.tocaCerrarSolo(personas: 2, cerrado: false, yaHecho: false))
        XCTAssertTrue(Almacen.tocaCerrarSolo(personas: 3, cerrado: false, yaHecho: false))
        XCTAssertFalse(Almacen.tocaCerrarSolo(personas: 1, cerrado: false, yaHecho: false), "Falta el otro")
        XCTAssertFalse(Almacen.tocaCerrarSolo(personas: 2, cerrado: true, yaHecho: false), "Ya está cerrado")
        XCTAssertFalse(Almacen.tocaCerrarSolo(personas: 2, cerrado: false, yaHecho: true),
                       "Si lo abrís a propósito, no se vuelve a cerrar solo")
    }

    func testSinNubeNoSeCierra() {
        let a = Almacen()
        a.cerrarSiYaEstaisLosDos()
        XCTAssertFalse(a.espacioCerrado)
        XCTAssertFalse(a.cierreAutomaticoHecho)
    }
}
