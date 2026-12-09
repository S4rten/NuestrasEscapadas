import SwiftUI

// ============================================================================
// FICHA DE UNA ESCAPADA: cabecera + pestañas Plan · Reservas · Lista · Gastos · Recuerdo
// ============================================================================

enum PestanaDetalle: String, CaseIterable, Identifiable {
    case plan = "Plan"
    case reservas = "Reservas"
    case opciones = "Opciones"
    case lista = "Lista"
    case gastos = "Gastos"
    case retos = "Retos"
    case recuerdo = "Recuerdo"

    var id: String { rawValue }

    /// El nombre que se ve. En una empresa, «Lista» es «Checklist» y «Plan», «Agenda».
    /// (El rawValue no cambia: lo usan los avisos para abrir la pestaña.)
    func titulo(empresa: Bool) -> String {
        guard empresa else { return rawValue }
        switch self {
        case .lista: return "Checklist"
        case .plan: return "Agenda"
        default: return rawValue
        }
    }

    var icono: String {
        switch self {
        case .plan: return "calendar.day.timeline.left"
        case .reservas: return "ticket.fill"
        case .opciones: return "scalemass.fill"
        case .lista: return "checklist"
        case .gastos: return "eurosign.circle.fill"
        case .retos: return "camera.fill"
        case .recuerdo: return "heart.text.square.fill"
        }
    }
}

/// Hoja (ventana modal) que puede abrirse desde la ficha.
enum HojaDetalle: Identifiable {
    case vuelo(Vuelo?)
    case tren(TrenViaje?)
    case alojamiento(Alojamiento?)
    case entrada(Entrada?)
    case gasto(Gasto?)
    case gastoEnDia(Date)
    case camaraReto(Reto)
    case fotoReto(Reto)
    case billetes(reservaId: String, titulo: String)
    case editar
    // Se abren desde filas de la lista: van aquí (en la lista entera) y no colgadas de
    // una fila, porque una fila que no está en pantalla no puede abrir nada.
    case horaPlan(Actividad)                // poner o cambiar la hora, el día o la ubicación de un plan
    case opcion(Opcion)                     // editar una opción
    case itinerario                         // itinerario para la familia (ItinerarioFamilia.swift)
    case ideaEnlace(String)                 // idea desde un enlace pegado (IdeasDesdeEnlace.swift)
    case regalo(Regalo?)                    // añadir o editar un regalo o encargo (Regalos.swift)
    case revision                           // revisión del viaje (RevisionViaje.swift)
    case yAhoraQue                          // ¿Y ahora qué? cerca de donde estáis (YAhoraQue.swift)
    case regaloNuevo(String)                // regalo nuevo con el «¿Qué?» ya puesto (RegalosTipicos.swift)
    case coche(CocheAlquiler?)              // añadir o editar un coche de alquiler (CocheAlquiler.swift)
    case fotosCoche(CocheAlquiler)          // fotos del coche al recogerlo y devolverlo
    case paradas                            // paradas por el camino en coche (ParadasCamino.swift)
    case necesito(String)                   // baño, farmacia, cajero… más cerca (Necesito.swift)
    case revista                            // la revista del viaje en imagen o PDF (RevistaViaje.swift)
    case visados                            // visados de los viajeros (empresa, Empresa.swift)
    case anticipo(Anticipo?)                // anticipo, reembolso o devolución (empresa, GastosEmpresa.swift)

    var id: String {
        switch self {
        case .vuelo(let v): return "vuelo-\(v?.id ?? "nuevo")"
        case .tren(let t): return "tren-\(t?.id ?? "nuevo")"
        case .alojamiento(let a): return "alojamiento-\(a?.id ?? "nuevo")"
        case .entrada(let en): return "entradaTicket-\(en?.id ?? "nuevo")"
        case .gasto(let g): return "gasto-\(g?.id ?? "nuevo")"
        case .gastoEnDia(let fecha): return "gasto-dia-\(Int(fecha.timeIntervalSince1970))"
        case .camaraReto(let r): return "reto-camara-\(r.id)"
        case .fotoReto(let r): return "reto-foto-\(r.id)"
        case .billetes(let reservaId, _): return "billetes-\(reservaId)"
        case .editar: return "editar"
        case .horaPlan(let a): return "horaPlan-\(a.id)"
        case .opcion(let o): return "opcion-\(o.id)"
        case .itinerario: return "itinerario"
        case .ideaEnlace(let texto): return "ideaEnlace-\(texto.hashValue)"
        case .regalo(let r): return "regalo-\(r?.id ?? "nuevo")"
        case .revision: return "revision"
        case .yAhoraQue: return "yAhoraQue"
        case .regaloNuevo(let que): return "regaloNuevo-\(que)"
        case .coche(let c): return "coche-\(c?.id ?? "nuevo")"
        case .fotosCoche(let c): return "fotosCoche-\(c.id)"
        case .paradas: return "paradas"
        case .necesito(let cosa): return "necesito-\(cosa)"
        case .revista: return "revista"
        case .visados: return "visados"
        case .anticipo(let a): return "anticipo-\(a?.id ?? "nuevo")"
        }
    }
}

