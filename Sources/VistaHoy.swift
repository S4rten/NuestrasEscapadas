import SwiftUI

// ============================================================================
// MODO "HOY", "CÓMO LLEGAR" Y VOTOS
//  · Almacen.eventos(de:dia:)  -> línea del tiempo de un día (Plan, Hoy e Inicio)
//  · SeccionAhora              -> lo siguiente que toca hoy (pestaña Plan)
//  · TarjetaHoy                -> resumen del día en curso (pantalla Próximas)
//  · BotonesVoto               -> 👍 / 👎 de cada uno en las ideas
// ============================================================================

/// Ruta desde donde estés hasta `destino`, en la app de mapas elegida en Ajustes
/// (Google Maps si no se ha cambiado).
func urlRuta(destino: String) -> URL? {
    let limpio = destino.recortado
    guard !limpio.isEmpty else { return nil }
    return LugarMapa(nombre: limpio).urlPreferida
}

extension Escapada {
    /// Día del viaje que es hoy (nil si hoy no estáis de viaje).
    var diaDeHoy: Int? { diaDelViaje(para: Date()) }
}

extension Almacen {
    /// Todo lo que pasa un día del viaje, ordenado por hora (lo que no tiene hora va al final).
    func eventos(de escapada: Escapada, dia: Int) -> [EventoLinea] {
        let calendario = Calendar.current
        let fecha = escapada.fechaParaDia(dia)
        var lista: [EventoLinea] = []
        // Viaje con zona: los planes y las reservas van con la hora de allí (ZonaHoraria.swift).
        let zonaViaje = escapada.zonaSiTiene
        /// ¿Cae ese día del viaje? (con la hora de allí, en un viaje con zona).
        func esDelDia(_ instante: Date) -> Bool {
            calendario.isDate(escapada.horaParaSelector(instante), inSameDayAs: fecha)
        }

        // El día del vuelo se cuenta en la hora local de su aeropuerto.
        for v in vuelosDe(escapada.id) where v.saleElDia(fecha) {
            var detalles = [v.aerolinea, v.numeroVuelo, v.terminalPuerta].filter { !$0.isEmpty }
            // En un viaje con zona, el vuelo ya sale con la hora de su aeropuerto (como todo lo demás).
            let conHoraLocal = zonaViaje != nil && !v.zonaSalida.isEmpty
            if !conHoraLocal && !v.zonaSalida.isEmpty && v.zonaSalida != TimeZone.current.identifier {
                detalles.append("sale \(v.horaSalidaLocal) hora local")
            }
            if let estado = ServicioEstadoVuelos.compartido.resumen(de: v) {
                detalles.insert(estado, at: 0)
            }
            lista.append(EventoLinea(
                id: "vuelo-\(v.id)",
                hora: v.fechaHoraSalida,
                titulo: "\(v.origen) → \(v.destino)",
                subtitulo: detalles.joined(separator: " · "),
                icono: "✈️",
                actividadId: nil,
                completada: false,
                enlace: urlDesdeTexto(v.urlReserva),
                zona: conHoraLocal ? v.zonaDeSalida : nil
            ))
        }

        for t in trenesDe(escapada.id) where esDelDia(t.fechaHoraSalida) {
            lista.append(EventoLinea(
                id: "tren-\(t.id)",
                hora: t.fechaHoraSalida,
                titulo: "\(t.estacionOrigen) → \(t.estacionDestino)",
                subtitulo: "\(t.operadora) · \(t.trayecto)",
                icono: "🚂",
                actividadId: nil,
                completada: false,
                enlace: urlDesdeTexto(t.urlReserva),
                ruta: urlRuta(destino: "Estación \(t.estacionOrigen)"),
                lugar: LugarMapa(nombre: "Estación \(t.estacionOrigen)"),
                zona: zonaViaje
            ))
        }

        // Coche de alquiler: recogida y devolución (CocheAlquiler.swift).
        lista += eventosCoche(de: escapada, fecha: fecha)

        for a in alojamientosDe(escapada.id) {
            let nombreAloj = a.nombre.isEmpty ? "Alojamiento" : a.nombre
            let destinoRuta = a.direccion.isEmpty
                ? (a.nombre.isEmpty ? "" : "\(a.nombre), \(escapada.destino)")
                : a.direccion
            if esDelDia(a.entrada) {
                lista.append(EventoLinea(
                    id: "entrada-\(a.id)",
                    hora: a.entrada,
                    titulo: "Check-in: \(nombreAloj)",
                    subtitulo: a.direccion,
                    icono: "🔑",
                    actividadId: nil,
                    completada: false,
                    enlace: urlDesdeTexto(a.urlReserva),
                    ruta: urlRuta(destino: destinoRuta),
                    lugar: destinoRuta.isEmpty ? nil : LugarMapa(nombre: destinoRuta),
                    zona: zonaViaje
                ))
            }
            if esDelDia(a.salida) {
                lista.append(EventoLinea(
                    id: "salida-\(a.id)",
                    hora: a.salida,
                    titulo: "Check-out: \(nombreAloj)",
                    subtitulo: a.direccion,
                    icono: "🧳",
                    actividadId: nil,
                    completada: false,
                    enlace: urlDesdeTexto(a.urlReserva),
                    zona: zonaViaje
                ))
            }
        }

        // Entradas y tours (Reservas › Entradas) de este día o con fecha abierta.
        let entradasDelDia = entradasDe(escapada.id).filter { en in
            !en.conFecha || esDelDia(en.fecha)
        }

        // Los planes del viaje se buscan una sola vez, y de paso los días de cada plan de varios días.
        let planesDelViaje = actividadesDe(escapada.id)
        var diasPorGrupo: [String: [Int]] = [:]
        for a in planesDelViaje where !a.grupoDias.isEmpty {
            diasPorGrupo[a.grupoDias, default: []].append(a.dia)
        }

        for actividad in planesDelViaje where actividad.dia == dia {
            // Con la posición exacta (si se eligió en el mapa) la ruta lleva justo al sitio.
            let lugar = LugarMapa(
                nombre: "\(actividad.nombreSitio), \(escapada.destino)",
                latitud: actividad.latitud,
                longitud: actividad.longitud
            )
            var subtitulo = actividad.todoElDia ? "Ocupa todo el día" : (actividad.hora == nil ? "Sin hora fija" : "Plan del día")
            // Plan de varios días: en qué días está (ej: "días 3 a 5").
            if !actividad.grupoDias.isEmpty,
               let dias = PlanVariosDias.textoDias(diasPorGrupo[actividad.grupoDias] ?? [actividad.dia]) {
                subtitulo += " · \(dias.lowercased())"
            }
            // Ya tenéis la entrada de ese sitio (está en Reservas › Entradas).
            if entradasDelDia.contains(where: { Entrada.mismoSitio($0.nombre, actividad.nombreSitio) }) {
                subtitulo += " · 🎟️ con entrada"
            }
            // Agenda de empresa: reunión con su contacto y notas (Empresa.swift).
            if actividad.esReunion { subtitulo = actividad.todoElDia ? "Reunión · todo el día" : "Reunión" }
            if actividad.horaFin != nil, let tramo = actividad.tramoHoras(en: escapada.zona) { subtitulo += " · \(tramo)" }
            if !actividad.contacto.isEmpty { subtitulo += " · 👤 \(actividad.contacto)" }
            if !actividad.notas.isEmpty { subtitulo += " · 📝 \(actividad.notas)" }
            lista.append(EventoLinea(
                id: "actividad-\(actividad.id)",
                hora: actividad.todoElDia ? nil : actividad.hora,
                titulo: actividad.nombreSitio,
                subtitulo: subtitulo,
                icono: actividad.esReunion ? "💼" : (actividad.todoElDia ? "🌞" : "📍"),
                actividadId: actividad.id,
                completada: actividad.completada,
                enlace: urlDesdeTexto(actividad.urlSitio),
                ruta: lugar.urlPreferida,
                todoElDia: actividad.todoElDia,
                lugar: lugar,
                // Viaje con zona: la hora del plan es la del destino (ZonaHoraria.swift).
                zona: escapada.zonaHoraria.isEmpty ? nil : escapada.zona
            ))
        }

        // Entradas y tours con día. Si ya hay un plan de ese sitio ese día, no se repite:
        // el plan lleva la marca «con entrada».
        for en in entradasDelDia where en.conFecha {
            let yaEnElPlan = planesDelViaje.contains { a in
                a.dia == dia && Entrada.mismoSitio(a.nombreSitio, en.nombre)
            }
            if yaEnElPlan { continue }
            let lugarEntrada = en.lugar(destino: escapada.destino)
            var detalles = [en.tipoEntrada.esTour ? "🎟️ Tour reservado" : "🎟️ Con entrada"]
            if !en.conHora { detalles.append("Sin hora fija") }
            lista.append(EventoLinea(
                id: "ticket-\(en.id)",
                hora: en.conHora ? en.fecha : nil,
                titulo: en.nombreVisible,
                subtitulo: detalles.joined(separator: " · "),
                icono: en.tipoEntrada.emoji,
                actividadId: nil,
                completada: false,
                enlace: urlDesdeTexto(en.urlReserva),
                ruta: lugarEntrada?.urlPreferida,
                lugar: lugarEntrada,
                zona: zonaViaje
            ))
        }

        // Los planes de todo el día van siempre arriba; el resto, por hora (de reloj: así un
        // plan de las 10:00 del destino va antes que un tren de las 11:00, se mire desde donde se mire).
        return lista.sorted { a, b in
            if a.todoElDia != b.todoElDia { return a.todoElDia }
            switch (a.horaParaOrdenar, b.horaParaOrdenar) {
            case let (x?, y?):
                return x < y
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return a.titulo < b.titulo
            }
        }
    }

