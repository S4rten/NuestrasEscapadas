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

    var body: some View {
        if let escapada = almacen.escapada(escapadaId) {
            contenido(escapada)
        } else {
            ContentUnavailableView("Esta escapada ya no existe", systemImage: "questionmark.folder")
        }
    }

    @ViewBuilder
    private func contenido(_ e: Escapada) -> some View {
        let oculto = e.sorpresaOculta(para: sesion.miId)
        let activa: PestanaDetalle = (pestana == .recuerdo && !e.yaVivida) ? .plan : pestana
        let pestanasVisibles = PestanaDetalle.allCases.filter { $0 != .recuerdo || e.yaVivida }

        List {
            if !red.hayConexion || almacen.subidaRetrasada || almacen.nubeConProblemas {
                Section {
                    BannerSinConexion()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            Section {
                cabecera(e, oculto: oculto)
            }

            // Si la revisión del viaje encuentra algo importante (RevisionViaje.swift).
            if !oculto && !e.yaVivida {
                TarjetaRevision(escapada: e) { hoja = .revision }
            }

            if oculto {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "eye.slash.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        Text("El destino, el itinerario y las reservas se mantienen ocultos hasta el \(e.fechaRevelacion.formatted(date: .long, time: .omitted)). ¡Que no se te escape nada!")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("Sorpresa protegida")
                }

                ListaSecciones(escapada: e, mostrarIdeas: false)
            } else {
                Section {
                    SelectorPestanas(pestanas: pestanasVisibles, seleccion: $pestana)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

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
                    // Conciertos, partidos y espectáculos de esos días (EventosDestino.swift).
                    SeccionEventosDestino(escapada: e)
                    ListaSecciones(escapada: e, mostrarIdeas: true, hoja: $hoja)
                    SeccionRegalos(escapada: e, hoja: $hoja)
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
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(oculto ? "Plan sorpresa" : e.titulo)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !oculto {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            hoja = .editar
                        } label: {
                            Label("Editar escapada", systemImage: "pencil")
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
                            Label("Itinerario para la familia", systemImage: "paperplane")
                        }
                        // Busca fallos: noches sin hotel, choques de horario… (RevisionViaje.swift)
                        Button {
                            hoja = .revision
                        } label: {
                            Label("Revisar el viaje", systemImage: "checkmark.seal")
                        }
                        // Sitios cerca que no tenéis ni en la lista ni en el plan (YAhoraQue.swift)
                        Button {
                            hoja = .yAhoraQue
                        } label: {
                            Label("¿Y ahora qué? Cerca de aquí", systemImage: "sparkle.magnifyingglass")
                        }
                        // Baño, farmacia, cajero, súper o consigna más cerca (Necesito.swift).
                        Button {
                            hoja = .necesito(CosaNecesaria.bano.rawValue)
                        } label: {
                            Label("Necesito… (baño, farmacia, cajero)", systemImage: "cross.case")
                        }
                        // Si vais en coche: sitios que merecen una parada (ParadasCamino.swift).
                        Button {
                            hoja = .paradas
                        } label: {
                            Label("Paradas por el camino", systemImage: "signpost.right")
                        }
                        Button(role: .destructive) {
                            confirmandoBorrado = true
                        } label: {
                            Label("Eliminar escapada", systemImage: "trash")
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
        .confirmationDialog("¿Eliminar esta escapada?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Eliminar para los dos", role: .destructive) {
                almacen.borrarEscapada(e)
                dismiss()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borrarán las reservas con sus billetes, gastos, listas, retos con sus fotos y recuerdos de este viaje en los dos iPhones.")
        }
        .confirmationDialog("Ya la añadiste al Calendario", isPresented: $confirmandoCalendario, titleVisibility: .visible) {
            Button("Añadir otra vez") { anadirAlCalendario(e) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se añadió el \(Calendario.fechaAnadida(e.id)?.formatted(date: .abbreviated, time: .shortened) ?? "—"). Si vuelves a añadirla, los eventos saldrán repetidos (borra antes los antiguos si has cambiado algo).")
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
                let n = try await Calendario.anadir(e, almacen: almacen)
                mensajeCalendario = "Añadidos \(n) \(n == 1 ? "evento" : "eventos") a tu calendario, con avisos antes de vuelos, trenes y planes."
            } catch {
                mensajeCalendario = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func cabecera(_ e: Escapada, oculto: Bool) -> some View {
        HStack(spacing: 14) {
            Text(oculto ? "🎁" : e.icono)
                .font(.largeTitle)
            VStack(alignment: .leading, spacing: 4) {
                if oculto {
                    Text("Plan sorpresa")
                        .font(.title3.bold())
                    Text("🔒 Se revela el \(e.fechaRevelacion.formatted(date: .abbreviated, time: .omitted))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(e.pistaSorpresa.isEmpty ? "💡 Sin pista todavía" : "💡 Pista: \(e.pistaSorpresa)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(e.titulo)
                        .font(.title3.bold())
                    Text("📍 \(e.destino)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("🗓️ \(e.fechaInicio.formatted(date: .abbreviated, time: .omitted)) – \(e.fechaFin.formatted(date: .abbreviated, time: .omitted)) (\(e.totalDias) \(e.totalDias == 1 ? "día" : "días"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    // "🕐 En Londres son las 14:05 (1 h menos que aquí)" (solo si la hora es distinta).
                    TextoHoraDestino(escapada: e)
                    if e.esSorpresa {
                        Chip(texto: "🎁 Sorpresa · se revela el \(e.fechaRevelacion.formatted(date: .abbreviated, time: .omitted))")
                    }
                }
            }
        }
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
            ItinerarioFamiliaView(escapada: e)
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

struct SelectorPestanas: View {
    let pestanas: [PestanaDetalle]
    @Binding var seleccion: PestanaDetalle

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(pestanas) { p in
                    Button {
                        seleccion = p
                    } label: {
                        Label(p.rawValue, systemImage: p.icono)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(seleccion == p ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                            .foregroundStyle(seleccion == p ? Color.white : Color.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}
