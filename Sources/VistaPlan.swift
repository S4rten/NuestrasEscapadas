import SwiftUI

// ============================================================================
// PESTAÑA PLAN: itinerario por días con línea del tiempo
// (reúne vuelos, trenes, check-in/out y las actividades que vais añadiendo)
// ============================================================================

struct PlanSecciones: View {
    @EnvironmentObject var almacen: Almacen
    // Para que la línea del tiempo se refresque al llegar el estado del vuelo de hoy.
    @ObservedObject private var estadosVuelos = ServicioEstadoVuelos.compartido
    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    @State private var dia = 1
    @State private var nombre = ""
    @State private var url = ""
    @State private var conHora = false
    @State private var todoElDia = false
    @State private var hora = Date().conHora(11)
    @State private var soloPendientes = false
    @State private var ambiente = ""
    @State private var editandoHora: Actividad? = nil     // plan al que se le pone o cambia la hora
    @State private var ubicacionTexto = ""                 // ubicación exacta del plan nuevo (opcional)
    @State private var ubicacionElegida: LugarElegido? = nil
    @State private var variosDias = false                  // el plan nuevo va en varios días (como «todo el día»)
    @State private var diasElegidos: Set<Int> = []
    @State private var borrandoGrupo: Actividad? = nil     // plan de varios días que se quiere borrar

    /// Modo "Hoy": si estáis de viaje, el Plan se abre directamente en el día de hoy.
    init(escapada: Escapada, hoja: Binding<HojaDetalle?>) {
        self.escapada = escapada
        self._hoja = hoja
        self._dia = State(initialValue: escapada.diaDeHoy ?? 1)
    }

    /// Si cambian las fechas del viaje, el día seleccionado nunca se sale de rango.
    private var diaActivo: Int {
        min(max(dia, 1), escapada.totalDias)
    }

