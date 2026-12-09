import SwiftUI

// ============================================================================
// REVISIÓN DEL VIAJE (menú ⋯ de la escapada, y aviso arriba en la ficha si hay
// algo importante): repasa todo lo apuntado en busca de fallos, antes de salir
// y durante el viaje. Por ejemplo:
//  · Noches sin alojamiento, dos alojamientos a la vez, fechas que no cuadran.
//  · Escalas muy justas o con cambio de aeropuerto, vuelos sin vuelta.
//  · Planes que chocan con un vuelo, que son antes de llegar o después de iros,
//    dos planes a la vez, o a una hora en la que el sitio está cerrado.
//  · Lluvia en días con planes al aire libre, planes al aire libre de noche,
//    festivos con planes.
//  · Horas con las maletas a cuestas (llegar antes del check-in o vuelo tarde
//    después del check-out) y llegadas de madrugada.
//  · Tarjetas de embarque sin guardar, la app que caduca en pleno viaje…
// Todo se calcula en el iPhone con lo que ya hay. Cada aviso se puede ignorar
// (se recuerda en este iPhone).
// ============================================================================

enum NivelRevision: Int, CaseIterable, Identifiable {
    case importante = 0
    case revisar = 1
    case info = 2

    var id: Int { rawValue }

    var titulo: String {
        switch self {
        case .importante: return "Importante"
        case .revisar: return "Para revisar"
        case .info: return "Para que lo sepáis"
        }
    }

    var color: Color {
        switch self {
        case .importante: return .red
        case .revisar: return Tema.ambar
        case .info: return Tema.marino
        }
    }