struct DetalleEscapadaView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let escapadaId: String

    @State private var pestana: PestanaDetalle = .plan
    @State private var hoja: HojaDetalle? = nil
    @State private var confirmandoBorrado = false
    @State private var confirmandoCalendario = false
    @State private var mensajeCalendario: String? = nil
    @ObservedObject private var red = MonitorConexion.compartido
    @ObservedObject private var visto = VistoReciente.compartido
    /// Al tocar un aviso de esta escapada se abre en su pestaña (Avisos.swift).
    @ObservedObject private var avisos = Avisos.compartido

    var body: some View {
        Group {
            if let escapada = almacen.escapada(escapadaId) {
                contenido(escapada)
            } else {
                ContentUnavailableView("Esta escapada ya no existe", systemImage: "questionmark.folder")
            }
        }
        .onAppear { pestanaDelAviso() }
        .onChange(of: avisos.escapadaPendiente) { _, _ in pestanaDelAviso() }
    }

    private func pestanaDelAviso() {
        guard let a = avisos.escapadaPendiente, a.id == escapadaId else { return }
        pestana = a.pestana
        avisos.escapadaPendiente = nil
    }

    @ViewBuilder
    private func contenido(_ e: Escapada) -> some View {
        let oculto = e.sorpresaOculta(para: sesion.miId)
        let pestanasVisibles = pestanasDe(e)
        let activa: PestanaDetalle = pestanasVisibles.contains(pestana) ? pestana : .plan

        List {
            if !red.hayConexion || almacen.subidaRetrasada || almacen.nubeConProblemas {
                Section {
                    BannerSinConexion()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            // Portada: la foto del destino a lo grande, con el título y las fechas.
            Section {
                PortadaFicha(escapada: e, oculto: oculto)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            if !oculto && !e.yaVivida {
                // Herramientas del viaje a la vista (antes estaban escondidas en el menú ⋯).
                Section {
                    herramientas(e)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                // Si la revisión del viaje encuentra algo importante (RevisionViaje.swift).
                TarjetaRevision(escapada: e) { hoja = .revision }

                // Empresa: visados sin resolver a 30 días o menos (Empresa.swift).
                TarjetaVisados(escapada: e) { hoja = .visados }
            }

            if oculto {
                // De una sorpresa solo se ven la maleta y las listas (el aviso va en la portada).
                ListaSecciones(escapada: e, mostrarIdeas: false)
            } else {
                switch activa {
                case .plan:
                    PlanSecciones(escapada: e, hoja: $hoja)
                case .reservas:
                    ReservasSecciones(escapada: e, hoja: $hoja)
                case .opciones:
                    OpcionesSecciones(escapada: e, hoja: $hoja)
                case .lista:
                    SeccionFichaPais(escapada: e)
                    SeccionGuiaDestino(escapada: e)
                    // En una empresa, la checklist va sin «Notas rápidas e ideas».
                    ListaSecciones(escapada: e, mostrarIdeas: almacen.capacidades.ideas, hoja: $hoja)
                    if almacen.capacidades.regalos {
                        SeccionRegalos(escapada: e, hoja: $hoja)
                    }
                case .gastos:
                    GastosSecciones(escapada: e, hoja: $hoja)
                case .retos:
                    RetosSecciones(escapada: e, hoja: $hoja)
                case .recuerdo:
                    RecuerdoSecciones(escapada: e)
                }
            }
        }
        .listStyle(.insetGrouped)
        .fondoPapel()
        .scrollDismissesKeyboard(.interactively)
        // Las pestañas, fijas arriba bajo el título: se cambia de pestaña sin tener que subir.
        .safeAreaInset(edge: .top, spacing: 0) {
            if !oculto {
                SelectorPestanas(pestanas: pestanasVisibles, seleccion: $pestana, esEmpresa: almacen.esEmpresa)
            }
        }
        // El fondo de las pestañas sube por detrás del título: una sola banda, sin raya en medio.
        .toolbarBackground(oculto ? .automatic : .hidden, for: .navigationBar)
        .navigationTitle(oculto ? "Plan sorpresa" : e.titulo)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !oculto {
                ToolbarItem(placement: .topBarTrailing) {
                    // Las herramientas del viaje están a la vista bajo la portada; aquí queda lo de la escapada.
                    Menu {
                        Button {
                            hoja = .editar
                        } label: {
                            Label(almacen.esEmpresa ? "Editar viaje" : "Editar escapada", systemImage: "pencil")
                        }
                        Button {
                            if Calendario.fechaAnadida(e.id) != nil {
                                confirmandoCalendario = true
                            } else {
                                anadirAlCalendario(e)
                            }
                        } label: {
                            Label("Añadir al Calendario", systemImage: "calendar.badge.plus")
                        }
                        // Dónde y cuándo estaréis, para mandarlo a la familia.
                        Button {
                            hoja = .itinerario
                        } label: {
                            Label(almacen.esEmpresa ? "Itinerario del viajero (PDF)" : "Itinerario para la familia",
                                  systemImage: almacen.esEmpresa ? "doc.richtext" : "paperplane")
                        }
                        // Portada de revista con el resumen del viaje (RevistaViaje.swift).
                        if almacen.capacidades.revista {
                            Button {
                                hoja = .revista
                            } label: {
                                Label("La revista del viaje", systemImage: "newspaper")
                            }
                        }
                        // En una empresa, solo un gestor borra viajes (también en las reglas).
                        if almacen.soyGestor {
                            Divider()
                            Button(role: .destructive) {
                                confirmandoBorrado = true
                            } label: {
                                Label(almacen.esEmpresa ? "Eliminar viaje" : "Eliminar escapada", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(item: $hoja) { h in
            hojaContenido(h, e)
        }
        .confirmationDialog(almacen.esEmpresa ? "¿Eliminar este viaje?" : "¿Eliminar esta escapada?",
                            isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button(almacen.esGrupo ? "Eliminar para todos" : "Eliminar para los dos", role: .destructive) {
                almacen.borrarEscapada(e)
                dismiss()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(textoBorrado)
        }
        .confirmationDialog("Ya la añadiste al Calendario", isPresented: $confirmandoCalendario, titleVisibility: .visible) {
            Button("Actualizar en el calendario") { anadirAlCalendario(e) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se añadió el \(Calendario.fechaAnadida(e.id)?.formatted(date: .abbreviated, time: .shortened) ?? "—"). Se quitan los eventos de entonces y se ponen los de ahora, sin repetidos. iOS os pedirá acceso completo al calendario para poder cambiarlos.")
        }
        .alert("Calendario", isPresented: Binding(
            get: { mensajeCalendario != nil },
            set: { if !$0 { mensajeCalendario = nil } }
        )) {
            Button("Vale", role: .cancel) {}
        } message: {
            Text(mensajeCalendario ?? "")
        }
        .onAppear { visto.marcarVista(escapadaId: e.id) }
        .onDisappear { visto.marcarVista(escapadaId: e.id) }
        .task(id: e.id) {
            // Datos del destino que usan varias pestañas: zona horaria y festivos.
            if !oculto {
                if let lat = e.latitud, let lon = e.longitud {
                    await ZonasDestino.compartido.averiguar(lat: lat, lon: lon)
                    await ServicioTiempo.compartido.cargar(lat: lat, lon: lon)   // también para la maleta sugerida
                }
                await ServicioFestivos.compartido.cargar(para: e)
                // Si vais en coche: si el alojamiento cae en una ZTL o ZBE (ZonasTrafico.swift).
                if !e.yaVivida {
                    await ZonasTrafico.compartido.cargar(para: e, almacen: almacen)
                }
            }
        }
        // Sitúa en el mapa los planes nuevos de cualquier día. Va aquí, en la ficha entera,
        // porque una fila de la lista que no está en pantalla no ejecuta sus tareas.
        .task(id: oculto ? "" : UbicadorPlanes.claveSinBuscar(almacen: almacen, escapada: e)) {
            if oculto { return }
            // Un segundo de margen: no busca a medio escribir y no satura Apple Maps.
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            await UbicadorPlanes.situarViaje(almacen: almacen, escapada: e)
        }
    }

    private func anadirAlCalendario(_ e: Escapada) {
        Task {
            do {
                let r = try await Calendario.anadir(e, almacen: almacen)
                let n = r.anadidos
                let eventos = "\(n) \(n == 1 ? "evento" : "eventos")"
                mensajeCalendario = r.actualizado
                    ? "Calendario actualizado: \(eventos), sin repetidos, con avisos antes de vuelos, trenes y planes."
                    : "Añadidos \(eventos) a tu calendario, con avisos antes de vuelos, trenes y planes."
            } catch {
                mensajeCalendario = error.localizedDescription
            }
        }
    }

    /// Herramientas del viaje, a la vista bajo la portada (antes estaban en el menú ⋯).
    private func herramientas(_ e: Escapada) -> some View {
        HStack(spacing: 10) {
            // Busca fallos: noches sin hotel, choques de horario… (RevisionViaje.swift)
            BotonHerramienta(titulo: "Revisar", icono: "checkmark.seal") {
                hoja = .revision
            }
            if almacen.capacidades.visados {
                // Estado del visado de cada viajero (Empresa.swift).
                BotonHerramienta(titulo: "Visados", icono: "person.text.rectangle") {
                    hoja = .visados
                }
            }
            if almacen.capacidades.yAhoraQue {
                // Sitios cerca que no tenéis ni en la lista ni en el plan (YAhoraQue.swift)
                BotonHerramienta(titulo: "¿Y ahora qué?", icono: "sparkle.magnifyingglass") {
                    hoja = .yAhoraQue
                }
            }
            // Baño, farmacia, cajero, súper o consigna más cerca (Necesito.swift).
            BotonHerramienta(titulo: "Necesito…", icono: "cross.case") {
                hoja = .necesito(CosaNecesaria.bano.rawValue)
            }
            // Si vais en coche: sitios que merecen una parada (ParadasCamino.swift).
            // (En una empresa no: no tiene sentido.)
            if almacen.capacidades.paradas && almacen.vaisEnCoche(e) {
                BotonHerramienta(titulo: "Paradas", icono: "signpost.right") {
                    hoja = .paradas
                }
            }
        }
    }

    /// Pestañas de la ficha: Recuerdo solo cuando ya se ha vivido; en una empresa, sin
    /// Opciones, Retos ni Recuerdo (Empresa.swift).
    private func pestanasDe(_ e: Escapada) -> [PestanaDetalle] {
        PestanaDetalle.allCases.filter { p in
            let c = almacen.capacidades                         // Capacidades.swift
            if p == .opciones && !c.opciones { return false }
            if (p == .retos || p == .recuerdo) && !c.retosYRecuerdo { return false }
            return p != .recuerdo || e.yaVivida
        }
    }

    private var textoBorrado: String {
        if almacen.esEmpresa {
            return "Se borrarán las reservas con sus billetes, los gastos, las listas y los visados de este viaje para todo el equipo."
        }
        let quien = almacen.esGrupo ? "en los iPhones de todos" : "en los dos iPhones"
        return "Se borrarán las reservas con sus billetes, gastos, listas, retos con sus fotos y recuerdos de este viaje \(quien)."
    }

    /// true si es una reserva rellena que todavía no existe (no es editar, es crear).
    private func noGuardado(_ id: String?, en ids: [String]) -> Bool {
        guard let id = id else { return false }
        return !ids.contains(id)
    }

    @ViewBuilder
    private func hojaContenido(_ h: HojaDetalle, _ e: Escapada) -> some View {
        // Si viene relleno pero aún no está guardado (desde Opciones), el formulario es de "nuevo".
        switch h {
        case .vuelo(let v):
            FormularioVuelo(escapada: e, existente: v, esBorrador: noGuardado(v?.id, en: almacen.vuelos.map { $0.id }))
        case .tren(let t):
            FormularioTren(escapada: e, existente: t, esBorrador: noGuardado(t?.id, en: almacen.trenes.map { $0.id }))
        case .alojamiento(let a):
            FormularioAlojamiento(escapada: e, existente: a, esBorrador: noGuardado(a?.id, en: almacen.alojamientos.map { $0.id }))
        case .entrada(let en):
            FormularioEntrada(escapada: e, existente: en, esBorrador: noGuardado(en?.id, en: almacen.entradas.map { $0.id }))
        case .gasto(let g):
            FormularioGasto(escapada: e, existente: g)
        case .gastoEnDia(let fecha):
            FormularioGasto(escapada: e, existente: nil, fechaInicial: fecha)
        case .camaraReto(let r):
            CamaraReto(reto: r)
                .ignoresSafeArea()
        case .fotoReto(let r):
            VisorFotoReto(retoId: r.id)
        case .billetes(let reservaId, let titulo):
            BilletesView(escapada: e, reservaId: reservaId, titulo: titulo)
        case .editar:
            NuevaEscapadaView(existente: e)
        case .horaPlan(let a):
            FormularioHoraPlan(actividad: a, escapada: e)
        case .opcion(let o):
            FormularioOpcion(opcion: o)
        case .itinerario:
            if almacen.esEmpresa {
                ItinerarioViajeroView(escapada: e)      // ItinerarioViajero.swift
            } else {
                ItinerarioFamiliaView(escapada: e)
            }
        case .ideaEnlace(let texto):
            IdeaDesdeEnlaceView(escapada: e, textoPegado: texto)
        case .regalo(let r):
            FormularioRegalo(escapada: e, existente: r)
        case .revision:
            // Cada aviso puede abrir el formulario que lo arregla.
            RevisionViajeView(escapada: e) { destino in
                abrirDespues(destino)
            }
        case .yAhoraQue:
            YAhoraQueView(escapada: e)
        case .regaloNuevo(let que):
            FormularioRegalo(escapada: e, existente: nil, queInicial: que)
        case .coche(let c):
            FormularioCoche(escapada: e, existente: c, esBorrador: noGuardado(c?.id, en: almacen.coches.map { $0.id }))
        case .fotosCoche(let c):
            FotosCocheView(escapada: e, coche: c)
        case .paradas:
            ParadasCaminoView(escapada: e)
        case .necesito(let cosa):
            NecesitoView(escapada: e, inicial: CosaNecesaria(rawValue: cosa) ?? .bano)
        case .revista:
            RevistaViajeView(escapada: e)
        case .visados:
            VisadosViajeView(escapada: e)
        case .anticipo(let a):
            FormularioAnticipo(escapada: e, existente: a)
        }
    }

    /// Cierra la ventana abierta y, cuando ya se ha ido, abre otra (desde la revisión del viaje).
    private func abrirDespues(_ destino: HojaDetalle) {
        hoja = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            hoja = destino
        }
    }
}

/// Pestañas de la ficha. Van fijas arriba, bajo el título, y su fondo sube por detrás
/// de la barra de arriba (que en la ficha no lleva fondo propio): parecen una sola banda.
struct SelectorPestanas: View {
    let pestanas: [PestanaDetalle]
    @Binding var seleccion: PestanaDetalle
    var esEmpresa: Bool = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(pestanas) { p in
                        let activa = seleccion == p
                        Button {
                            seleccion = p
                        } label: {
                            Label(p.titulo(empresa: esEmpresa), systemImage: p.icono)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(activa ? Color.white : Tema.tinta)
                                .background(activa ? Tema.coral : Tema.tarjeta, in: Capsule())
                                .overlay {
                                    Capsule()
                                        .strokeBorder(activa ? Color.clear : Tema.linea, lineWidth: 0.5)
                                }
                        }
                        .buttonStyle(.plain)
                        .id(p)
                        .accessibilityAddTraits(activa ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            // Que la pestaña elegida no se quede cortada en el borde de la pantalla.
            .onChange(of: seleccion) { _, nueva in
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(nueva, anchor: .center)
                }
            }
        }
        .background {
            // El mismo papel que la barra de pestañas de abajo.
            ZStack {
                Rectangle()
                    .fill(.bar)
                Tema.papel.opacity(0.9)
            }
            .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Tema.linea)
                .frame(height: 0.5)
        }
    }
}

/// Botón de una herramienta del viaje (bajo la portada de la ficha).
struct BotonHerramienta: View {
    let titulo: String
    let icono: String
    let accion: () -> Void

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous)
        Button(action: accion) {
            VStack(spacing: 6) {
                Image(systemName: icono)
                    .font(.title3)
                    .foregroundStyle(Tema.coral)
                    .frame(height: 26)
                Text(titulo)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Tema.tinta)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .background(Tema.tarjeta, in: forma)
            .overlay {
                forma.strokeBorder(Tema.linea, lineWidth: 0.5)
            }
            .contentShape(forma)
        }
        // Cada botón por su cuenta (con el estilo normal, la fila entera los pulsaría todos).
        .buttonStyle(.borderless)
    }
}

/// Portada de la ficha: la foto del destino a lo grande, con el título, las fechas y el tiempo.
/// En una sorpresa que aún no puedes ver: papel de regalo, la fecha en que se revela y la pista.
struct PortadaFicha: View {
    @ObservedObject private var tiempo = ServicioTiempo.compartido
    let escapada: Escapada
    let oculto: Bool

    var body: some View {
        let e = escapada
        VStack(alignment: .leading, spacing: 0) {
            PortadaDestino(destino: e.destino, pais: e.paisCodigo, emoji: e.icono,
                           oculta: oculto, tamanoEmoji: 76, emojiEnEsquina: true)
                .frame(height: 236)
                .overlay { Tema.veloFoto }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        Antetitulo(texto: antetitulo, color: Color.white.opacity(0.92))
                        Text(oculto ? "Plan sorpresa" : e.titulo)
                            .font(.titular(.largeTitle))
                            .foregroundStyle(Color.white)
                            .lineLimit(3)
                            .minimumScaleFactor(0.7)
                        if !oculto && !e.destino.isEmpty {
                            Label(e.destino, systemImage: "mappin.and.ellipse")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.92))
                                .lineLimit(1)
                        }
                    }
                    .padding(18)
                    .shadow(color: Color.black.opacity(0.3), radius: 8, x: 0, y: 2)
                }
                .overlay(alignment: .topLeading) {
                    if let texto = textoTiempo {
                        Text(texto)
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(12)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    // Autor y licencia de la foto (Wikimedia Commons), como en la web.
                    if !oculto {
                        CreditoFoto(destino: e.destino, pais: e.paisCodigo)
                    }
                }

            VStack(alignment: .leading, spacing: 8) {
                if oculto {
                    Label("Se revela el \(e.fechaRevelacion.formatted(date: .long, time: .omitted))", systemImage: "lock.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Tema.coral)
                    Text(e.pistaSorpresa.isEmpty ? "💡 Sin pista todavía" : "💡 Pista: \(e.pistaSorpresa)")
                        .font(.subheadline)
                        .foregroundStyle(Tema.tinta)
                    Text("El destino, el itinerario y las reservas se mantienen ocultos hasta entonces. ¡Que no se te escape nada!")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                } else {
                    Label("\(e.rangoFechasCorto) · \(e.totalDias) \(e.totalDias == 1 ? "día" : "días")", systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Tema.tinta)
                    // "🕐 En Londres son las 14:05 (1 h menos que aquí)" (solo si la hora es distinta).
                    TextoHoraDestino(escapada: e)
                    if e.esSorpresa {
                        Chip(texto: "🎁 Sorpresa · se revela el \(e.fechaRevelacion.formatted(date: .abbreviated, time: .omitted))", color: Tema.coral)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tarjetaRevista(radio: 24, sombra: false)
    }

    /// «Faltan 23 días», «¡Es mañana!», «En curso · día 2 de 5», «Escapada vivida».
    private var antetitulo: String {
        let e = escapada
        if oculto { return "Sorpresa" }
        if e.yaVivida { return "Escapada vivida" }
        if e.haEmpezado { return "En curso · día \(e.diaDeHoy ?? 1) de \(e.totalDias)" }
        return e.diasHastaInicio == 1 ? "¡Es mañana!" : "Faltan \(e.diasHastaInicio) días"
    }

    /// El tiempo de hoy (si estáis de viaje) o el del primer día (cuando ya hay previsión).
    /// En una sorpresa oculta nunca: el tiempo daría pistas del destino.
    private var textoTiempo: String? {
        let e = escapada
        guard !oculto, !e.yaVivida, let lat = e.latitud, let lon = e.longitud else { return nil }
        let fecha = e.haEmpezado ? Date() : e.fechaInicio
        guard let p = tiempo.prevision(lat: lat, lon: lon, fecha: fecha) else { return nil }
        return "\(e.haEmpezado ? "Hoy" : "Día 1") · \(p.emoji) \(p.textoTemperaturas)"
    }
}
