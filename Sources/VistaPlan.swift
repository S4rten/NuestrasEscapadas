import SwiftUI

// ============================================================================
// PESTAÑA PLAN: itinerario por días con línea del tiempo
// (reúne vuelos, trenes, check-in/out y las actividades que vais añadiendo)
// ============================================================================

struct PlanSecciones: View {
    @Environment(Almacen.self) var almacen
    // Para que la línea del tiempo se refresque al llegar el estado del vuelo de hoy.
    @ObservedObject private var estadosVuelos = ServicioEstadoVuelos.compartido
    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    @State var dia = 1
    @State var nombre = ""
    @State var url = ""
    @State var conHora = false
    @State var todoElDia = false
    @State var hora = Date().conHora(11)
    @State var soloPendientes = false
    @State var ambiente = ""
    @State var ubicacionTexto = ""               // ubicación exacta del plan nuevo (opcional)
    @State var ubicacionElegida: LugarElegido? = nil
    @State var variosDias = false                  // el plan nuevo va en varios días (como «todo el día»)
    @State var diasElegidos: Set<Int> = []
    @State var borrandoGrupo: Actividad? = nil     // plan de varios días que se quiere borrar
    @State var anadiendo = false                   // el formulario de «Añadir un plan» está abierto
    // Agenda de empresa: reuniones y juntas del día (formulario propio, seccionAnadirReunion).
    @State var esReunion = true
    @State var inicioReunion = Date().conHora(9)
    @State var conFin = true
    @State var finReunion = Date().conHora(10)
    @State var contacto = ""
    @State var notas = ""
    @FocusState var nombreEnfocado: Bool

    /// Modo "Hoy": si estáis de viaje, el Plan se abre directamente en el día de hoy.
    init(escapada: Escapada, hoja: Binding<HojaDetalle?>) {
        self.escapada = escapada
        self._hoja = hoja
        self._dia = State(initialValue: escapada.diaDeHoy ?? 1)
    }

    /// Si cambian las fechas del viaje, el día seleccionado nunca se sale de rango.
    var diaActivo: Int {
        min(max(dia, 1), escapada.totalDias)
    }

    var body: some View {
        // Los días del viaje, arriba del todo: todo lo de debajo es del día elegido.
        if escapada.totalDias > 1 {
            Section {
                selectorDias
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }

        // Lo siguiente que toca hoy. «¿Y ahora qué?» y «Necesito…» están en las herramientas de la ficha.
        if escapada.diaDeHoy == diaActivo {
            SeccionAhora(escapada: escapada)
        }

        SeccionTiempoDia(escapada: escapada, dia: diaActivo)

        SeccionPlanB(escapada: escapada, dia: diaActivo)

        // Línea del tiempo del día: una raya con un punto en cada plan.
        Section {
            let eventos = construirEventos()
            let visibles = soloPendientes ? eventos.filter { !$0.completada } : eventos

            if eventos.isEmpty {
                Text(almacen.esEmpresa
                     ? (escapada.totalDias > 1 ? "Aún no hay reuniones el día \(diaActivo)." : "Aún no hay reuniones.")
                     : (escapada.totalDias > 1 ? "Aún no hay nada planeado para el día \(diaActivo)." : "Aún no hay nada planeado."))
                    .font(.subheadline)
                    .foregroundStyle(Tema.tintaSuave)
            } else if visibles.isEmpty {
                Text("¡Todo hecho por hoy! 🎉")
                    .font(.subheadline)
                    .foregroundStyle(Tema.tintaSuave)
            } else {
                ForEach(Array(visibles.enumerated()), id: \.element.id) { i, evento in
                    fila(evento, primero: i == 0, ultimo: i == visibles.count - 1)
                    // Cuánto se tarda hasta el siguiente plan (si los dos están en el mapa).
                    if i + 1 < visibles.count,
                       let a = actividad(evento), let b = actividad(visibles[i + 1]),
                       !a.todoElDia, !b.todoElDia {
                        FilaTrayecto(desde: a, hasta: b)
                    }
                }
            }

            // Añadir un plan: un botón que abre el formulario, así el día se lee de un vistazo.
            if !anadiendo {
                Button {
                    anadiendo = true
                    // Con el formulario ya en pantalla, el cursor va al nombre del sitio.
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        nombreEnfocado = true
                    }
                } label: {
                    Label(almacen.esEmpresa
                          ? (escapada.totalDias > 1 ? "Añadir reunión al día \(diaActivo)" : "Añadir reunión")
                          : (escapada.totalDias > 1 ? "Añadir un plan al día \(diaActivo)" : "Añadir un plan"),
                          systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
            }
        } header: {
            cabeceraDia
        }
        // Un día nuevo durante el viaje (medianoche o volver a la app otro día): si estabais
        // viendo el día de «hoy», el Plan pasa al día nuevo.
        .onChange(of: almacen.dia) { anterior, nuevo in
            if let hoy = escapada.diaDelViaje(para: nuevo), escapada.diaDelViaje(para: anterior) == diaActivo {
                dia = hoy
            }
        }

        if anadiendo {
            // En una empresa, el día son reuniones y juntas: formulario propio.
            if almacen.capacidades.agendaReuniones {
                seccionAnadirReunion
            } else {
                seccionAnadir
            }
        }

        SeccionMapaDia(escapada: escapada, dia: diaActivo)

        // En una empresa, los gastos van solo en su pestaña (no por días).
        if almacen.capacidades.gastosPorDia {
            SeccionGastosDelDia(escapada: escapada, dia: diaActivo, hoja: $hoja)
        }
    }

    // MARK: Cabecera del día

    /// «Viernes, 13 de marzo» con letra de revista, y encima «Hoy · día 2 de 5».
    private var cabeceraDia: some View {
        let texto = escapada.fechaParaDia(diaActivo).formatted(.dateTime.weekday(.wide).day().month(.wide))
        let esHoy = escapada.diaDeHoy == diaActivo
        let posicion = escapada.totalDias > 1 ? "Día \(diaActivo) de \(escapada.totalDias)" : "El plan"
        return HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Antetitulo(texto: esHoy ? "Hoy · \(posicion)" : posicion, color: esHoy ? Tema.salvia : Tema.tintaSuave)
                Text(texto.prefix(1).uppercased() + texto.dropFirst())
                    .font(.titular(.title3))
                    .foregroundStyle(Tema.tinta)
            }
            Spacer()
            Button {
                soloPendientes.toggle()
            } label: {
                Text(soloPendientes ? "Ver todos" : "Solo pendientes")
                    .font(.caption.bold())
            }
        }
        .textCase(nil)
    }

