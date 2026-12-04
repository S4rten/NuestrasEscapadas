import XCTest
@testable import NuestrasEscapadas

/// La tabla de colecciones, los documentos ilegibles, la copia automática protegida,
/// Revisar viaje, los avisos de una escapada (sorpresas) y su calendario.
@MainActor
final class PruebasOrdenYRevision: XCTestCase {

    // MARK: Ayudas

    /// Un viaje de 4 días (3 noches) que empieza dentro de 30 días.
    private let inicio = Date().inicioDelDia.sumando(dias: 30)

    private func dia(_ n: Int, _ hora: Int, _ minuto: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hora, minute: minuto, second: 0, of: inicio.sumando(dias: n - 1)) ?? inicio
    }

    private func escapada(_ id: String = "e1", dias: Int = 4) -> Escapada {
        var e = Escapada()
        e.id = id
        e.titulo = "Roma"
        e.destino = "Roma"
        e.icono = "🏛️"
        e.fechaInicio = inicio
        e.fechaFin = inicio.sumando(dias: dias - 1)
        return e
    }

    private func vuelo(_ id: String, _ origen: String, _ destino: String, _ trayecto: String,
                       sale: Date, llega: Date, escapada: String = "e1") -> Vuelo {
        var v = Vuelo()
        v.id = id
        v.escapadaId = escapada
        v.origen = origen
        v.destino = destino
        v.trayecto = trayecto
        v.fechaHoraSalida = sale
        v.fechaHoraLlegada = llega
        return v
    }

    private func alojamiento(_ id: String, _ nombre: String, entra: Date, sale: Date, escapada: String = "e1") -> Alojamiento {
        var h = Alojamiento()
        h.id = id
        h.escapadaId = escapada
        h.nombre = nombre
        h.entrada = entra
        h.salida = sale
        return h
    }

    private func actividad(_ id: String, _ nombre: String, dia: Int, hora: Date? = nil,
                           todoElDia: Bool = false, escapada: String = "e1") -> Actividad {
        var a = Actividad()
        a.id = id
        a.escapadaId = escapada
        a.nombreSitio = nombre
        a.dia = dia
        a.hora = hora
        a.todoElDia = todoElDia
        return a
    }

    private func almacen(_ e: Escapada, vuelos: [Vuelo] = [], trenes: [TrenViaje] = [],
                         alojamientos: [Alojamiento] = [], actividades: [Actividad] = [],
                         checklist: [ItemChecklist] = [], regalos: [Regalo] = []) -> Almacen {
        let a = Almacen()
        XCTAssertTrue(a.ponerParaPruebas([e], en: .escapadas))
        XCTAssertTrue(a.ponerParaPruebas(vuelos, en: .vuelos))
        XCTAssertTrue(a.ponerParaPruebas(trenes, en: .trenes))
        XCTAssertTrue(a.ponerParaPruebas(alojamientos, en: .alojamientos))
        XCTAssertTrue(a.ponerParaPruebas(actividades, en: .actividades))
        XCTAssertTrue(a.ponerParaPruebas(checklist, en: .checklist))
        XCTAssertTrue(a.ponerParaPruebas(regalos, en: .regalos))
        return a
    }

    private func ids(_ r: ResultadoRevision) -> [String] { r.puntos.map(\.id) }

    // MARK: Tabla de colecciones

    func testLaTablaTieneCadaColeccionUnaVez() {
        let enTabla = Almacen.tabla.map(\.coleccion)
        XCTAssertEqual(enTabla.count, Set(enTabla).count, "hay una colección repetida en la tabla")
        let esperadas = Set(Coleccion.allCases).subtracting(Almacen.coleccionesDeImagenes)
        XCTAssertEqual(Set(enTabla), esperadas, "falta una colección en Almacen.tabla")
        XCTAssertEqual(Almacen.coleccionesDeImagenes, [.fotos, .billetesDatos])
    }

    func testLaCopiaDeSeguridadLlevaTodasLasColecciones() {
        // Lo que no va en la copia a propósito: quién entra y la actividad reciente.
        let fuera: Set<Coleccion> = [.accesos, .novedades]
        let campos = Set(Mirror(reflecting: CopiaSeguridad()).children.compactMap(\.label))
        for t in Almacen.tabla where !fuera.contains(t.coleccion) {
            XCTAssertTrue(campos.contains(t.coleccion.rawValue), "CopiaSeguridad no tiene «\(t.coleccion.rawValue)»")
        }
    }

    func testLoQueSeBorraConUnaEscapada() {
        let conEscapada = Set(Almacen.tabla.filter { $0.idsDeEscapada != nil }.map(\.coleccion))
        XCTAssertEqual(conEscapada, [.vuelos, .trenes, .alojamientos, .gastos, .checklist, .actividades, .ideas,
                                     .retos, .pagos, .billetes, .opciones, .entradas, .regalos, .coches, .visados, .anticipos])
        let aparte = Dictionary(uniqueKeysWithValues: Almacen.tabla.compactMap { t in t.datosAparte.map { (t.coleccion, $0) } })
        XCTAssertEqual(aparte, [.retos: .fotos, .billetes: .billetesDatos])

        let a = almacen(escapada(), vuelos: [
            vuelo("v1", "MAD", "FCO", "Ida", sale: dia(1, 8), llega: dia(1, 10)),
            vuelo("v2", "FCO", "MAD", "Vuelta", sale: dia(4, 18), llega: dia(4, 20)),
            vuelo("otro", "MAD", "LIS", "Ida", sale: dia(1, 8), llega: dia(1, 9), escapada: "e2")
        ])
        let vuelos = Almacen.tabla.first { $0.coleccion == .vuelos }
        XCTAssertEqual(vuelos?.idsDeEscapada?(a, "e1").sorted(), ["v1", "v2"])
    }

    func testExisteYVaciar() {
        let a = almacen(escapada(), vuelos: [vuelo("v1", "MAD", "FCO", "Ida", sale: dia(1, 8), llega: dia(1, 10))])
        XCTAssertTrue(a.existe("e1", en: .escapadas))
        XCTAssertTrue(a.existe("v1", en: .vuelos))
        XCTAssertFalse(a.existe("v1", en: .trenes))
        XCTAssertFalse(a.existe("v1", en: .fotos))                    // las imágenes no están en memoria
        XCTAssertFalse(a.ponerParaPruebas([vuelo("x", "", "", "Ida", sale: dia(1, 8), llega: dia(1, 9))], en: .trenes))

        a.desconectar()
        XCTAssertTrue(a.escapadas.isEmpty)
        XCTAssertTrue(a.vuelosDe("e1").isEmpty)
        XCTAssertFalse(a.existe("v1", en: .vuelos))
    }

    // MARK: Documentos ilegibles y copia automática

    func testTextoDeDocumentosIlegibles() {
        XCTAssertEqual(Almacen.textoIlegibles([:]), "Ninguno")
        XCTAssertEqual(Almacen.textoIlegibles([.gastos: 0]), "Ninguno")
        XCTAssertEqual(Almacen.textoIlegibles([.planes: 1, .gastos: 2]), "3 (gastos: 2, planes: 1)")
        XCTAssertEqual(Almacen().totalIlegibles, 0)
    }

    func testSoloSeProtegenLasCopiasAutomaticas() {
        XCTAssertTrue(CopiaAutomatica.esCopiaAutomatica("Escapadas-auto-2026-12-03.json"))
        XCTAssertFalse(CopiaAutomatica.esCopiaAutomatica("Escapadas-copia-2026-12-03.json"))
        XCTAssertFalse(CopiaAutomatica.esCopiaAutomatica("Escapadas-auto-2026-12-03.txt"))
        XCTAssertFalse(CopiaAutomatica.esCopiaAutomatica("foto.jpg"))
    }

    // MARK: Revisar viaje

    func testSinVuelosNiAlojamiento() {
        var e = escapada()
        e.tieneVuelos = true
        let r = almacen(e).revisar(e)
        XCTAssertTrue(ids(r).contains("sinvuelos"))
        XCTAssertTrue(ids(r).contains("sinalojamiento"))
        XCTAssertEqual(r.puntos.first { $0.id == "sinalojamiento" }?.nivel, .importante)
    }

    func testUnaNocheSinAlojamiento() {
        let e = escapada()
        // Cubre las noches del día 1 y 2; falta la del día 3.
        let a = almacen(e, alojamientos: [alojamiento("h1", "Hotel Uno", entra: dia(1, 15), sale: dia(3, 11))])
        let r = a.revisar(e)
        let noches = r.puntos.filter { $0.id.hasPrefix("noches-") }
        XCTAssertEqual(noches.count, 1)
        XCTAssertEqual(noches.first?.titulo, "Una noche sin alojamiento")
        XCTAssertFalse(ids(r).contains("sinalojamiento"))
    }

    func testTodasLasNochesCubiertasSinSolapes() {
        let e = escapada()
        let a = almacen(e, alojamientos: [
            alojamiento("h1", "Hotel Uno", entra: dia(1, 15), sale: dia(3, 11)),
            alojamiento("h2", "Hotel Dos", entra: dia(3, 15), sale: dia(4, 11))
        ])
        let r = a.revisar(e)
        XCTAssertTrue(r.correctos.contains("Alojamiento para las 3 noches"))
        XCTAssertFalse(ids(r).contains { $0.hasPrefix("noches-") || $0.hasPrefix("solape-") })
    }

    func testDosAlojamientosALaVez() {
        let e = escapada()
        let a = almacen(e, alojamientos: [
            alojamiento("h1", "Hotel Uno", entra: dia(1, 15), sale: dia(4, 11)),
            alojamiento("h2", "Hotel Dos", entra: dia(2, 15), sale: dia(3, 11))
        ])
        XCTAssertTrue(ids(a.revisar(e)).contains("solape-h1-h2"))
    }

    func testIdaSinVueltaYHorasAlReves() {
        let e = escapada()
        let a = almacen(e, vuelos: [
            vuelo("v1", "MAD", "FCO", "Ida", sale: dia(1, 10), llega: dia(1, 12)),
            vuelo("mal", "MAD", "FCO", "Ida", sale: dia(1, 15), llega: dia(1, 14))
        ])
        let r = a.revisar(e)
        XCTAssertTrue(ids(r).contains("sinvuelta"))
        XCTAssertTrue(ids(r).contains("horas-mal"))
    }

    func testEscalaMuyJusta() {
        let e = escapada()
        let a = almacen(e, vuelos: [
            vuelo("v1", "MAD", "FRA", "Ida", sale: dia(1, 8), llega: dia(1, 10)),
            vuelo("v2", "FRA", "FCO", "Ida", sale: dia(1, 10, 40), llega: dia(1, 12, 40)),
            vuelo("v3", "FCO", "MAD", "Vuelta", sale: dia(4, 18), llega: dia(4, 20, 30))
        ])
        let r = a.revisar(e)
        let escala = r.puntos.first { $0.id == "escala-v1-v2" }
        XCTAssertEqual(escala?.nivel, .importante)
        XCTAssertTrue(escala?.titulo.contains("Escala muy justa") ?? false)
        XCTAssertTrue(r.correctos.contains("Ida y vuelta apuntadas"))
        // La ida y la vuelta no cuentan como escala.
        XCTAssertFalse(ids(r).contains { $0.hasPrefix("escala-v2-v3") || $0.hasPrefix("aeropuerto-v2-v3") })
    }

    func testPlanQueChocaConElVueloYPlanesALaVez() {
        let e = escapada()
        let a = almacen(e, vuelos: [
            vuelo("v1", "MAD", "FCO", "Ida", sale: dia(1, 8), llega: dia(1, 10)),
            vuelo("v2", "FCO", "MAD", "Vuelta", sale: dia(4, 13), llega: dia(4, 15, 30))
        ], actividades: [
            actividad("museo", "Museos Vaticanos", dia: 4, hora: dia(4, 11)),       // 2 h antes del vuelo
            actividad("a1", "Trastevere", dia: 2, hora: dia(2, 17)),
            actividad("a2", "Cena en Testaccio", dia: 2, hora: dia(2, 17, 15))
        ])
        let r = a.revisar(e)
        XCTAssertTrue(ids(r).contains("choque-museo-v2"))
        XCTAssertTrue(ids(r).contains("vez-a1-a2"))
        XCTAssertFalse(r.correctos.contains { $0.hasPrefix("Sin choques") })
    }

    // MARK: Avisos de una escapada

    private let clavesAvisos = [ClaveAviso.activados, ClaveAviso.cuentaAtras, ClaveAviso.reservas, ClaveAviso.planes,
                                ClaveAviso.fechas, ClaveAviso.maleta, ClaveAviso.regalos, ClaveAviso.planesDia,
                                ClaveAviso.anuario]

    /// Todos los avisos encendidos mientras dura `prueba`; luego se deja todo como estaba.
    private func conTodosLosAvisos(_ prueba: () -> Void) {
        let d = UserDefaults.standard
        let antes = clavesAvisos.map { d.object(forKey: $0) }
        for c in clavesAvisos { d.set(true, forKey: c) }
        defer { for (c, v) in zip(clavesAvisos, antes) { d.set(v, forKey: c) } }
        prueba()
    }

    private func viajeSorpresa(revelarAntes: Int = 0) -> Almacen {
        var e = escapada()
        e.esSorpresa = true
        e.creadaPorId = "ana"
        e.diasRevelarAntes = revelarAntes
        var maleta = ItemChecklist()
        maleta.escapadaId = "e1"
        maleta.texto = "Pasaporte"
        var regalo = Regalo()
        regalo.escapadaId = "e1"
        regalo.paraQuien = "Mamá"
        return almacen(e,
                       vuelos: [vuelo("v1", "MAD", "FCO", "Ida", sale: dia(1, 8), llega: dia(1, 10))],
                       alojamientos: [alojamiento("h1", "Hotel Colosseo", entra: dia(1, 15), sale: dia(4, 11))],
                       actividades: [actividad("a1", "Coliseo", dia: 2, todoElDia: true)],
                       checklist: [maleta], regalos: [regalo])
    }

    func testUnaSorpresaNuncaDestapaElDestino() {
        conTodosLosAvisos {
            let avisos = Avisos.compartido.construirAvisos(almacen: viajeSorpresa(), miId: "eric")
            XCTAssertFalse(avisos.isEmpty)
            let pistas = ["Roma", "FCO", "Colosseo", "Coliseo", "🏛️", "Mamá"]
            for aviso in avisos {
                let texto = aviso.titulo + " " + aviso.cuerpo
                for pista in pistas {
                    XCTAssertFalse(texto.contains(pista), "El aviso «\(aviso.id)» destapa «\(pista)»: \(texto)")
                }
            }
            // Sí hay cuenta atrás y maleta, pero sin decir adónde.
            XCTAssertTrue(avisos.contains { $0.id == "cuenta7-e1" && $0.cuerpo.contains("sorpresa") })
            XCTAssertTrue(avisos.contains { $0.id == "maleta-e1" && $0.cuerpo.contains("sorpresa") })
            XCTAssertFalse(avisos.contains { $0.id.hasPrefix("vuelo-") || $0.id.hasPrefix("checkin-") })
        }
    }

    func testQuienPreparaLaSorpresaLoVeTodo() {
        conTodosLosAvisos {
            let avisos = Avisos.compartido.construirAvisos(almacen: viajeSorpresa(), miId: "ana")
            XCTAssertTrue(avisos.contains { $0.id == "vuelo-v1" && $0.titulo.contains("FCO") })
            XCTAssertTrue(avisos.contains { $0.id == "checkin-h1" && $0.cuerpo.contains("Hotel Colosseo") })
            XCTAssertTrue(avisos.contains { $0.id == "regalos-e1" })
            XCTAssertTrue(avisos.contains { $0.id == "plan-a1" && $0.titulo.contains("Coliseo") })
        }
    }

    func testUnaSorpresaYaDesvelada() {
        conTodosLosAvisos {
            // Se desvela 40 días antes y faltan 30: ya no es secreto.
            let avisos = Avisos.compartido.construirAvisos(almacen: viajeSorpresa(revelarAntes: 40), miId: "eric")
            XCTAssertTrue(avisos.contains { $0.id == "vuelo-v1" })
            XCTAssertTrue(avisos.contains { $0.id == "cuenta7-e1" && $0.cuerpo.contains("Roma") })
        }
    }

    // MARK: Calendario de una escapada

    func testEventosDeCalendarioDeUnaEscapada() {
        let e = escapada()
        var tren = TrenViaje()
        tren.escapadaId = "e1"
        tren.estacionOrigen = "Roma Termini"
        tren.estacionDestino = "Florencia SMN"
        tren.fechaHoraSalida = dia(3, 9)
        tren.fechaHoraLlegada = dia(3, 10, 30)
        let a = almacen(e,
                        vuelos: [vuelo("v1", "MAD", "FCO", "Ida", sale: dia(1, 8), llega: dia(1, 10)),
                                 vuelo("otro", "MAD", "LIS", "Ida", sale: dia(1, 8), llega: dia(1, 9), escapada: "e2")],
                        trenes: [tren],
                        alojamientos: [alojamiento("h1", "Hotel Colosseo", entra: dia(1, 15), sale: dia(4, 11))],
                        actividades: [actividad("a1", "Coliseo", dia: 2, hora: dia(2, 10)),
                                      actividad("a2", "Excursión a Tívoli", dia: 3, todoElDia: true)])
        let eventos = Calendario.eventos(de: e, almacen: a)

        // El viaje, 1 vuelo (no el de otra escapada), 1 tren, check-in y check-out, 2 planes.
        XCTAssertEqual(eventos.count, 7)
        let viaje = eventos.first
        XCTAssertEqual(viaje?.titulo, "🏛️ Roma")
        XCTAssertEqual(viaje?.todoElDia, true)
        XCTAssertEqual(viaje?.inicio, inicio)
        XCTAssertEqual(viaje?.fin, inicio.sumando(dias: 3))

        let vuelo = eventos.first { $0.titulo == "✈️ MAD → FCO" }
        XCTAssertEqual(vuelo?.alarmaMinutos, 180)
        XCTAssertFalse(eventos.contains { $0.titulo.contains("LIS") })
        XCTAssertEqual(eventos.first { $0.titulo.hasPrefix("🚂") }?.alarmaMinutos, 60)
        XCTAssertTrue(eventos.contains { $0.titulo == "🔑 Check-in: Hotel Colosseo" && $0.inicio == dia(1, 15) })
        XCTAssertTrue(eventos.contains { $0.titulo == "🧳 Check-out: Hotel Colosseo" && $0.inicio == dia(4, 11) })

        let coliseo = eventos.first { $0.titulo == "📍 Coliseo" }
        XCTAssertEqual(coliseo?.lugar, "Coliseo, Roma")
        XCTAssertEqual(coliseo?.alarmaMinutos, 30)
        let tivoli = eventos.first { $0.titulo == "🌞 Excursión a Tívoli" }
        XCTAssertEqual(tivoli?.todoElDia, true)
        XCTAssertEqual(tivoli?.inicio, inicio.sumando(dias: 2))
    }
}