    var body: some View {
        if escapada.diaDeHoy == diaActivo {
            SeccionAhora(escapada: escapada)
        }

        SeccionTiempoDia(escapada: escapada, dia: diaActivo)

        SeccionPlanB(escapada: escapada, dia: diaActivo)

        Section {
            if escapada.totalDias > 1 {
                selectorDias
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            TextField("Sitio o plan (ej: Museo del Prado)", text: $nombre)
                // Sitúa en el mapa del día los planes nuevos (esta fila siempre está visible).
                .task(id: UbicadorPlanes.sinBuscar(almacen: almacen, escapada: escapada, dia: diaActivo).map { $0.id }.joined(separator: ",")) {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    if Task.isCancelled { return }
                    await UbicadorPlanes.situar(almacen: almacen, escapada: escapada, dia: diaActivo)
                }
                // Poner o cambiar la hora de un plan (va aquí porque esta fila siempre está visible).
                .sheet(item: $editandoHora) { a in
                    FormularioHoraPlan(actividad: a, escapada: escapada)
                }

            // Ubicación exacta: se escribe y la app propone sitios del mapa cerca del destino.
            CampoUbicacionPlan(texto: $ubicacionTexto, elegida: $ubicacionElegida, escapada: escapada) { lugar in
                if nombre.recortado.isEmpty { nombre = lugar.nombre }
            }

            // Varios días: el mismo plan en cada día marcado, como «todo el día» (ej: 3 días en Mérida).
            if escapada.totalDias > 1 {
                Toggle("Varios días", isOn: $variosDias)
                    .onChange(of: variosDias) { _, activo in
                        if activo && diasElegidos.isEmpty { diasElegidos = [diaActivo] }
                    }
            }
            if enVariosDias {
                SelectorVariosDias(escapada: escapada, seleccion: $diasElegidos)
                Text(textoVariosDias)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Toggle("Ocupa todo el día", isOn: $todoElDia)
                if !todoElDia {
                    Toggle("Hora fija", isOn: $conHora)
                    if conHora {
                        DatePicker("Hora", selection: $hora, displayedComponents: .hourAndMinute)
                    }
                }
            }

            Picker("Si llueve", selection: $ambiente) {
                Text("Adivinar por el nombre").tag("")
                Text("🏠 Es de interior").tag(Ambiente.interior)
                Text("🌳 Es al aire libre").tag(Ambiente.exterior)
            }

            TextField("Enlace opcional", text: $url)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button {
                anadir()
            } label: {
                Label(textoBotonAnadir, systemImage: "plus.circle.fill")
            }
            .disabled(nombre.recortado.isEmpty || (enVariosDias && diasElegidos.isEmpty))
        } header: {
            Text(textoCabeceraAnadir)
        } footer: {
            Text("En «Ubicación exacta» escribe el sitio y elige una de las sugerencias del mapa: así sale justo en el mapa del día y «Cómo llegar» te lleva a la puerta. Si no la pones, la app lo busca sola por el nombre. «Ocupa todo el día» es para planes como un parque de atracciones o una excursión: se queda fijo arriba del día. «Varios días» pone el mismo plan en cada día que marques (por ejemplo, 3 días en Mérida), como «todo el día». «Si llueve» sirve para proponeros un plan B cuando el día venga con lluvia.")
        }

        Section {
            let eventos = construirEventos()
            let visibles = soloPendientes ? eventos.filter { !$0.completada } : eventos

            if eventos.isEmpty {
                Text("Aún no hay nada planeado para el día \(diaActivo).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if visibles.isEmpty {
                Text("¡Todo hecho por hoy! 🎉")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(visibles.enumerated()), id: \.element.id) { i, evento in
                    fila(evento)
                    // Cuánto se tarda hasta el siguiente plan (si los dos están en el mapa).
                    if i + 1 < visibles.count,
                       let a = actividad(evento), let b = actividad(visibles[i + 1]),
                       !a.todoElDia, !b.todoElDia {
                        FilaTrayecto(desde: a, hasta: b)
                    }
                }
            }
        } header: {
            HStack {
                Text("Línea del tiempo · Día \(diaActivo)")
                Spacer()
                Button {
                    soloPendientes.toggle()
                } label: {
                    Text(soloPendientes ? "Ver todos" : "Solo pendientes")
                        .font(.caption2.bold())
                }
            }
        }

        SeccionMapaDia(escapada: escapada, dia: diaActivo)

        SeccionGastosDelDia(escapada: escapada, dia: diaActivo, hoja: $hoja)
    }

    // MARK: Selector de día

    private var selectorDias: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(1...escapada.totalDias, id: \.self) { d in
                    let activo = diaActivo == d
                    Button {
                        dia = d
                    } label: {
                        VStack(spacing: 2) {
                            Text(escapada.diaDeHoy == d ? "Hoy" : "Día \(d)")
                                .font(.caption.bold())
                            Text(escapada.fechaParaDia(d).formatted(.dateTime.day().month(.abbreviated)))
                                .font(.caption2)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(activo ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                        .foregroundStyle(activo ? Color.white : Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    // MARK: Fila de la línea del tiempo

    private func fila(_ evento: EventoLinea) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                Text(evento.todoElDia ? "Todo\nel día" : (evento.hora.map { $0.formatted(date: .omitted, time: .shortened) } ?? "—"))
                    .font(.caption2.bold().monospacedDigit())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(evento.completada ? Color.secondary : Color.accentColor)
                Circle()
                    .fill(evento.completada ? Color.green : Color.accentColor)
                    .frame(width: 8, height: 8)
            }
            .frame(width: 52)
            // Tocar la hora de un plan abre el selector de hora.
            .contentShape(Rectangle())
            .onTapGesture {
                if let a = actividad(evento) { editandoHora = a }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text("\(evento.icono) \(evento.titulo)")
                        .font(.subheadline.weight(.medium))
                        .strikethrough(evento.completada)
                        .foregroundStyle(evento.completada ? Color.secondary : Color.primary)
                    if let a = actividad(evento), !Ambiente.emoji(Ambiente.de(a)).isEmpty {
                        Text(Ambiente.emoji(Ambiente.de(a)))
                            .font(.caption2)
                            .opacity(a.ambiente.isEmpty ? 0.5 : 1)   // más claro si es adivinado
                    }
                }
                if !evento.subtitulo.isEmpty {
                    Text(evento.subtitulo)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                // Dirección del sitio elegido en el mapa.
                if let a = actividad(evento), !a.direccion.isEmpty {
                    Text("📍 \(a.direccion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                // Plan sin hora (por ejemplo, venido de las ideas): ponérsela cuando ya se sepa.
                if let a = actividad(evento), a.hora == nil, !a.todoElDia {
                    Button {
                        editandoHora = a
                    } label: {
                        Label("Poner hora", systemImage: "clock.badge.plus")
                            .font(.caption2.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                // Horario de apertura de ese día (OpenStreetMap), si el plan está en el mapa.
                if let a = actividad(evento), a.latitud != nil {
                    FilaHorarioPlan(actividad: a, fecha: escapada.fechaParaDia(diaActivo), pais: escapada.paisCodigo.uppercased())
                }
                if evento.enlace != nil || evento.ruta != nil {
                    HStack(spacing: 6) {
                        if let enlace = evento.enlace {
                            BotonEnlace(titulo: "Abrir enlace", url: enlace)
                        }
                        // "Cómo llegar": elegir Apple Maps o Google Maps.
                        if let lugar = evento.lugar {
                            BotonComoLlegar(lugar: lugar)
                        } else if let ruta = evento.ruta {
                            BotonEnlace(titulo: "Cómo llegar", url: ruta, icono: "map.fill")
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            if let actividadId = evento.actividadId {
                Button {
                    almacen.actualizar(actividadId, en: .actividades, campos: ["completada": !evento.completada])
                } label: {
                    Image(systemName: evento.completada ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(evento.completada ? Color.green : Color.secondary)
                }
                .buttonStyle(.borderless)
            }
        }
        .listRowBackground(evento.todoElDia ? Color.accentColor.opacity(0.12) : nil)
        .task(id: actividad(evento).map { ServicioHorarios.clave(de: $0) } ?? evento.id) {
            // Pide el horario de apertura cuando el plan ya está situado en el mapa.
            if let a = actividad(evento), a.latitud != nil {
                ServicioHorarios.compartido.pedir(a)
            }
        }
        .contextMenu {
            if let actividadId = evento.actividadId {
                if let a = actividad(evento) {
                    Button {
                        editandoHora = a
                    } label: {
                        Label(a.hora == nil && !a.todoElDia ? "Poner hora…" : "Cambiar hora, día o ubicación…", systemImage: "clock")
                    }
                }
                Button {
                    almacen.actualizar(actividadId, en: .actividades, campos: [
                        "latitud": NSNull(), "longitud": NSNull(), "ubicacionBuscada": true
                    ])
                } label: {
                    Label("Quitar del mapa", systemImage: "mappin.slash")
                }
                Button {
                    almacen.actualizar(actividadId, en: .actividades, campos: [
                        "latitud": NSNull(), "longitud": NSNull(), "ubicacionBuscada": false
                    ])
                } label: {
                    Label("Volver a buscar en el mapa", systemImage: "mappin.and.ellipse")
                }
                if let a = actividad(evento) {
                    let actual = Ambiente.de(a)
                    Menu {
                        Button {
                            almacen.actualizar(actividadId, en: .actividades, campos: ["ambiente": Ambiente.interior])
                        } label: {
                            Text(actual == Ambiente.interior ? "✓ 🏠 De interior" : "🏠 De interior")
                        }
                        Button {
                            almacen.actualizar(actividadId, en: .actividades, campos: ["ambiente": Ambiente.exterior])
                        } label: {
                            Text(actual == Ambiente.exterior ? "✓ 🌳 Al aire libre" : "🌳 Al aire libre")
                        }
                        Button {
                            almacen.actualizar(actividadId, en: .actividades, campos: ["ambiente": ""])
                        } label: {
                            Text("Adivinar por el nombre")
                        }
                    } label: {
                        Label("Si llueve…", systemImage: "cloud.rain")
                    }
                }
            }
        }
        .swipeActions(edge: .leading) {
            if let actividadId = evento.actividadId {
                Button {
                    almacen.actualizar(actividadId, en: .actividades, campos: ["todoElDia": !evento.todoElDia])
                } label: {
                    Label(evento.todoElDia ? "Quitar todo el día" : "Todo el día", systemImage: "sun.max.fill")
                }
                .tint(.orange)
            }
        }
        .swipeActions(edge: .trailing) {
            if let actividadId = evento.actividadId {
                if let a = actividad(evento), PlanVariosDias.copias(de: a, almacen: almacen).count > 1 {
                    // Plan de varios días: se pregunta si solo de este día o de todos.
                    Button {
                        borrandoGrupo = a
                    } label: {
                        Label("Borrar", systemImage: "trash")
                    }
                    .tint(.red)
                } else {
                    Button(role: .destructive) {
                        almacen.borrar(id: actividadId, de: .actividades)
                    } label: {
                        Label("Borrar", systemImage: "trash")
                    }
                }
            }
        }
        // Borrar un plan de varios días: solo de este día o de todos.
        // Va en la propia fila (la que se ha deslizado, que está a la vista).
        .confirmationDialog(
            "¿Borrar «\(evento.titulo)»?",
            isPresented: Binding(
                get: { borrandoGrupo != nil && borrandoGrupo?.id == evento.actividadId },
                set: { if !$0 { borrandoGrupo = nil } }
            ),
            titleVisibility: .visible,
            presenting: borrandoGrupo
        ) { a in
            let total = PlanVariosDias.copias(de: a, almacen: almacen).count
            Button("Solo del día \(a.dia)", role: .destructive) {
                almacen.borrar(id: a.id, de: .actividades)
            }
            Button("De los \(total) días", role: .destructive) {
                PlanVariosDias.borrarTodos(a, almacen: almacen)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { a in
            Text("Este plan está en varios días del viaje (\(textoDiasGrupo(a))).")
        }
    }

    // MARK: Varios días

    /// El plan nuevo va en varios días (solo si el viaje tiene más de uno).
    private var enVariosDias: Bool {
        variosDias && escapada.totalDias > 1
    }

    private var textoVariosDias: String {
        let dias = diasElegidos.sorted()
        guard let primero = dias.first else { return "Marca los días en los que lo vais a hacer." }
        if let texto = PlanVariosDias.textoDias(dias) {
            return "\(texto): se añade en cada uno como «todo el día»."
        }
        return "Día \(primero): se añade como «todo el día». Marca también los demás días."
    }

    private var textoCabeceraAnadir: String {
        guard escapada.totalDias > 1 else { return "Añadir un plan" }
        return enVariosDias ? "Añadir en varios días" : "Añadir al día \(diaActivo)"
    }

    private var textoBotonAnadir: String {
        guard enVariosDias else { return "Añadir al día \(diaActivo)" }
        let dias = diasElegidos.sorted()
        if dias.count == 1, let unico = dias.first { return "Añadir al día \(unico)" }
        return "Añadir a \(dias.count) días"
    }

    /// "días 3 a 5" de un plan de varios días.
    private func textoDiasGrupo(_ a: Actividad) -> String {
        let dias = PlanVariosDias.copias(de: a, almacen: almacen).map { $0.dia }
        return PlanVariosDias.textoDias(dias)?.lowercased() ?? "día \(a.dia)"
    }

    // MARK: Lógica

    private func anadir() {
        let sitio = nombre.recortado
        guard !sitio.isEmpty else { return }
        var actividad = Actividad()
        actividad.escapadaId = escapada.id
        actividad.dia = diaActivo
        actividad.nombreSitio = sitio
        actividad.urlSitio = url.recortado
        actividad.todoElDia = todoElDia
        actividad.hora = (conHora && !todoElDia) ? escapada.fechaParaDia(diaActivo).combinando(horaDe: hora) : nil
        actividad.ambiente = ambiente
        if let lugar = ubicacionElegida {
            // Sitio exacto elegido en el mapa: ya no hace falta buscarlo por el nombre.
            actividad.latitud = lugar.latitud
            actividad.longitud = lugar.longitud
            actividad.ubicacionBuscada = true
            actividad.direccion = lugar.direccion
        }
        if enVariosDias {
            // El mismo plan en cada día marcado, como «todo el día».
            let dias = diasElegidos.filter { (1...escapada.totalDias).contains($0) }
            guard !dias.isEmpty else { return }
            PlanVariosDias.guardar(actividad, enDias: Array(dias), almacen: almacen)
            variosDias = false
            diasElegidos = []
        } else {
            almacen.guardar(actividad, en: .actividades)
        }
        nombre = ""
        url = ""
        conHora = false
        todoElDia = false
        ambiente = ""
        ubicacionTexto = ""
        ubicacionElegida = nil
    }

    /// El plan (actividad) de una fila de la línea del tiempo, si lo es.
    private func actividad(_ evento: EventoLinea) -> Actividad? {
        guard let id = evento.actividadId else { return nil }
        return almacen.actividades.first { $0.id == id }
    }

    private func construirEventos() -> [EventoLinea] {
        // Lógica compartida con el modo "Hoy" e Inicio (ver VistaHoy.swift).
        almacen.eventos(de: escapada, dia: diaActivo)
    }
}