    // MARK: Selector de día

    private var selectorDias: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(1...escapada.totalDias, id: \.self) { d in
                        botonDia(d)
                            .id(d)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            // El día elegido (hoy, si estáis de viaje) siempre a la vista, aunque el viaje sea largo.
            .onAppear {
                proxy.scrollTo(diaActivo, anchor: .center)
            }
            .onChange(of: diaActivo) { _, nuevo in
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(nuevo, anchor: .center)
                }
            }
        }
    }

    /// Un día del selector, como la hoja de un calendario: «VIE», «13», «Día 2» (o «Hoy»).
    private func botonDia(_ d: Int) -> some View {
        let activo = diaActivo == d
        let esHoy = escapada.diaDeHoy == d
        let fecha = escapada.fechaParaDia(d)
        let forma = RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous)
        return Button {
            dia = d
        } label: {
            VStack(spacing: 2) {
                Text(fecha.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(activo ? Color.white.opacity(0.85) : Tema.tintaSuave)
                Text(fecha.formatted(.dateTime.day()))
                    .font(.cifra(.title3))
                    .foregroundStyle(activo ? Color.white : Tema.tinta)
                Text(esHoy ? "Hoy" : "Día \(d)")
                    .font(.caption2.weight(esHoy ? .bold : .regular))
                    .foregroundStyle(activo ? Color.white : (esHoy ? Tema.salvia : Tema.tintaSuave))
            }
            .frame(minWidth: 54)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(activo ? Tema.coral : Tema.tarjeta, in: forma)
            .overlay {
                forma.strokeBorder(activo ? Color.clear : (esHoy ? Tema.salvia : Tema.linea), lineWidth: esHoy && !activo ? 1.5 : 0.5)
            }
            .contentShape(forma)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activo ? .isSelected : [])
    }

    // MARK: Fila de la línea del tiempo

    func fila(_ evento: EventoLinea, primero: Bool, ultimo: Bool) -> some View {
        // El plan de esta fila (si lo es), buscado una sola vez.
        let plan = actividad(evento)
        // El punto: coral los planes, marino vuelos, trenes y alojamiento, ámbar «todo el día» y verde lo hecho.
        let colorPunto: Color = evento.completada ? Tema.salvia
            : (evento.todoElDia ? Tema.ambar : (evento.actividadId == nil ? Tema.marino : Tema.coral))
        return HStack(alignment: .top, spacing: MedidasLinea.separacion) {
            Text(evento.todoElDia ? "Todo\nel día" : (evento.textoHora ?? "—"))
                .font(evento.todoElDia ? Font.caption2.bold() : Font.cifra(.subheadline))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .foregroundStyle(evento.completada ? Tema.tintaSuave : (evento.todoElDia ? Tema.ambar : Tema.coral))
                .frame(width: MedidasLinea.hora, alignment: .trailing)
                .padding(.top, 1)
                // Tocar la hora de un plan abre el selector de hora.
                .contentShape(Rectangle())
                .onTapGesture {
                    if let a = plan { hoja = .horaPlan(a) }
                }

            // Hueco del carril: la raya y el punto se pintan detrás, en el fondo de la fila.
            Color.clear
                .frame(width: MedidasLinea.carril, height: 1)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text("\(evento.icono) \(evento.titulo)")
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(evento.completada)
                        .foregroundStyle(evento.completada ? Tema.tintaSuave : Tema.tinta)
                    if let a = plan, !Ambiente.emoji(Ambiente.de(a)).isEmpty {
                        Text(Ambiente.emoji(Ambiente.de(a)))
                            .font(.caption2)
                            .opacity(a.ambiente.isEmpty ? 0.5 : 1)   // más claro si es adivinado
                    }
                }
                if !evento.subtitulo.isEmpty {
                    Text(evento.subtitulo)
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                // Dirección del sitio elegido en el mapa.
                if let a = plan, !a.direccion.isEmpty {
                    Text("📍 \(a.direccion)")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                        .lineLimit(2)
                }
                // Plan sin hora (por ejemplo, venido de las ideas): ponérsela cuando ya se sepa.
                if let a = plan, a.hora == nil, !a.todoElDia {
                    Button {
                        hoja = .horaPlan(a)
                    } label: {
                        Label("Poner hora", systemImage: "clock.badge.plus")
                            .font(.caption2.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                // Horario de apertura de ese día (OpenStreetMap), si el plan está en el mapa.
                if let a = plan, a.latitud != nil {
                    FilaHorarioPlan(actividad: a, fecha: escapada.fechaParaDia(diaActivo), pais: escapada.paisCodigo.uppercased(),
                                    zona: escapada.zona)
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
                        .foregroundStyle(evento.completada ? Tema.salvia : Tema.tintaSuave)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 44, alignment: .top)
        // La raya de la línea del tiempo: se une con la de las filas de arriba y de abajo
        // (por eso estas filas no llevan márgenes arriba y abajo ni rayas de separación).
        .background(alignment: .topLeading) {
            CarrilLinea(arriba: !primero, abajo: !ultimo, punto: colorPunto)
                .padding(.leading, MedidasLinea.hora + MedidasLinea.separacion)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(evento.todoElDia ? Tema.ambar.opacity(0.12) : nil)
        .task(id: plan.map { ServicioHorarios.clave(de: $0) } ?? evento.id) {
            // Pide el horario de apertura cuando el plan ya está situado en el mapa.
            if let a = plan, a.latitud != nil {
                ServicioHorarios.compartido.pedir(a)
            }
        }
        .contextMenu {
            if let actividadId = evento.actividadId {
                if let a = plan {
                    Button {
                        hoja = .horaPlan(a)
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
                if let a = plan {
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
                .tint(Tema.ambar)
            }
        }
        .swipeActions(edge: .trailing) {
            if let actividadId = evento.actividadId {
                if let a = plan, PlanVariosDias.copias(de: a, almacen: almacen).count > 1 {
                    // Plan de varios días: se pregunta si solo de este día o de todos.
                    Button {
                        borrandoGrupo = a
                    } label: {
                        Label("Borrar", systemImage: "trash")
                    }
                    .tint(.red)
                } else {
                    Button(role: .destructive) {
                        almacen.borrarConDeshacer(id: actividadId, de: .actividades, texto: "Plan borrado")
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
                almacen.borrarConDeshacer(id: a.id, de: .actividades, texto: "Plan borrado del día \(a.dia)")
            }
            Button("De los \(total) días", role: .destructive) {
                PlanVariosDias.borrarTodos(a, almacen: almacen)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { a in
            Text("Este plan está en varios días del viaje (\(textoDiasGrupo(a))).")
        }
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

// ============================================================================
// LA RAYA DE LA LÍNEA DEL TIEMPO
// ============================================================================

/// Medidas de la línea del tiempo (las comparten las filas de planes y las de trayecto,
/// para que la raya caiga siempre en el mismo sitio).
enum MedidasLinea {
    /// Columna de la hora.
    static let hora: CGFloat = 50
    /// Columna de la raya con los puntos.
    static let carril: CGFloat = 16
    /// Separación entre columnas.
    static let separacion: CGFloat = 8
}

/// La raya vertical de la línea del tiempo, con el punto de cada plan.
/// Va de arriba abajo de la fila; en la primera empieza en el punto y en la última acaba en él.
struct CarrilLinea: View {
    /// La raya viene de la fila de arriba.
    var arriba = true
    /// La raya sigue hacia la fila de abajo.
    var abajo = true
    /// Color del punto del plan (nil en las filas de trayecto: solo raya).
    var punto: Color? = nil
    /// Altura del centro del punto, a la par que la primera línea del título.
    var alturaPunto: CGFloat = 20

    var body: some View {
        VStack(spacing: 0) {
            if let punto {
                Rectangle()
                    .fill(arriba ? Tema.linea : Color.clear)
                    .frame(width: 2, height: max(0, alturaPunto - 6))
                Circle()
                    .fill(punto)
                    .frame(width: 12, height: 12)
                    // Aro del color de la tarjeta: el punto se despega de la raya.
                    .overlay {
                        Circle().strokeBorder(Tema.tarjeta, lineWidth: 2)
                    }
                Rectangle()
                    .fill(abajo ? Tema.linea : Color.clear)
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            } else {
                Rectangle()
                    .fill(Tema.linea)
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(width: MedidasLinea.carril)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }
}
