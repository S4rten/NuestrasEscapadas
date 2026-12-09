import Foundation
import EventKit

// ============================================================================
// AÑADIR AL CALENDARIO DE iOS: la escapada (todo el viaje) + vuelos, trenes,
// check-in/out y planes con hora, y los planes de un día (PlanesSueltos.swift).
//
// La primera vez solo pide permiso para AÑADIR eventos (la app no puede leer tu
// calendario). Cada iPhone apunta qué eventos creó; si luego hay que cambiarlos
// («Volver a añadir», un plan editado) o quitarlos (al borrar un plan), iOS pide
// en ese momento el acceso completo, porque sin él no deja tocar ni los eventos
// que puso la propia app. Así nunca quedan duplicados.
// ============================================================================

enum ErrorCalendario: LocalizedError {
    case sinPermiso
    case sinPermisoParaCambiar

    var errorDescription: String? {
        switch self {
        case .sinPermiso:
            return "No hay permiso para añadir eventos. Actívalo en Ajustes de iOS › Escapadas › Calendarios."
        case .sinPermisoParaCambiar:
            return "Para cambiar o quitar lo que ya añadiste (y que no se duplique), la app necesita acceso completo al calendario. Actívalo en Ajustes de iOS › Escapadas › Calendarios › Acceso completo."
        }
    }
}

/// Un evento por crear.
struct EventoCalendario: Equatable {
    var titulo: String
    var inicio: Date
    var fin: Date
    var todoElDia = false
    var lugar = ""
    var notas = ""
    var alarmaMinutos: Int? = nil
}

/// Lo que se apunta en este iPhone de cada cosa añadida al calendario.
struct RegistroCalendario: Codable, Equatable {
    var ids: [String] = []
    var titulos: [String] = []
    var desde: Date
    var hasta: Date
    var firma = ""
    var anadido = Date()
}

/// Cómo ha ido: cuántos eventos se han puesto y cuántos viejos se han quitado.
struct ResultadoCalendario: Equatable {
    var anadidos = 0
    var quitados = 0
    var actualizado = false
}

@MainActor
enum Calendario {
    static let marca = "Añadido desde Nuestras Escapadas"

    private static func clave(_ escapadaId: String) -> String { "escapadas_calendario_\(escapadaId)" }
    private static func claveRegistro(_ clave: String) -> String { "\(clave)_registro" }

    // MARK: Registro

    static func registro(_ clave: String) -> RegistroCalendario? {
        guard let datos = UserDefaults.standard.data(forKey: claveRegistro(clave)) else { return nil }
        return try? JSONDecoder().decode(RegistroCalendario.self, from: datos)
    }

    private static func apuntar(_ registro: RegistroCalendario?, clave: String) {
        let d = UserDefaults.standard
        if let registro, let datos = try? JSONEncoder().encode(registro) {
            d.set(datos, forKey: claveRegistro(clave))
            d.set(registro.anadido, forKey: clave)
        } else {
            d.removeObject(forKey: claveRegistro(clave))
            d.removeObject(forKey: clave)
        }
    }

    /// Ya hay acceso completo (sin preguntar nada).
    static var accesoCompleto: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    // MARK: Poner, cambiar y quitar

    /// Pone los eventos. Si ya se habían añadido antes desde este iPhone, primero quita
    /// los viejos (pide acceso completo); si no lo dan, no añade nada para no duplicar.
    static func poner(_ eventos: [EventoCalendario], clave: String, firma: String = "",
                      rangoAntiguo: ClosedRange<Date>? = nil) async throws -> ResultadoCalendario {
        let store = EKEventStore()
        var anterior: RegistroCalendario? = registro(clave)
        if anterior == nil, let cuando = UserDefaults.standard.object(forKey: clave) as? Date,
           let rango = rangoAntiguo {
            // Añadido con una versión de antes (no apuntaba los eventos): se buscan
            // por título en las fechas del viaje.
            let titulos: [String] = eventos.map(\.titulo)
            anterior = RegistroCalendario(ids: [], titulos: titulos, desde: rango.lowerBound,
                                          hasta: rango.upperBound, anadido: cuando)
        }

        var resultado = ResultadoCalendario()
        if let anterior {
            guard try await store.requestFullAccessToEvents() else { throw ErrorCalendario.sinPermisoParaCambiar }
            resultado.quitados = try quitarEventos(anterior, en: store)
            resultado.actualizado = true
        } else {
            guard try await store.requestWriteOnlyAccessToEvents() else { throw ErrorCalendario.sinPermiso }
        }
        guard let calendario = store.defaultCalendarForNewEvents else { throw ErrorCalendario.sinPermiso }

        var creados: [EKEvent] = []
        for e in eventos {
            let evento = EKEvent(eventStore: store)
            evento.calendar = calendario
            evento.title = e.titulo
            evento.startDate = e.inicio
            evento.endDate = max(e.fin, e.inicio.addingTimeInterval(e.todoElDia ? 0 : 15 * 60))
            evento.isAllDay = e.todoElDia
            if !e.lugar.isEmpty { evento.location = e.lugar }
            evento.notes = [e.notas, marca].filter { !$0.isEmpty }.joined(separator: "\n\n")
            if let minutos = e.alarmaMinutos {
                evento.addAlarm(EKAlarm(relativeOffset: TimeInterval(-minutos * 60)))
            }
            try store.save(evento, span: .thisEvent, commit: false)
            creados.append(evento)
        }
        try store.commit()
        resultado.anadidos = creados.count

        let inicios = eventos.map(\.inicio) + eventos.map(\.fin)
        apuntar(RegistroCalendario(
            ids: creados.compactMap { $0.eventIdentifier },
            titulos: eventos.map(\.titulo),
            desde: inicios.min() ?? Date(),
            hasta: inicios.max() ?? Date(),
            firma: firma
        ), clave: clave)
        return resultado
    }

