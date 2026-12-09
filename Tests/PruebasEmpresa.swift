import XCTest
@testable import NuestrasEscapadas

/// Espacio de empresa: gestores, viajeros por viaje y estado de los visados.
@MainActor
final class PruebasEmpresa: XCTestCase {

    private func fecha(_ texto: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: texto)!
    }

    // MARK: Tipo de espacio

    func testTipoEmpresa() {
        XCTAssertEqual(TipoEspacio(rawValue: "empresa"), .empresa)
        XCTAssertEqual(TipoEspacio.empresa.etiqueta, "Empresa")
        XCTAssertEqual(TipoEspacio.empresa.emojiPorDefecto, "💼")
        XCTAssertTrue(TipoEspacio.allCases.contains(.empresa))
    }

    // MARK: Gestores

    func testNuncaSeQuedaSinGestores() {
        XCTAssertTrue(Almacen.quedariaSinGestores(["a"], quitando: "a"))
        XCTAssertFalse(Almacen.quedariaSinGestores(["a", "b"], quitando: "a"))
        XCTAssertFalse(Almacen.quedariaSinGestores(["a"], quitando: "otro"))
        XCTAssertTrue(Almacen.quedariaSinGestores([], quitando: "a"))
    }

    // MARK: Estado del visado

    func testSemaforoDeCadaEstado() {
        XCTAssertEqual(EstadoVisado.concedido.semaforo, .listo)
        XCTAssertEqual(EstadoVisado.noHaceFalta.semaforo, .listo)
        XCTAssertEqual(EstadoVisado.documentacion.semaforo, .enMarcha)
        XCTAssertEqual(EstadoVisado.cita.semaforo, .enMarcha)
        XCTAssertEqual(EstadoVisado.solicitado.semaforo, .enMarcha)
        XCTAssertEqual(EstadoVisado.sinRevisar.semaforo, .falta)
        XCTAssertEqual(EstadoVisado.pendiente.semaforo, .falta)
        XCTAssertEqual(EstadoVisado.denegado.semaforo, .falta)
        XCTAssertTrue(EstadoVisado.concedido.listo)
        XCTAssertFalse(EstadoVisado.solicitado.listo)
    }

    func testElViajeVaComoSuViajeroMasRetrasado() {
        XCTAssertEqual(SemaforoVisado.peor([.concedido, .cita]), .enMarcha)
        XCTAssertEqual(SemaforoVisado.peor([.concedido, .cita, .denegado]), .falta)
        XCTAssertEqual(SemaforoVisado.peor([.concedido, .noHaceFalta]), .listo)
        XCTAssertEqual(SemaforoVisado.peor([]), .listo)
    }

    // MARK: Visado (solo el estado)

    func testIdDelVisado() {
        XCTAssertEqual(Visado.idPara(escapada: "e1", persona: "ana"), "e1_ana")
    }

    func testVisadoSoloGuardaElEstado() throws {
        let v = Visado(id: "e1_ana", escapadaId: "e1", personaId: "ana", estado: "cita",
                       actualizadoEn: Date(), actualizadoPorId: "eric")
        let datos = try JSONEncoder().encode(v)
        let campos = try XCTUnwrap(JSONSerialization.jsonObject(with: datos) as? [String: Any])
        XCTAssertEqual(Set(campos.keys), ["id", "escapadaId", "personaId", "estado", "actualizadoEn", "actualizadoPorId"])
    }

    func testVisadoIncompletoSeLeeIgual() throws {
        let json = #"{"escapadaId":"e1","personaId":"ana","estado":"rarisimo"}"#
        let v = try JSONDecoder().decode(Visado.self, from: Data(json.utf8))
        XCTAssertEqual(v.id, "e1_ana")
        XCTAssertEqual(v.estadoVisado, .sinRevisar)          // un estado desconocido = sin revisar
    }

    // MARK: Viajeros

    func testViajerosVaciosEsTodoElEquipo() {
        XCTAssertEqual(CuentasVisados.viajeros(elegidos: [], equipo: ["a", "b"]), ["a", "b"])
        XCTAssertEqual(CuentasVisados.viajeros(elegidos: ["b"], equipo: ["a", "b"]), ["b"])
    }

    func testEscapadaAntiguaSinViajeros() throws {
        let json = #"{"id":"e1","titulo":"Viaje"}"#
        let e = try JSONDecoder().decode(Escapada.self, from: Data(json.utf8))
        XCTAssertEqual(e.viajeros, [])
    }

    func testVisadosDeUnViaje() {
        let a = Almacen()
        var e = Escapada()
        e.id = "e1"
        e.viajeros = ["ana", "luis"]
        a.ponerParaPruebas([e], en: .escapadas)
        a.ponerParaPruebas([Visado(id: "e1_ana", escapadaId: "e1", personaId: "ana", estado: "concedido")], en: .visados)
        XCTAssertEqual(a.visado(de: e, persona: "ana"), .concedido)
        XCTAssertEqual(a.visado(de: e, persona: "luis"), .sinRevisar)
        XCTAssertEqual(a.visadosSinResolver(e), 1)
    }

    // MARK: Avisos

    func testFechasDeAviso() {
        let inicio = fecha("2027-03-31 00:00")
        let todas = CuentasVisados.fechasDeAviso(inicio: inicio, ahora: fecha("2027-01-01 00:00"))
        XCTAssertEqual(todas.map { $0.dias }, [30, 14, 7])
        XCTAssertEqual(todas.first?.fecha, fecha("2027-03-01 10:00"))
        // Ya pasados los de 30 y 14 días: solo queda el de 7.
        let quedan = CuentasVisados.fechasDeAviso(inicio: inicio, ahora: fecha("2027-03-20 12:00"))
        XCTAssertEqual(quedan.map { $0.dias }, [7])
    }

    func testAvisosSoloSiQuedaAlgo() {
        let inicio = fecha("2027-03-31 00:00")
        let ahora = fecha("2027-01-01 00:00")
        XCTAssertTrue(CuentasVisados.avisos(escapadaId: "e1", nombre: "💼 Tokio", inicio: inicio,
                                            pendientes: 0, soloMio: false, ahora: ahora).isEmpty)
        let gestor = CuentasVisados.avisos(escapadaId: "e1", nombre: "💼 Tokio", inicio: inicio,
                                           pendientes: 2, soloMio: false, ahora: ahora)
        XCTAssertEqual(gestor.map(\.id), ["visado30-e1", "visado14-e1", "visado7-e1"])
        XCTAssertTrue(gestor[0].cuerpo.contains("2 visados"))
        let viajero = CuentasVisados.avisos(escapadaId: "e1", nombre: "💼 Tokio", inicio: inicio,
                                            pendientes: 1, soloMio: true, ahora: ahora)
        XCTAssertTrue(viajero[0].cuerpo.contains("Tu visado"))
    }

    // MARK: Gastos de empresa

    private func gasto(_ id: String, _ importe: Double, pagado: String, categoria: String = "Comida",
                       empresa: Bool = false, aprobacion: String = "", dia: String = "2027-03-01 13:00",
                       unidades: Int = 1) -> Gasto {
        var g = Gasto()
        g.id = id
        g.escapadaId = "e1"
        g.importe = importe
        g.importeOriginal = importe
        g.pagadoPorId = pagado
        g.categoria = categoria
        g.pagoEmpresa = empresa
        g.aprobacion = aprobacion
        g.fecha = fecha(dia)
        g.unidades = unidades
        return g
    }

    private func movimiento(_ persona: String, _ tipo: TipoAnticipo, _ importe: Double) -> Anticipo {
        Anticipo(escapadaId: "e1", personaId: persona, tipo: tipo.rawValue, importe: importe)
    }

    func testGastoAntiguoSinCamposDeEmpresa() throws {
        let json = #"{"id":"g","escapadaId":"e1","concepto":"Cena","importe":40,"pagadoPorId":"ana"}"#
        let g = try JSONDecoder().decode(Gasto.self, from: Data(json.utf8))
        XCTAssertFalse(g.pagoEmpresa)
        XCTAssertEqual(g.centroCoste, "")
        XCTAssertEqual(g.estadoAprobacion, .pendiente)
        XCTAssertTrue(g.seReembolsa)
    }

    func testLoRechazadoYLoDeLaTarjetaNoSeReembolsa() {
        XCTAssertFalse(gasto("a", 10, pagado: "ana", empresa: true).seReembolsa)
        XCTAssertFalse(gasto("b", 10, pagado: "ana", aprobacion: "rechazado").seReembolsa)
        XCTAssertTrue(gasto("c", 10, pagado: "ana", aprobacion: "aprobado").seReembolsa)
    }

    func testLiquidacionPorViajero() {
        let gastos = [
            gasto("g1", 120, pagado: "ana"),
            gasto("g2", 30.10, pagado: "ana", aprobacion: "aprobado"),
            gasto("g3", 500, pagado: "ana", empresa: true),            // tarjeta: no cuenta
            gasto("g4", 50, pagado: "luis", aprobacion: "rechazado"),  // rechazado: no cuenta
            gasto("g5", 20, pagado: "luis")
        ]
        let movimientos = [
            movimiento("ana", .anticipo, 100),
            movimiento("luis", .anticipo, 50),
            movimiento("luis", .devolucion, 10)
        ]
        let l = CuentasEmpresa.liquidar(gastos: gastos, anticipos: movimientos, viajeros: ["ana", "luis", "eva"])
        XCTAssertEqual(l.map(\.persona), ["ana", "luis", "eva"])
        XCTAssertEqual(l[0].saldo, 50.10, accuracy: 0.001)       // la empresa le debe
        XCTAssertEqual(l[1].saldo, -20, accuracy: 0.001)         // 20 − 50 + 10: devuelve 20
        XCTAssertEqual(l[2].saldo, 0, accuracy: 0.001)
        // Con un reembolso de lo que se le debía, queda en paz.
        let tras = CuentasEmpresa.liquidar(gastos: gastos, anticipos: movimientos + [movimiento("ana", .reembolso, 50.10)],
                                           viajeros: ["ana"])
        XCTAssertEqual(tras[0].saldo, 0, accuracy: 0.001)
        XCTAssertEqual(tras.map(\.persona), ["ana", "luis"])      // luis sale aunque no sea viajero
    }

    func testTextoDelSaldo() {
        XCTAssertEqual(CuentasEmpresa.textoSaldo(0, nombre: "Ana", soyYo: true), "En paz con la empresa")
        XCTAssertTrue(CuentasEmpresa.textoSaldo(10, nombre: "Ana", soyYo: true).hasPrefix("La empresa te debe"))
        XCTAssertTrue(CuentasEmpresa.textoSaldo(-10, nombre: "Ana", soyYo: false).hasPrefix("Ana devuelve"))
    }

    func testFueraDePolitica() {
        let gastos = [
            gasto("c1", 30, pagado: "ana"),
            gasto("c2", 25, pagado: "ana", dia: "2027-03-01 21:00"),     // mismo día: 55 > 50
            gasto("c3", 40, pagado: "luis"),                            // otra persona: 40
            gasto("c4", 45, pagado: "ana", dia: "2027-03-02 14:00"),     // otro día: 45
            gasto("h1", 300, pagado: "ana", categoria: "Alojamiento"),   // 300 / 2 noches = 150 > 120
            gasto("h2", 400, pagado: "ana", categoria: "Alojamiento", unidades: 2) // 400 / 2 / 2 = 100
        ]
        let fuera = CuentasEmpresa.fueraDePolitica(gastos, dietaDiaria: 50, hotelNoche: 120, noches: { _ in 2 })
        XCTAssertEqual(fuera, ["c1", "c2", "h1"])
        XCTAssertTrue(CuentasEmpresa.fueraDePolitica(gastos, dietaDiaria: 0, hotelNoche: 0, noches: { _ in 2 }).isEmpty)
    }

    func testCSV() {
        var g = gasto("g1", 1234.5, pagado: "ana", aprobacion: "aprobado")
        g.concepto = "Cena; con cliente"
        g.centroCoste = "Proyecto \"Norte\""
        let texto = CuentasEmpresa.csv(viaje: "Tokio", gastos: [g], nombre: { $0 == "ana" ? "Ana" : "?" },
                                       fueraDePolitica: ["g1"], justificantes: { _ in 2 })
        let lineas = texto.components(separatedBy: "\r\n")
        XCTAssertTrue(lineas[0].hasPrefix("Viaje;Fecha;Concepto"))
        XCTAssertEqual(lineas[1], "Tokio;2027-03-01;\"Cena; con cliente\";Comida;\"Proyecto \"\"Norte\"\"\";Ana;No;1234,50;1234,50;EUR;Aprobado;Sí;2")
    }

    func testAnticipoIncompletoSeLeeIgual() throws {
        let json = #"{"personaId":"ana","importe":300,"tipo":"raro"}"#
        let a = try JSONDecoder().decode(Anticipo.self, from: Data(json.utf8))
        XCTAssertEqual(a.tipoAnticipo, .anticipo)
        XCTAssertEqual(a.importe, 300)
    }

    func testReunionEnUnPlanAntiguo() throws {
        let json = #"{"id":"a1","escapadaId":"e1","nombreSitio":"Cliente"}"#
        let a = try JSONDecoder().decode(Actividad.self, from: Data(json.utf8))
        XCTAssertFalse(a.esReunion)
        XCTAssertEqual(a.contacto, "")
        XCTAssertEqual(a.notas, "")
    }

    // MARK: Itinerario del viajero

    func testItinerarioDelViajero() {
        let a = Almacen()
        var e = Escapada()
        e.id = "e1"
        e.titulo = "Tokio"
        e.viajeros = ["ana"]
        var reunion = Actividad()
        reunion.escapadaId = "e1"
        reunion.dia = 1
        reunion.nombreSitio = "Cliente Norte"
        reunion.esReunion = true
        reunion.contacto = "Ana López"
        reunion.notas = "Llevar muestras"
        a.ponerParaPruebas([e], en: .escapadas)
        a.ponerParaPruebas([reunion], en: .actividades)
        a.ponerParaPruebas([Visado(id: "e1_ana", escapadaId: "e1", personaId: "ana", estado: "concedido")], en: .visados)
        let texto = a.itinerarioViajero(e, persona: "ana")
        XCTAssertTrue(texto.hasPrefix("Itinerario de "))
        XCTAssertTrue(texto.contains("Reunión: Cliente Norte"))
        XCTAssertTrue(texto.contains("👤 Ana López"))
        XCTAssertTrue(texto.contains("📝 Llevar muestras"))
        XCTAssertTrue(texto.contains("🛂 Visado: Concedido"))
    }

    func testPDFDelItinerario() throws {
        let largo = (1...400).map { "Línea \($0) del itinerario" }.joined(separator: "\n")
        let url = try XCTUnwrap(PDFTexto.crear(texto: "Itinerario de prueba\n" + largo, nombreArchivo: "Prueba PDF"))
        let datos = try Data(contentsOf: url)
        XCTAssertTrue(datos.starts(with: Data("%PDF".utf8)))
        XCTAssertEqual(url.lastPathComponent, "Prueba-PDF.pdf")
    }

    func testPestanasConNombreDeEmpresa() {
        XCTAssertEqual(PestanaDetalle.lista.titulo(empresa: true), "Checklist")
        XCTAssertEqual(PestanaDetalle.plan.titulo(empresa: true), "Agenda")
        XCTAssertEqual(PestanaDetalle.lista.titulo(empresa: false), "Lista")
        XCTAssertEqual(PestanaDetalle.lista.rawValue, "Lista")      // los avisos siguen abriendo la pestaña
    }

    func testTarjetaDeLaFicha() {
        XCTAssertTrue(CuentasVisados.tocaAvisarEnFicha(diasHastaInicio: 30, pendientes: 1))
        XCTAssertFalse(CuentasVisados.tocaAvisarEnFicha(diasHastaInicio: 31, pendientes: 1))
        XCTAssertFalse(CuentasVisados.tocaAvisarEnFicha(diasHastaInicio: 10, pendientes: 0))
    }

    // MARK: Reuniones con hora de fin

    func testTramoDeHorasDeUnaReunion() {
        var a = Actividad()
        XCTAssertNil(a.tramoHoras)                                   // sin hora
        a.hora = fecha("2027-03-10 09:00")
        let inicio = a.hora!.formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(a.tramoHoras, inicio)                         // sin hora de fin
        a.horaFin = fecha("2027-03-10 10:30")
        let fin = a.horaFin!.formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(a.tramoHoras, "\(inicio)–\(fin)")
        a.horaFin = fecha("2027-03-10 08:00")                        // fin antes que el inicio: no cuenta
        XCTAssertEqual(a.tramoHoras, inicio)
        a.todoElDia = true
        XCTAssertNil(a.tramoHoras)
    }

    func testLaHoraDeFinSeLeeYSiNoEstaEsNil() throws {
        let sin = try JSONDecoder().decode(Actividad.self, from: Data(#"{"id":"x","nombreSitio":"Junta"}"#.utf8))
        XCTAssertNil(sin.horaFin)
        var con = Actividad()
        con.horaFin = Date(timeIntervalSince1970: 1_800_000_000)
        let leida = try JSONDecoder().decode(Actividad.self, from: JSONEncoder().encode(con))
        XCTAssertEqual(leida.horaFin, con.horaFin)
    }
}