    /// Lo que queda por hacer hoy: primero lo que tiene hora (desde hace 30 min), luego lo que no.
    func pendientesDeHoy(de escapada: Escapada) -> [EventoLinea] {
        guard let dia = escapada.diaDeHoy else { return [] }
        let limite = Date().addingTimeInterval(-30 * 60)
        return eventos(de: escapada, dia: dia).filter { evento in
            guard !evento.completada else { return false }
            if let hora = evento.hora { return hora >= limite }
            return true
        }
    }
}

// ============================================================================
// "AHORA" en la pestaña Plan (solo el día de hoy)
// ============================================================================

struct SeccionAhora: View {
    @Environment(Almacen.self) var almacen
    @ObservedObject private var estadosVuelos = ServicioEstadoVuelos.compartido
    let escapada: Escapada

    var body: some View {
        if let dia = escapada.diaDeHoy {
            let pendientes = almacen.pendientesDeHoy(de: escapada)

            Section {
                if let siguiente = pendientes.first {
                    FilaEventoCompacta(evento: siguiente, destacado: true)
                    if pendientes.count > 1 {
                        FilaEventoCompacta(evento: pendientes[1], destacado: false)
                    }
                } else {
                    Text("No queda nada planeado para hoy. ¡A improvisar! ✨")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
            } header: {
                CabeceraSeccion(titulo: "Hoy · Día \(dia) de \(escapada.totalDias)")
            }
            .task(id: escapada.id) {
                for v in almacen.vuelosDe(escapada.id) where ServicioEstadoVuelos.esDeHoy(v) {
                    await estadosVuelos.actualizar(v, clave: almacen.claveVuelos)
                }
            }
        }
    }
}

struct FilaEventoCompacta: View {
    let evento: EventoLinea
    let destacado: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text(evento.icono)
                .font(destacado ? .title2 : .body)
            VStack(alignment: .leading, spacing: 2) {
                Text(destacado ? "AHORA / LO SIGUIENTE" : "DESPUÉS")
                    .font(.caption2.bold())
                    .foregroundStyle(destacado ? Tema.coral : Tema.tintaSuave)
                Text(evento.titulo)
                    .font(destacado ? .titular(.subheadline) : .subheadline)
                    .foregroundStyle(Tema.tinta)
                Text(evento.todoElDia ? "Todo el día" : (evento.textoHora ?? "Sin hora fija"))
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }
            Spacer(minLength: 0)
            if let lugar = evento.lugar {
                BotonComoLlegar(lugar: lugar, titulo: "Ir")
            } else if let ruta = evento.ruta {
                BotonEnlace(titulo: "Ir", url: ruta, icono: "map.fill")
            }
        }
    }
}