    var simbolo: String {
        switch self {
        case .importante: return "exclamationmark.octagon.fill"
        case .revisar: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
}

/// Botón de un aviso: abre el formulario que lo arregla.
struct AccionRevision {
    let titulo: String
    let hoja: HojaDetalle
}

struct PuntoRevision: Identifiable {
    let id: String                  // estable: sirve para ignorarlo
    let nivel: NivelRevision
    let icono: String
    let titulo: String
    let detalle: String
    var accion: AccionRevision? = nil
}

struct ResultadoRevision {
    var puntos: [PuntoRevision] = []
    var correctos: [String] = []    // lo que se ha comprobado y está bien
}

/// Avisos ignorados (en este iPhone): "idEscapada|idAviso", uno por línea.
enum RevisionGuardada {
    static let claveAjuste = "escapadas_revision_ignorados_v1"

    static func conjunto(_ texto: String) -> Set<String> {
        Set(texto.split(separator: "\n").map(String.init))
    }

    static func clave(_ p: PuntoRevision, _ escapadaId: String) -> String {
        "\(escapadaId)|\(p.id)"
    }
}

/// Un vuelo o tren, con las horas "de reloj" (la hora local de cada aeropuerto o estación,
/// como en el billete) para compararlas con las de los planes y el alojamiento.
private struct TransporteRevision {
    let id: String
    let nombre: String              // "vuelo MAD → LIS"
    let tituloBillete: String       // el mismo título que en Reservas
    let esVuelo: Bool
    let trayecto: String            // Ida, Vuelta, Escala
    let origen: String
    let destino: String
    let salida: Date                // hora de reloj (local)
    let llegada: Date
    let salidaReal: Date            // instantes reales (para las escalas)
    let llegadaReal: Date
    let hoja: HojaDetalle
}

/// Un plan o una entrada con hora fija (hora «de reloj»: en un viaje con zona, la de allí
/// puesta en el reloj del iPhone, como las de los vuelos y trenes de la revisión).
private struct ElementoConHora {
    let id: String
    let nombre: String
    let hora: Date
    let dia: Int
    let hoja: HojaDetalle

    var textoHora: String { hora.formatted(date: .omitted, time: .shortened) }
}

/// "45 min", "1 h 20 min", "9 h".
private func textoMinutos(_ m: Int) -> String {
    if m < 60 { return "\(m) min" }
    let horas = m / 60
    let resto = m % 60
    return resto == 0 ? "\(horas) h" : "\(horas) h \(resto) min"
}

/// "3, 4 y 5"
private func textoLista(_ lista: [String]) -> String {
    guard lista.count > 1, let ultimo = lista.last else { return lista.first ?? "" }
    return lista.dropLast().joined(separator: ", ") + " y " + ultimo
}

extension Almacen {
    /// Repasa el viaje y devuelve lo que conviene revisar (y lo que está bien).
    func revisar(_ e: Escapada) -> ResultadoRevision {
        var r = ResultadoRevision()
        let cal = Calendar.current
        let ahora = Date()
        let inicio = e.fechaInicio.inicioDelDia
        let ultimoDia = e.fechaFin.inicioDelDia
        let finExclusivo = ultimoDia.sumando(dias: 1)

        func dia(_ f: Date) -> String { f.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        func hora(_ f: Date) -> String { f.formatted(date: .omitted, time: .shortened) }
        func punto(_ id: String, _ nivel: NivelRevision, _ icono: String, _ titulo: String, _ detalle: String,
                   _ accion: AccionRevision? = nil) {
            r.puntos.append(PuntoRevision(id: id, nivel: nivel, icono: icono, titulo: titulo, detalle: detalle, accion: accion))
        }
        func nombreAloj(_ h: Alojamiento) -> String { h.nombre.recortado.isEmpty ? "el alojamiento" : h.nombre }

        let vuelos = vuelosDe(e.id)
        let trenes = trenesDe(e.id)
        let actividades = actividadesDe(e.id)
        // Todo se repasa con horas «de reloj» (como se ven): en un viaje con zona, los
        // alojamientos y las entradas van en copias con la hora de allí (ZonaHoraria.swift), y
        // sus formularios se abren con la reserva tal como está guardada.
        let alojamientosGuardados = alojamientosDe(e.id)
        let entradasGuardadas = capacidades.entradas ? entradasDe(e.id) : []     // Capacidades.swift
        let alojamientos = alojamientosGuardados.map { e.enReloj($0) }
        let entradas = entradasGuardadas.map { e.enReloj($0) }
        func hojaAloj(_ h: Alojamiento) -> HojaDetalle {
            .alojamiento(alojamientosGuardados.first { $0.id == h.id } ?? h)
        }
        func hojaEntrada(_ en: Entrada) -> HojaDetalle {
            .entrada(entradasGuardadas.first { $0.id == en.id } ?? en)
        }

        // ------------------------------------------------------------------
        // Vuelos y trenes
        // ------------------------------------------------------------------
        var transportes: [TransporteRevision] = []
        for v in vuelos {
            transportes.append(TransporteRevision(
                id: v.id,
                nombre: "vuelo \(v.origen) → \(v.destino)",
                tituloBillete: "Vuelo \(v.origen) → \(v.destino)",
                esVuelo: true,
                trayecto: v.trayecto,
                origen: v.origen.uppercased(),
                destino: v.destino.uppercased(),
                salida: v.fechaHoraSalida.mismaHoraDeReloj(de: v.zonaDeSalida, a: .current),
                llegada: v.fechaHoraLlegada.mismaHoraDeReloj(de: v.zonaDeLlegada, a: .current),
                salidaReal: v.fechaHoraSalida,
                llegadaReal: v.fechaHoraLlegada,
                hoja: .vuelo(v)
            ))
        }
        for t in trenes {
            transportes.append(TransporteRevision(
                id: t.id,
                nombre: "tren \(t.estacionOrigen) → \(t.estacionDestino)",
                tituloBillete: "Tren \(t.estacionOrigen) → \(t.estacionDestino)",
                esVuelo: false,
                trayecto: t.trayecto,
                origen: t.estacionOrigen.uppercased(),
                destino: t.estacionDestino.uppercased(),
                // De reloj, como los vuelos: en un viaje con zona, la hora de allí.
                salida: e.horaParaSelector(t.fechaHoraSalida),
                llegada: e.horaParaSelector(t.fechaHoraLlegada),
                salidaReal: t.fechaHoraSalida,
                llegadaReal: t.fechaHoraLlegada,
                hoja: .tren(t)
            ))
        }
        transportes.sort { $0.salidaReal < $1.salidaReal }
        // Los que tienen las horas bien (llegan después de salir).
        let validos = transportes.filter { $0.llegadaReal > $0.salidaReal }

        for t in transportes where t.llegadaReal <= t.salidaReal {
            punto("horas-\(t.id)", .importante, "⏰", "Revisad las horas del \(t.nombre)",
                  "Según lo apuntado llega antes de salir (\(hora(t.salida)) → \(hora(t.llegada))). Puede que esté mal el día o la hora.",
                  AccionRevision(titulo: "Revisar", hoja: t.hoja))
        }

        for t in transportes {
            let d = t.salida.inicioDelDia
            if d < inicio.sumando(dias: -1) || d > ultimoDia.sumando(dias: 1) {
                punto("fuera-\(t.id)", .importante, "📅", "El \(t.nombre) no cae en las fechas del viaje",
                      "Sale el \(dia(t.salida)) y el viaje es del \(dia(inicio)) al \(dia(ultimoDia)).",
                      AccionRevision(titulo: "Revisar", hoja: t.hoja))
            }
        }

        if e.tieneVuelos && vuelos.isEmpty {
            punto("sinvuelos", .revisar, "✈️", "No hay vuelos apuntados",
                  "Marcasteis que vais en avión. Con los vuelos apuntados tenéis avisos, el estado del vuelo y la tarjeta de embarque a mano.",
                  AccionRevision(titulo: "Añadir vuelo", hoja: .vuelo(nil)))
        }
        if e.tieneTrenes && trenes.isEmpty {
            punto("sintrenes", .revisar, "🚆", "No hay trenes apuntados",
                  "Marcasteis que vais en tren. Apuntadlos para tener los avisos y el billete a mano.",
                  AccionRevision(titulo: "Añadir tren", hoja: .tren(nil)))
        }
        if !transportes.isEmpty {
            let hayIda = transportes.contains { $0.trayecto == "Ida" }
            let hayVuelta = transportes.contains { $0.trayecto == "Vuelta" }
            if hayIda && !hayVuelta && e.totalDias > 1 {
                let enAvion = !vuelos.isEmpty
                punto("sinvuelta", .revisar, "↩️", "No hay vuelta apuntada",
                      "¿Volvéis en coche o falta añadir el \(enAvion ? "vuelo" : "tren") de vuelta?",
                      AccionRevision(titulo: enAvion ? "Añadir vuelo" : "Añadir tren", hoja: enAvion ? .vuelo(nil) : .tren(nil)))
            } else if hayIda && hayVuelta {
                r.correctos.append("Ida y vuelta apuntadas")
            }
        }

        // Escalas: dos vuelos seguidos del mismo trayecto (no la ida y la vuelta).
        let soloVuelos = validos.filter { $0.esVuelo }
        if soloVuelos.count >= 2 {
            for i in 0..<(soloVuelos.count - 1) {
                let a = soloVuelos[i]
                let b = soloVuelos[i + 1]
                if (a.trayecto == "Ida" && b.trayecto == "Vuelta") || (a.trayecto == "Vuelta" && b.trayecto == "Ida") { continue }
                if !b.destino.isEmpty && b.destino == a.origen { continue }        // vuelve al punto de partida
                let minutos = Int(b.salidaReal.timeIntervalSince(a.llegadaReal) / 60)
                if minutos >= 24 * 60 { continue }
                if minutos < 0 {
                    punto("escala-\(a.id)-\(b.id)", .importante, "🛫", "El \(b.nombre) sale antes de que llegue el anterior",
                          "El \(a.nombre) llega a las \(hora(a.llegada)) y el siguiente sale a las \(hora(b.salida)).",
                          AccionRevision(titulo: "Revisar", hoja: b.hoja))
                } else if !a.destino.isEmpty && !b.origen.isEmpty && a.destino != b.origen {
                    punto("aeropuerto-\(a.id)-\(b.id)", .importante, "🧭", "Cambiáis de aeropuerto",
                          "Llegáis a \(a.destino) y el siguiente vuelo sale de \(b.origen) \(textoMinutos(minutos)) después. Calculad bien el traslado.")
                } else if minutos < 60 {
                    punto("escala-\(a.id)-\(b.id)", .importante, "⏱️", "Escala muy justa en \(a.destino)",
                          "Solo \(textoMinutos(minutos)) entre vuelos. Si son reservas separadas, nadie os espera si el primero se retrasa.")
                } else if minutos > 8 * 60 {
                    punto("escala-\(a.id)-\(b.id)", .info, "🛋️", "Escala larga en \(a.destino)",
                          "\(textoMinutos(minutos)) entre vuelos: mirad si os da para salir del aeropuerto.")
                }
            }
        }

        // ------------------------------------------------------------------
        // Alojamiento
        // ------------------------------------------------------------------
        if e.totalDias >= 2 {
            var sinCama: [Date] = []
            for n in 0..<(e.totalDias - 1) {
                let noche = inicio.sumando(dias: n)
                let cubierta = alojamientos.contains { h in
                    h.entrada.inicioDelDia <= noche && h.salida.inicioDelDia > noche
                }
                if !cubierta { sinCama.append(noche) }
            }
            if sinCama.isEmpty {
                if !alojamientos.isEmpty {
                    r.correctos.append(e.totalDias == 2 ? "Alojamiento para la noche" : "Alojamiento para las \(e.totalDias - 1) noches")
                }
            } else if alojamientos.isEmpty {
                punto("sinalojamiento", .importante, "🛏️", "No hay alojamiento apuntado",
                      "Son \(e.totalDias - 1) \(e.totalDias == 2 ? "noche" : "noches"). Si dormís en casa de alguien, ignorad este aviso.",
                      AccionRevision(titulo: "Añadir alojamiento", hoja: .alojamiento(nil)))
            } else {
                // "la noche del vie 12 dic" / "del 12 al 14 dic (3 noches)"
                var grupos: [[Date]] = []
                for n in sinCama {
                    if let ultima = grupos.last?.last, cal.isDate(ultima.sumando(dias: 1), inSameDayAs: n) {
                        grupos[grupos.count - 1].append(n)
                    } else {
                        grupos.append([n])
                    }
                }
                let texto = grupos.map { g -> String in
                    guard let primera = g.first, let ultima = g.last else { return "" }
                    return g.count == 1 ? "la noche del \(dia(primera))" : "del \(dia(primera)) al \(dia(ultima)) (\(g.count) noches)"
                }.joined(separator: "; ")
                let clave = sinCama.map { String(Int($0.timeIntervalSince1970 / 86_400)) }.joined(separator: ",")
                punto("noches-\(clave)", .importante, "🛏️",
                      sinCama.count == 1 ? "Una noche sin alojamiento" : "\(sinCama.count) noches sin alojamiento",
                      "Falta dónde dormir \(texto).",
                      AccionRevision(titulo: "Añadir alojamiento", hoja: .alojamiento(nil)))
            }
        }

        if alojamientos.count >= 2 {
            for i in 0..<(alojamientos.count - 1) {
                for j in (i + 1)..<alojamientos.count {
                    let a = alojamientos[i]
                    let b = alojamientos[j]
                    let desde = max(a.entrada.inicioDelDia, b.entrada.inicioDelDia)
                    let hasta = min(a.salida.inicioDelDia, b.salida.inicioDelDia)
                    let noches = cal.dateComponents([.day], from: desde, to: hasta).day ?? 0
                    if noches > 0 {
                        punto("solape-\(a.id)-\(b.id)", .importante, "🛏️", "Dos alojamientos a la vez",
                              "\(nombreAloj(a)) y \(nombreAloj(b)) coinciden \(noches == 1 ? "la noche del \(dia(desde))" : "\(noches) noches desde el \(dia(desde))"). ¿Es a propósito o sobra una reserva?",
                              AccionRevision(titulo: "Ver \(nombreAloj(b))", hoja: hojaAloj(b)))
                    }
                }
            }
        }

        for h in alojamientos {
            if h.salida <= h.entrada {
                punto("alojhoras-\(h.id)", .importante, "🛏️", "Revisad las fechas de \(nombreAloj(h))",
                      "La salida (\(dia(h.salida))) es antes que la entrada (\(dia(h.entrada))).",
                      AccionRevision(titulo: "Revisar", hoja: hojaAloj(h)))
            } else if h.entrada.inicioDelDia < inicio.sumando(dias: -1) || h.salida.inicioDelDia > finExclusivo {
                punto("alojfuera-\(h.id)", .revisar, "📅", "\(nombreAloj(h)) no cuadra con las fechas",
                      "Es del \(dia(h.entrada)) al \(dia(h.salida)) y el viaje, del \(dia(inicio)) al \(dia(ultimoDia)).",
                      AccionRevision(titulo: "Revisar", hoja: hojaAloj(h)))
            }

            // Llegada: el último trayecto que llega el día de la entrada.
            let llegadas = validos.filter { cal.isDate($0.llegada, inSameDayAs: h.entrada) }
            if let t = llegadas.max(by: { $0.llegada < $1.llegada }) {
                let minutosAntes = Int(h.entrada.timeIntervalSince(t.llegada) / 60)
                let horaLlegada = cal.component(.hour, from: t.llegada)
                if cal.component(.hour, from: h.entrada) > 0 && minutosAntes >= 180 {
                    punto("consigna-in-\(h.id)", .revisar, "🧳", "Llegáis \(textoMinutos(minutosAntes)) antes de la entrada",
                          "El \(t.nombre) llega a las \(hora(t.llegada)) y la entrada en \(nombreAloj(h)) es a las \(hora(h.entrada)). Preguntad si os guardan las maletas o buscad una consigna.")
                }
                if horaLlegada >= 22 || horaLlegada < 5 {
                    punto("tarde-\(h.id)", .revisar, "🌙", "Llegáis tarde a \(nombreAloj(h))",
                          "El \(t.nombre) llega a las \(hora(t.llegada)). Avisad al alojamiento de la hora: muchos cierran la recepción por la noche.")
                }
            }

            // Salida: el primer trayecto que sale el día del check-out, después de dejarlo.
            let salidas = validos.filter { cal.isDate($0.salida, inSameDayAs: h.salida) && $0.salida >= h.salida }
            if let t = salidas.min(by: { $0.salida < $1.salida }), cal.component(.hour, from: h.salida) > 0 {
                let minutos = Int(t.salida.timeIntervalSince(h.salida) / 60)
                if minutos >= 240 {
                    punto("consigna-out-\(h.id)", .info, "🧳", "\(textoMinutos(minutos)) entre el check-out y el \(t.esVuelo ? "vuelo" : "tren")",
                          "Dejáis \(nombreAloj(h)) a las \(hora(h.salida)) y el \(t.nombre) sale a las \(hora(t.salida)). Preguntad si os guardan las maletas para aprovechar el día.")
                }
            }
        }

        // ------------------------------------------------------------------
        // Planes y entradas con hora
        // ------------------------------------------------------------------
        // Con la hora de reloj (la de allí en un viaje con zona), como los vuelos y los trenes:
        // así un plan a las 7:00 de allí no sale «antes de que lleguéis» por mirarlo con otra hora.
        var conHora: [ElementoConHora] = []
        for a in actividades where !a.todoElDia && !a.completada {
            guard let h = a.hora else { continue }
            conHora.append(ElementoConHora(id: a.id, nombre: a.nombreSitio,
                                           hora: e.fechaParaDia(a.dia).combinando(horaDe: e.horaParaSelector(h)),
                                           dia: a.dia, hoja: .horaPlan(a)))
        }
        for en in entradas where en.conFecha && en.conHora {
            guard let d = e.diaDelViaje(para: en.fecha) else { continue }
            if actividades.contains(where: { $0.dia == d && Entrada.mismoSitio($0.nombreSitio, en.nombre) }) { continue }
            conHora.append(ElementoConHora(id: en.id, nombre: en.nombreVisible, hora: en.fecha, dia: d, hoja: hojaEntrada(en)))
        }

        // Choques con vuelos y trenes (un aviso por plan como mucho).
        var avisados: Set<String> = []
        for t in validos {
            let margenAntes: TimeInterval = t.esVuelo ? 150 * 60 : 40 * 60
            let desde = t.salida.addingTimeInterval(-margenAntes)
            let hasta = t.llegada.addingTimeInterval(30 * 60)
            for p in conHora where !avisados.contains(p.id) {
                if p.hora >= desde && p.hora <= hasta {
                    avisados.insert(p.id)
                    punto("choque-\(p.id)-\(t.id)", .importante, "⚠️", "«\(p.nombre)» choca con el \(t.nombre)",
                          "El plan es a las \(hora(p.hora)) y el \(t.esVuelo ? "vuelo" : "tren") sale a las \(hora(t.salida)) y llega a las \(hora(t.llegada))\(t.esVuelo ? " (hay que estar en el aeropuerto unas 2 h antes)" : "").",
                          AccionRevision(titulo: "Cambiar la hora", hoja: p.hoja))
                } else if t.trayecto == "Ida" && cal.isDate(p.hora, inSameDayAs: t.llegada) && p.hora < t.llegada {
                    avisados.insert(p.id)
                    punto("antes-\(p.id)-\(t.id)", .revisar, "🛬", "«\(p.nombre)» es antes de que lleguéis",
                          "El plan es a las \(hora(p.hora)) y el \(t.nombre) llega a las \(hora(t.llegada)).",
                          AccionRevision(titulo: "Cambiar la hora", hoja: p.hoja))
                } else if t.trayecto == "Vuelta" && cal.isDate(p.hora, inSameDayAs: t.salida) && p.hora > t.llegada {
                    avisados.insert(p.id)
                    punto("despues-\(p.id)-\(t.id)", .revisar, "🛫", "«\(p.nombre)» es después de que os vayáis",
                          "El plan es a las \(hora(p.hora)) y el \(t.nombre) sale a las \(hora(t.salida)).",
                          AccionRevision(titulo: "Cambiar la hora", hoja: p.hoja))
                }
            }
        }

        // Dos planes casi a la vez el mismo día.
        var aLaVez = 0
        let porDia = Dictionary(grouping: conHora, by: { $0.dia })
        for d in porDia.keys.sorted() {
            let ordenada = (porDia[d] ?? []).sorted { $0.hora < $1.hora }
            guard ordenada.count >= 2 else { continue }
            for i in 0..<(ordenada.count - 1) {
                let a = ordenada[i]
                let b = ordenada[i + 1]
                let minutos = Int(b.hora.timeIntervalSince(a.hora) / 60)
                if minutos < 30 && !Entrada.mismoSitio(a.nombre, b.nombre) {
                    aLaVez += 1
                    punto("vez-\(a.id)-\(b.id)", .revisar, "🔀", "Dos planes casi a la vez",
                          "Día \(d): «\(a.nombre)» a las \(a.textoHora) y «\(b.nombre)» a las \(b.textoHora).",
                          AccionRevision(titulo: "Cambiar la hora", hoja: b.hoja))
                }
            }
        }
        if !conHora.isEmpty && avisados.isEmpty && aLaVez == 0 {
            r.correctos.append("Sin choques de horario (\(conHora.count) \(conHora.count == 1 ? "plan" : "planes") con hora)")
        }

        // Horarios de apertura (OpenStreetMap, los que ya se conocen).
        let pais = e.paisCodigo.uppercased()
        var horariosVistos = 0
        var horariosMal = 0
        for a in actividades where !a.completada && a.latitud != nil {
            guard let h = ServicioHorarios.compartido.horario(de: a), !h.horario.isEmpty else { continue }
            horariosVistos += 1
            let fecha = e.fechaParaDia(a.dia)
            let festivo = ServicioFestivos.compartido.festivo(pais: pais, fecha: fecha) != nil
            switch HorarioOSM.estado(h.horario, fecha: fecha, esFestivo: festivo) {
            case .cerrado:
                horariosMal += 1
                punto("cerrado-\(a.id)-\(a.dia)", .importante, "🚪", "«\(a.nombreSitio)» está cerrado ese día",
                      "Día \(a.dia) (\(dia(fecha)))\(festivo ? ", que es festivo" : ""): según OpenStreetMap no abre (\(HorarioOSM.traducir(h.horario))). Movedlo a otro día.",
                      AccionRevision(titulo: "Cambiar de día", hoja: .horaPlan(a)))
            case .abierto(let tramos):
                guard let hp = a.hora, !a.todoElDia else { break }
                // La hora de reloj del plan (la de allí en un viaje con zona).
                let c = cal.dateComponents([.hour, .minute], from: e.horaParaSelector(hp))
                let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                let abierto = tramos.contains { $0.contains(m) || $0.contains(m + 1440) }
                if !abierto {
                    horariosMal += 1
                    punto("horario-\(a.id)-\(m)", .importante, "🚪", "«\(a.nombreSitio)» a esa hora está cerrado",
                          "Día \(a.dia) a las \(e.textoHora(hp)): \(HorarioOSM.textoAbierto(tramos).lowercased()) (según OpenStreetMap).",
                          AccionRevision(titulo: "Cambiar la hora", hoja: .horaPlan(a)))
                }
            case .desconocido:
                break
            }
        }
        if horariosVistos > 0 && horariosMal == 0 {
            r.correctos.append("Horarios de apertura (\(horariosVistos) \(horariosVistos == 1 ? "sitio" : "sitios"))")
        }

        // Tiempo y luz.
        if let lat = e.latitud, let lon = e.longitud {
            var diasConPrevision = 0
            var diasConLluvia = 0
            for d in 1...e.totalDias {
                let fecha = e.fechaParaDia(d)
                guard fecha >= ahora.inicioDelDia,
                      let p = ServicioTiempo.compartido.prevision(lat: lat, lon: lon, fecha: fecha) else { continue }
                diasConPrevision += 1
                guard Ambiente.lluvioso(p) else { continue }
                let exteriores = actividades.filter { $0.dia == d && !$0.completada && Ambiente.de($0) == Ambiente.exterior }
                guard !exteriores.isEmpty else { continue }
                diasConLluvia += 1
                let nombres = exteriores.prefix(3).map { "«\($0.nombreSitio)»" }.joined(separator: ", ")
                let probabilidad = p.probabilidadLluvia.map { ", \($0) % de lluvia" } ?? ""
                punto("lluvia-\(d)", .revisar, p.emoji, "Día \(d): \(p.descripcion.lowercased()) con planes al aire libre",
                      "\(dia(fecha))\(probabilidad): \(nombres). En el Plan de ese día tenéis el Plan B para cambiarlos.")
            }
            if diasConPrevision > 0 && diasConLluvia == 0 {
                r.correctos.append("Sin lluvia prevista en los planes al aire libre")
            }

            // Planes al aire libre después de anochecer (menos los que son de noche a propósito).
            let zona = ZonasDestino.compartido.zona(lat: lat, lon: lon) ?? .current
            let deNoche = ["atardecer", "noche", "nocturn", "estrella", "sunset", "fuegos", "luces", "concierto", "cena"]
            for a in actividades where !a.completada && !a.todoElDia && Ambiente.de(a) == Ambiente.exterior {
                guard let hp = a.hora else { continue }
                let n = HorarioOSM.normalizar(a.nombreSitio)
                if deNoche.contains(where: { n.contains($0) }) { continue }
                let fecha = e.fechaParaDia(a.dia)
                guard let sol = Sol.delDia(fecha, lat: lat, lon: lon) else { continue }
                let puesta = sol.puesta.mismaHoraDeReloj(de: zona, a: .current)
                let horaPlan = fecha.combinando(horaDe: e.horaParaSelector(hp))
                if horaPlan.timeIntervalSince(puesta) > 20 * 60 {
                    punto("noche-\(a.id)", .info, "🌙", "«\(a.nombreSitio)» será de noche",
                          "Día \(a.dia) a las \(hora(horaPlan)), y anochece a las \(hora(puesta)). Si es al aire libre, igual conviene antes.",
                          AccionRevision(titulo: "Cambiar la hora", hoja: .horaPlan(a)))
                }
            }
        } else {
            punto("sincoordenadas", .info, "📍", "El destino no está situado en el mapa",
                  "Editad la escapada y elegid el destino de la lista: así tendréis el tiempo, la hora local, el mapa del día y los horarios.",
                  AccionRevision(titulo: "Editar escapada", hoja: .editar))
        }

        // Festivos con planes.
        for item in ServicioFestivos.compartido.festivosDelViaje(e) {
            let d = item.dia
            let tienePlanes = actividades.contains { $0.dia == d }
                || entradas.contains { $0.conFecha && e.diaDelViaje(para: $0.fecha) == d }
            guard tienePlanes else { continue }
            punto("festivo-\(d)", .info, "🎉", "Día \(d) es festivo en \(Paises.nombre(pais))",
                  "\(item.festivo.nombre) (\(item.festivo.localName))\(item.festivo.regional ? ", solo en algunas regiones" : ""). Muchos museos y tiendas cierran o cambian de horario: comprobad los planes de ese día.")
        }

        // Días sin nada (sin contar el primero y el último, que suelen ser de viaje).
        if e.totalDias >= 3 && !actividades.isEmpty {
            let vacios = (2...(e.totalDias - 1)).filter { d in
                !actividades.contains { $0.dia == d }
                    && !entradas.contains { $0.conFecha && e.diaDelViaje(para: $0.fecha) == d }
            }
            if !vacios.isEmpty {
                punto("vacios-\(vacios.map { String($0) }.joined(separator: ","))", .info, "🗓️",
                      vacios.count == 1 ? "Un día sin planes" : "\(vacios.count) días sin planes",
                      "\(vacios.count == 1 ? "El día" : "Los días") \(textoLista(vacios.map { String($0) })) no \(vacios.count == 1 ? "tiene" : "tienen") nada apuntado. ¿Días libres o falta organizarlos?")
            }
        }

        // Entradas sin día o fuera del viaje.
        for en in entradas {
            if !en.conFecha {
                punto("entradasindia-\(en.id)", .info, en.tipoEntrada.emoji, "«\(en.nombreVisible)» no tiene día",
                      "Ponedle día (y hora si la tiene) para que salga en el Plan y os avise antes.",
                      AccionRevision(titulo: "Ponerle día", hoja: hojaEntrada(en)))
            } else if e.diaDelViaje(para: en.fecha) == nil {
                punto("entradafuera-\(en.id)", .importante, en.tipoEntrada.emoji, "«\(en.nombreVisible)» es fuera del viaje",
                      "La entrada es del \(dia(en.fecha)) y el viaje, del \(dia(inicio)) al \(dia(ultimoDia)).",
                      AccionRevision(titulo: "Revisar", hoja: hojaEntrada(en)))
            }
        }

        // ------------------------------------------------------------------
        // Billetes, preparativos y dinero
        // ------------------------------------------------------------------
        var conBillete = 0
        for t in validos {
            let falta = t.salidaReal.timeIntervalSince(ahora)
            guard falta > -3600 && falta < 72 * 3600 else { continue }
            if billetesDe(reserva: t.id).isEmpty {
                punto("billete-\(t.id)", .revisar, "🎫",
                      t.esVuelo ? "Sin tarjeta de embarque del \(t.nombre)" : "Sin billete del \(t.nombre)",
                      t.esVuelo
                        ? "Sale el \(dia(t.salida)) a las \(hora(t.salida)). Haced el check-in online y guardad aquí la tarjeta para tenerla sin conexión."
                        : "Sale el \(dia(t.salida)) a las \(hora(t.salida)). Guardad aquí el billete para tenerlo sin conexión.",
                      AccionRevision(titulo: t.esVuelo ? "Añadir tarjeta" : "Añadir billete",
                                     hoja: .billetes(reservaId: t.id, titulo: t.tituloBillete)))
            } else {
                conBillete += 1
            }
        }
        if conBillete > 0 {
            r.correctos.append("Billetes de los próximos trayectos guardados")
        }

        for v in vuelos where v.numeroVuelo.recortado.isEmpty && v.fechaHoraSalida > ahora {
            punto("numvuelo-\(v.id)", .info, "✈️", "Falta el número del vuelo \(v.origen) → \(v.destino)",
                  "Con él, el día del vuelo la app os avisa de retrasos y de la puerta.",
                  AccionRevision(titulo: "Añadirlo", hoja: .vuelo(v)))
        }

        if !e.haEmpezado {
            let lista = checklistDe(e.id)
            let pendientes = lista.filter { !$0.completado }
            if e.diasHastaInicio <= 3 && !pendientes.isEmpty {
                let ejemplos = pendientes.prefix(4).map { $0.texto }.joined(separator: ", ")
                punto("maleta", .revisar, "🧳",
                      "Quedan \(pendientes.count) \(pendientes.count == 1 ? "cosa" : "cosas") en la checklist",
                      ejemplos + (pendientes.count > 4 ? "…" : ""))
            } else if e.diasHastaInicio <= 7 && lista.isEmpty {
                punto("maletavacia", .info, "🧳", "La checklist está vacía",
                      "En la pestaña Lista tenéis la maleta sugerida según el tiempo y el destino.")
            } else if !lista.isEmpty && pendientes.isEmpty {
                r.correctos.append("Checklist completa")
            }
        }

        if e.tienePresupuesto && capacidades.presupuesto {        // Capacidades.swift
            let total = totalGastado(e.id)
            if total > e.presupuesto {
                punto("presupuesto", .revisar, "💶", "Os habéis pasado del presupuesto",
                      "Lleváis \(total.formatoDivisa()) de \(e.presupuesto.formatoDivisa()) (\((total - e.presupuesto).formatoDivisa()) de más).")
            } else {
                r.correctos.append("Dentro del presupuesto (\(total.formatoDivisa()) de \(e.presupuesto.formatoDivisa()))")
            }
        }

        let faltanRegalos = regalosDe(e.id).filter { !$0.comprado }
        if !faltanRegalos.isEmpty, let hoy = e.diaDeHoy, hoy >= e.totalDias - 1 {
            punto("regalos-\(hoy)", .info, "🎁",
                  "Quedan \(faltanRegalos.count) \(faltanRegalos.count == 1 ? "regalo" : "regalos") por comprar",
                  "Para \(Regalos.textoPersonas(faltanRegalos)). En «¿Y ahora qué?» os salen tiendas de recuerdos cerca.")
        }

        // La app (firma gratuita de 7 días, CaducidadFirma.swift).
        if let caduca = FirmaApp.caducidad, caduca > ahora, !e.yaVivida {
            if caduca >= inicio && caduca < finExclusivo {
                punto("firma", .importante, "📲", "La app caduca en pleno viaje",
                      "Caduca \(FirmaApp.textoCuando(caduca)). \(e.haEmpezado ? "Si podéis, reinstaladla antes con Sideloadly, encima de la que tenéis." : "Reinstaladla con Sideloadly justo antes de salir, encima de la que tenéis: así os dura 7 días.")")
            } else if caduca < inicio {
                if e.diasHastaInicio <= 10 {
                    punto("firma", .info, "📲", "Reinstalad la app justo antes de salir",
                          "Ahora caduca \(FirmaApp.textoCuando(caduca)), antes del viaje. Cuanto más cerca de la salida la reinstaléis, más días del viaje cubrirá.")
                }
            } else {
                r.correctos.append("La app no caduca durante el viaje")
            }
            if e.totalDias > 7 && !e.haEmpezado {
                punto("firma7", .info, "📲", "El viaje dura más de 7 días",
                      "Con el Apple ID gratuito la app caducará en algún momento del viaje. Tened a mano el Itinerario (menú ⋯) y los eventos del Calendario como plan B.")
            }
        }

        // Coche de alquiler (CocheAlquiler.swift).
        let delCoche = revisarCoches(e)
        r.puntos += delCoche.puntos
        r.correctos += delCoche.correctos

        // Zonas prohibidas para el coche, viñetas y peajes (ZonasTrafico.swift).
        let deZonas = revisarZonasTrafico(e)
        r.puntos += deZonas.puntos
        r.correctos += deZonas.correctos

        return r
    }
}

// ============================================================================
// AVISO EN LA FICHA (solo si hay algo importante, y cerca del viaje)
// ============================================================================

struct TarjetaRevision: View {
    @Environment(Almacen.self) var almacen
    @ObservedObject private var horarios = ServicioHorarios.compartido
    @ObservedObject private var tiempo = ServicioTiempo.compartido
    @ObservedObject private var zonasTrafico = ZonasTrafico.compartido      // ZTL y ZBE (ZonasTrafico.swift)
    @AppStorage(RevisionGuardada.claveAjuste) private var ignoradosTexto = ""

    let escapada: Escapada
    let abrir: () -> Void

    var body: some View {
        // Antes de un mes no hace falta agobiar: está en el menú ⋯ para quien quiera.
        if escapada.haEmpezado || escapada.diasHastaInicio <= 30 {
            let ignorados = RevisionGuardada.conjunto(ignoradosTexto)
            let importantes = almacen.revisar(escapada).puntos.filter {
                $0.nivel == .importante && !ignorados.contains(RevisionGuardada.clave($0, escapada.id))
            }
            if !importantes.isEmpty {
                Section {
                    Button(action: abrir) {
                        HStack(spacing: 12) {
                            Image(systemName: NivelRevision.importante.simbolo)
                                .font(.title2)
                                .foregroundStyle(.red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(importantes.count == 1 ? "1 cosa importante que revisar" : "\(importantes.count) cosas importantes que revisar")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)
                                Text(importantes.prefix(2).map { $0.titulo }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(Tema.tintaSuave)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }
}

// ============================================================================
// VENTANA: REVISIÓN DEL VIAJE
// ============================================================================

struct RevisionViajeView: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var horarios = ServicioHorarios.compartido
    @ObservedObject private var tiempo = ServicioTiempo.compartido
    @ObservedObject private var festivos = ServicioFestivos.compartido
    @ObservedObject private var zonas = ZonasDestino.compartido
    @ObservedObject private var zonasTrafico = ZonasTrafico.compartido      // ZTL y ZBE (ZonasTrafico.swift)
    @AppStorage(RevisionGuardada.claveAjuste) private var ignoradosTexto = ""
    @State private var verIgnorados = false

    let escapada: Escapada
    /// Cierra esta ventana y abre el formulario que arregla el aviso.
    let abrir: (HojaDetalle) -> Void

    var body: some View {
        let resultado = almacen.revisar(escapada)
        let ignorados = RevisionGuardada.conjunto(ignoradosTexto)
        let visibles = resultado.puntos.filter { !ignorados.contains(RevisionGuardada.clave($0, escapada.id)) }
        let ocultos = resultado.puntos.filter { ignorados.contains(RevisionGuardada.clave($0, escapada.id)) }

        NavigationStack {
            List {
                Section {
                    resumen(visibles)
                }

                ForEach(NivelRevision.allCases) { nivel in
                    let delNivel = visibles.filter { $0.nivel == nivel }
                    if !delNivel.isEmpty {
                        Section {
                            ForEach(delNivel) { p in
                                fila(p, ignorado: false)
                            }
                        } header: {
                            Label(nivel.titulo, systemImage: nivel.simbolo)
                                .foregroundStyle(nivel.color)
                        }
                    }
                }

                if !resultado.correctos.isEmpty {
                    Section {
                        ForEach(resultado.correctos, id: \.self) { texto in
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Tema.salvia)
                                Text(texto)
                                    .font(.subheadline)
                            }
                        }
                    } header: {
                        CabeceraSeccion(titulo: "Comprobado y en orden")
                    }
                }

                if !ocultos.isEmpty {
                    Section {
                        DisclosureGroup("Ignorados (\(ocultos.count))", isExpanded: $verIgnorados) {
                            ForEach(ocultos) { p in
                                fila(p, ignorado: true)
                            }
                        }
                    } footer: {
                        Text("Lo ignorado solo se oculta en este iPhone.")
                    }
                }
            }
            .fondoPapel()
            .navigationTitle("Revisión del viaje")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .task { await cargarDatos() }
        }
    }

    @ViewBuilder
    private func resumen(_ visibles: [PuntoRevision]) -> some View {
        let importantes = visibles.filter { $0.nivel == .importante }.count
        let paraRevisar = visibles.filter { $0.nivel == .revisar }.count
        let info = visibles.filter { $0.nivel == .info }.count
        HStack(spacing: 14) {
            Text(importantes > 0 ? "🚨" : (paraRevisar > 0 ? "🧐" : "✅"))
                .letraEscalable(44)
            VStack(alignment: .leading, spacing: 3) {
                Text(importantes > 0
                     ? "\(importantes) \(importantes == 1 ? "cosa importante" : "cosas importantes")"
                     : (paraRevisar > 0 ? "Casi todo listo" : "¡Todo en orden!"))
                    .font(.titular(.headline))
                    .foregroundStyle(Tema.tinta)
                if escapada.yaVivida {
                    Text("Este viaje ya pasó: la revisión sirve sobre todo antes y durante el viaje.")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                } else if importantes + paraRevisar + info == 0 {
                    Text("He repasado reservas, horarios, planes, tiempo, billetes y presupuesto.")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                } else {
                    Text("\(paraRevisar) para revisar · \(info) para que lo sepáis")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func fila(_ p: PuntoRevision, ignorado: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(p.icono)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.titulo)
                        .font(.subheadline.weight(.semibold))
                    Text(p.detalle)
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
            HStack(spacing: 12) {
                if let accion = p.accion, !ignorado {
                    Button {
                        abrir(accion.hoja)
                    } label: {
                        Label(accion.titulo, systemImage: "arrow.right.circle.fill")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button {
                    cambiarIgnorado(p, ignorar: !ignorado)
                } label: {
                    Text(ignorado ? "Volver a mostrar" : "Ignorar")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
    }

    private func cambiarIgnorado(_ p: PuntoRevision, ignorar: Bool) {
        var conjunto = RevisionGuardada.conjunto(ignoradosTexto)
        let clave = RevisionGuardada.clave(p, escapada.id)
        if ignorar {
            conjunto.insert(clave)
        } else {
            conjunto.remove(clave)
        }
        withAnimation {
            ignoradosTexto = conjunto.sorted().joined(separator: "\n")
        }
    }

    /// Trae lo que haga falta para revisar bien: horarios de los planes, tiempo, festivos y zona.
    private func cargarDatos() async {
        for a in almacen.actividadesDe(escapada.id) where a.latitud != nil && !a.completada {
            horarios.pedir(a)
        }
        if let lat = escapada.latitud, let lon = escapada.longitud {
            await zonas.averiguar(lat: lat, lon: lon)
            await tiempo.cargar(lat: lat, lon: lon)
        }
        await festivos.cargar(para: escapada)
        // Si vais en coche: ZTL y zonas de bajas emisiones (ZonasTrafico.swift).
        await zonasTrafico.cargar(para: escapada, almacen: almacen)
    }
}