    /// Quita del calendario lo que se añadió con esta clave. Devuelve cuántos eventos quitó.
    @discardableResult
    static func quitar(clave: String) async throws -> Int {
        guard let anterior = registro(clave) else {
            apuntar(nil, clave: clave)
            return 0
        }
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw ErrorCalendario.sinPermisoParaCambiar }
        let n = try quitarEventos(anterior, en: store)
        try store.commit()
        apuntar(nil, clave: clave)
        return n
    }

    /// Deja de apuntar lo que se añadió con esta clave; los eventos se quedan en el calendario.
    static func olvidar(clave: String) {
        apuntar(nil, clave: clave)
    }

    /// Borra los eventos apuntados (sin confirmar el cambio: lo hace quien llama).
    /// Si no hay identificadores apuntados, los busca por título en sus fechas.
    private static func quitarEventos(_ registro: RegistroCalendario, en store: EKEventStore) throws -> Int {
        var quitados = 0
        for id in registro.ids {
            // Si ya no está (lo borrasteis a mano), no pasa nada.
            guard let evento = store.event(withIdentifier: id) else { continue }
            try store.remove(evento, span: .thisEvent, commit: false)
            quitados += 1
        }
        if registro.ids.isEmpty && !registro.titulos.isEmpty {
            let titulos = Set(registro.titulos)
            let desde = registro.desde.inicioDelDia.sumando(dias: -1)
            let hasta = registro.hasta.inicioDelDia.sumando(dias: 2)
            let busqueda = store.predicateForEvents(withStart: desde, end: hasta, calendars: nil)
            for evento in store.events(matching: busqueda) where titulos.contains(evento.title ?? "") {
                try store.remove(evento, span: .thisEvent, commit: false)
                quitados += 1
            }
        }
        return quitados
    }

    // MARK: Escapadas

    /// Cuándo se añadió esta escapada al calendario desde este iPhone.
    static func fechaAnadida(_ escapadaId: String) -> Date? {
        UserDefaults.standard.object(forKey: clave(escapadaId)) as? Date
    }

    /// Añade (o vuelve a añadir, cambiando los de antes) los eventos de la escapada.
    static func anadir(_ escapada: Escapada, almacen: Almacen) async throws -> ResultadoCalendario {
        let eventos = eventos(de: escapada, almacen: almacen)
        let rango = escapada.fechaInicio.inicioDelDia...max(escapada.fechaFin, escapada.fechaInicio).inicioDelDia
        return try await poner(eventos, clave: clave(escapada.id), rangoAntiguo: rango)
    }

    static func eventos(de escapada: Escapada, almacen: Almacen) -> [EventoCalendario] {
        var lista: [EventoCalendario] = []

        // El viaje entero
        lista.append(EventoCalendario(
            titulo: "\(escapada.icono) \(escapada.titulo)",
            inicio: escapada.fechaInicio.inicioDelDia,
            fin: escapada.fechaFin.inicioDelDia,
            todoElDia: true,
            lugar: escapada.destino
        ))

        for v in almacen.vuelosDe(escapada.id) {
            let detalle = [v.aerolinea, v.numeroVuelo, v.localizador.isEmpty ? "" : "Localizador: \(v.localizador)", v.terminalPuerta]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            lista.append(EventoCalendario(titulo: "✈️ \(v.origen) → \(v.destino)",
                                          inicio: v.fechaHoraSalida, fin: v.fechaHoraLlegada,
                                          lugar: v.origen, notas: detalle, alarmaMinutos: 180))
        }

        for t in almacen.trenesDe(escapada.id) {
            lista.append(EventoCalendario(titulo: "🚂 \(t.estacionOrigen) → \(t.estacionDestino)",
                                          inicio: t.fechaHoraSalida, fin: t.fechaHoraLlegada,
                                          lugar: t.estacionOrigen,
                                          notas: [t.operadora, t.localizador.isEmpty ? "" : "Localizador: \(t.localizador)"]
                                            .filter { !$0.isEmpty }.joined(separator: "\n"),
                                          alarmaMinutos: 60))
        }

        // Coche de alquiler (CocheAlquiler.swift): recogida (aviso 1 h antes) y devolución (2 h antes).
        for c in almacen.cochesDe(escapada.id) {
            let notas = [c.modelo, c.localizador.isEmpty ? "" : "Reserva: \(c.localizador)",
                         c.politica == .otra ? "" : "Combustible: \(c.politica.nombre)"]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            lista.append(EventoCalendario(titulo: "🚗 Recoger el coche: \(c.nombreVisible)",
                                          inicio: c.recogida, fin: c.recogida.addingTimeInterval(1800),
                                          lugar: c.lugarRecogida, notas: notas, alarmaMinutos: 60))
            lista.append(EventoCalendario(titulo: "🔑 Devolver el coche: \(c.nombreVisible)",
                                          inicio: c.devolucion, fin: c.devolucion.addingTimeInterval(1800),
                                          lugar: c.sitioDevolucion, notas: notas, alarmaMinutos: 120))
        }

        for h in almacen.alojamientosDe(escapada.id) {
            let nombre = h.nombre.isEmpty ? "Alojamiento" : h.nombre
            let notas = h.codigoReserva.isEmpty ? "" : "Reserva: \(h.codigoReserva)"
            lista.append(EventoCalendario(titulo: "🔑 Check-in: \(nombre)", inicio: h.entrada,
                                          fin: h.entrada.addingTimeInterval(3600), lugar: h.direccion, notas: notas))
            lista.append(EventoCalendario(titulo: "🧳 Check-out: \(nombre)", inicio: h.salida,
                                          fin: h.salida.addingTimeInterval(1800), lugar: h.direccion, notas: notas))
        }

        // Entradas y tours con día (con hora: aviso 1 h antes; sin hora: todo el día).
        for en in almacen.entradasDe(escapada.id) where en.conFecha {
            let titulo = "\(en.tipoEntrada.emoji) \(en.nombreVisible)"
            let notasEntrada = [en.tipoEntrada.nombre, en.localizador.isEmpty ? "" : "Ref.: \(en.localizador)", en.notas]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            if en.conHora {
                lista.append(EventoCalendario(titulo: titulo, inicio: en.fecha, fin: en.fecha.addingTimeInterval(2 * 3600),
                                              lugar: en.direccion, notas: notasEntrada, alarmaMinutos: 60))
            } else {
                let dia = escapada.horaParaSelector(en.fecha).inicioDelDia     // el día de allí (viaje con zona)
                lista.append(EventoCalendario(titulo: titulo, inicio: dia, fin: dia, todoElDia: true,
                                              lugar: en.direccion, notas: notasEntrada))
            }
        }

        for a in almacen.actividadesDe(escapada.id) {
            let dia = escapada.fechaParaDia(a.dia)
            if a.todoElDia {
                lista.append(EventoCalendario(titulo: "🌞 \(a.nombreSitio)", inicio: dia, fin: dia, todoElDia: true,
                                              lugar: "\(a.nombreSitio), \(escapada.destino)", notas: a.urlSitio))
            } else if let hora = a.hora {
                // Reuniones de empresa: hasta su hora de fin, en su lugar y con quién y notas.
                let fin = a.horaFin.flatMap { $0 > hora ? $0 : nil } ?? hora.addingTimeInterval(3600)
                let lugar = a.direccion.isEmpty ? "\(a.nombreSitio), \(escapada.destino)" : a.direccion
                let notas = [a.contacto.isEmpty ? "" : "Con: \(a.contacto)", a.notas, a.urlSitio]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                lista.append(EventoCalendario(titulo: "\(a.esReunion ? "💼" : "📍") \(a.nombreSitio)", inicio: hora, fin: fin,
                                              lugar: lugar, notas: notas,
                                              alarmaMinutos: 30))
            }
        }
        return lista
    }
}