// ============================================================================
// TARJETA "HOY" en la pantalla Próximas (cuando hay un viaje en curso)
// ============================================================================

struct TarjetaHoy: View {
    @Environment(Almacen.self) var almacen
    @ObservedObject private var tiempo = ServicioTiempo.compartido
    @ObservedObject private var estadosVuelos = ServicioEstadoVuelos.compartido
    let escapada: Escapada

    var body: some View {
        let dia = escapada.diaDeHoy ?? 1
        let pendientes = Array(almacen.pendientesDeHoy(de: escapada).prefix(3))

        VStack(alignment: .leading, spacing: 0) {
            // Portada del destino con «Hoy · día 2 de 4» y el tiempo de hoy.
            PortadaDestino(destino: escapada.destino, pais: escapada.paisCodigo, emoji: escapada.icono,
                           tamanoEmoji: 52, emojiEnEsquina: true)
                .frame(height: 160)
                .overlay { Tema.veloFoto }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Antetitulo(texto: "Hoy · día \(dia) de \(escapada.totalDias)", color: Color.white.opacity(0.92))
                        Text(escapada.titulo)
                            .font(.titular(.title2))
                            .foregroundStyle(Color.white)
                            .lineLimit(2)
                    }
                    .padding(16)
                    .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
                }
                .overlay(alignment: .topLeading) {
                    if let lat = escapada.latitud, let lon = escapada.longitud,
                       let p = tiempo.prevision(lat: lat, lon: lon, fecha: Date()) {
                        Text("\(p.emoji) \(p.textoTemperaturas)")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(12)
                    }
                }

            VStack(alignment: .leading, spacing: 10) {
                if pendientes.isEmpty {
                    Text("Nada más planeado para hoy. ¡Disfrutad! ✨")
                        .font(.subheadline)
                        .foregroundStyle(Tema.tintaSuave)
                } else {
                    ForEach(pendientes) { e in
                        HStack(spacing: 10) {
                            Text(e.todoElDia ? "Día" : (e.textoHora ?? "—"))
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(Tema.coral)
                                .frame(width: 48, alignment: .leading)
                            Text("\(e.icono) \(e.titulo)")
                                .font(.subheadline)
                                .foregroundStyle(Tema.tinta)
                                .lineLimit(1)
                        }
                    }
                }

                Text("Toca para abrir el plan de hoy")
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tarjetaRevista(radio: 26)
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Tema.salvia.opacity(0.6), lineWidth: 1.5)
        )
        .task(id: escapada.id) {
            if let lat = escapada.latitud, let lon = escapada.longitud {
                await tiempo.cargar(lat: lat, lon: lon)
            }
            // Vuelos de hoy: retrasos y puerta (como mucho una consulta por hora).
            for v in almacen.vuelosDe(escapada.id) where ServicioEstadoVuelos.esDeHoy(v) {
                await estadosVuelos.actualizar(v, clave: almacen.claveVuelos)
            }
        }
    }
}

// ============================================================================
// VOTOS 👍 / 👎 (cada uno vota lo suyo; se guarda por campo y no se pisan)
// ============================================================================

struct BotonesVoto: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    let coleccion: Coleccion
    let id: String
    let votos: [String: Int]

    var body: some View {
        let mio = votos[sesion.miId] ?? 0
        let aFavor = votos.values.filter { $0 > 0 }.count
        let enContra = votos.values.filter { $0 < 0 }.count
        let gustaALosDos = almacen.miembros.count >= 2 && almacen.miembros.allSatisfy { votos[$0.id] == 1 }

        HStack(spacing: 6) {
            Button {
                almacen.votar(id, en: coleccion, miId: sesion.miId, valor: mio == 1 ? nil : 1)
            } label: {
                Label("\(aFavor)", systemImage: mio == 1 ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.caption2.bold())
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .tint(mio == 1 ? Tema.salvia : Tema.tintaSuave)

            Button {
                almacen.votar(id, en: coleccion, miId: sesion.miId, valor: mio == -1 ? nil : -1)
            } label: {
                Label("\(enContra)", systemImage: mio == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    .font(.caption2.bold())
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .tint(mio == -1 ? Tema.coral : Tema.tintaSuave)

            if gustaALosDos {
                Chip(texto: "❤️ Os gusta a los dos", color: Tema.coral)
            }
        }
    }
}
