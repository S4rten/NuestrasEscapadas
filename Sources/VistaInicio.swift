import SwiftUI

// ============================================================================
// PANTALLA PRINCIPAL: pestañas Próximas · Mapa · Recuerdos · Deseos
// ============================================================================

struct InicioView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var red = MonitorConexion.compartido
    @State private var mostrandoNueva = false
    @State private var mostrandoAjustes = false
    @State private var mostrandoNovedades = false
    @State private var mostrandoPlan = false

    /// Pestaña visible y un contador por pestaña: al salir de una pestaña se le
    /// cambia la identidad, así que al volver aparece cerrada desde el principio
    /// (sin la escapada, estadística o ventana que tuvieras abierta).
    @State private var pestana = 0
    @State private var reinicios = [0, 0, 0, 0]
    /// Lo abierto en Próximas (para llevar a una escapada al tocar su aviso).
    @State private var rutaProximas = NavigationPath()
    @ObservedObject private var avisos = Avisos.compartido

    var body: some View {
        TabView(selection: $pestana) {
            NavigationStack(path: $rutaProximas) {
                ProximasView(mostrandoNueva: $mostrandoNueva)
                    // Con varios espacios, el título dice en cuál estás («Escapadas con amigos»).
                    .navigationTitle(sesion.espacios.count > 1 ? (sesion.espacioActual?.tituloVisible ?? "Escapadas") : "Escapadas")
                    .toolbar {
                        // Cambiar de espacio (la pareja, los amigos…) o añadir otro (Espacios.swift).
                        ToolbarItem(placement: .topBarLeading) {
                            SelectorEspacio()
                        }
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                mostrandoAjustes = true
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        // Verde solo si la nube ha contestado; rojo si algo la bloquea.
                                        .fill(almacen.nubeConProblemas ? Color.red : (almacen.nubeAlDia && red.hayConexion ? Tema.salvia : Tema.ambar))
                                        .frame(width: 8, height: 8)
                                    Text(sesion.miNombre)
                                        .font(.caption.bold())
                                }
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            BotonNovedades {
                                mostrandoNovedades = true
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            // Escapada (varios días, con todo) o plan de un día (teatro, cine…).
                            // En una empresa no hay planes de un día: el + crea un viaje.
                            if !almacen.capacidades.planesDeUnDia {
                                Button {
                                    mostrandoNueva = true
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title3)
                                }
                                .accessibilityLabel("Nuevo viaje")
                            } else {
                            Menu {
                                Button {
                                    mostrandoNueva = true
                                } label: {
                                    Label("Nueva escapada", systemImage: "airplane")
                                }
                                Button {
                                    mostrandoPlan = true
                                } label: {
                                    Label("Nuevo plan de un día", systemImage: "ticket")
                                }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
                            }
                            .accessibilityLabel("Añadir")
                            }
                        }
                    }
            }
            .id(reinicios[0])
            .tabItem { Label("Próximas", systemImage: "calendar") }
            .tag(0)

            NavigationStack {
                MapaView()
                    .navigationTitle("Nuestro mapa")
            }
            .id(reinicios[1])
            .tabItem { Label("Mapa", systemImage: "map.fill") }
            .tag(1)

            NavigationStack {
                YaVividoView()
                    .navigationTitle("Recuerdos")
            }
            .id(reinicios[2])
            .tabItem { Label("Recuerdos", systemImage: "heart.fill") }
            .tag(2)

            // En una empresa no hay lista de deseos (Empresa.swift).
            if almacen.capacidades.deseos {
                NavigationStack {
                    DeseosView()
                        .navigationTitle("Deseos")
                }
                .id(reinicios[3])
                .tabItem { Label("Deseos", systemImage: "star.fill") }
                .tag(3)
            }
        }
        .onChange(of: pestana) { anterior, _ in
            if reinicios.indices.contains(anterior) {
                reinicios[anterior] += 1
            }
            if anterior == 0 { rutaProximas = NavigationPath() }
        }
        // Al tocar un aviso: su escapada (en la pestaña que toca) o su plan de un día.
        .onAppear { irAlAviso() }
        .onChange(of: avisos.escapadaPendiente) { _, _ in irAlAviso() }
        .onChange(of: avisos.planPendiente) { _, nuevo in
            if nuevo != nil && pestana != 0 { pestana = 0 }
        }
        // ¡Sello conseguido! al terminar una escapada (SelloConseguido.swift).
        .avisoSelloConseguido()
        .sheet(isPresented: $mostrandoNueva) {
            NuevaEscapadaView(existente: nil)
        }
        .sheet(isPresented: $mostrandoPlan) {
            FormularioPlanSuelto(existente: nil)
        }
        .sheet(isPresented: $mostrandoAjustes) {
            AjustesView()
        }
        .sheet(isPresented: $mostrandoNovedades) {
            NovedadesView()
        }
    }

    /// Abre en Próximas la ficha de la escapada del aviso tocado. La pestaña de la ficha
    /// la pone la propia ficha (DetalleEscapadaView), que también borra lo pendiente.
    private func irAlAviso() {
        guard let a = avisos.escapadaPendiente else { return }
        if pestana != 0 { pestana = 0 }
        var ruta = NavigationPath()
        ruta.append(a.id)
        rutaProximas = ruta
    }
}

// ============================================================================
// PRÓXIMAS
// ============================================================================

/// Fecha propuesta para crear una escapada desde una fecha especial.
private struct FechaParaNueva: Identifiable {
    let id = UUID()
    let fecha: Date
}

struct ProximasView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Binding var mostrandoNueva: Bool
    @State private var nuevaConFecha: FechaParaNueva? = nil
    /// Plan de un día abierto para verlo o cambiarlo (PlanesSueltos.swift).
    @State private var planAbierto: PlanSuelto? = nil
    /// Plan sorpresa que aún no se puede ver: solo sale cuándo se desvela (y la pista).
    @State private var sorpresaTocada: PlanSuelto? = nil
    @State private var verPlanesPasados = false
    /// Para abrir lo que dice un aviso tocado (Avisos.swift).
    @ObservedObject private var avisos = Avisos.compartido
    /// Para la transición zoom de la tarjeta a la ficha (iOS 18; TransicionZoom.swift).
    @Namespace private var zoom

    private var proximas: [Escapada] {
        almacen.escapadas
            .filter { !$0.yaVivida }
            .sorted { $0.fechaInicio < $1.fechaInicio }
    }

    /// Viaje en curso (modo "Hoy"), si lo hay y no es una sorpresa oculta para mí.
    private var enCurso: Escapada? {
        proximas.first { $0.diaDeHoy != nil && !$0.sorpresaOculta(para: sesion.miId) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                BannerSinConexion()

                // La app caduca pronto o en mitad de un viaje (CaducidadFirma.swift).
                AvisoCaducidadApp()

                // «Un iPhone quiere entrar» con el espacio cerrado (PedirEntrada.swift).
                // En una empresa, solo a los gestores.
                if almacen.soyGestor {
                    TarjetaSolicitudesEntrada()
                }

                if case .error(let mensaje) = almacen.estado {
                    BannerError(mensaje: mensaje)
                }

                // Este iPhone no puede entrar (espacio cerrado): pedir permiso (PedirEntrada.swift).
                if almacen.accesoDenegado {
                    TarjetaPedirEntrada(codigo: sesion.codigo, miId: sesion.miId, nombre: sesion.miNombre)
                }

                if let hoy = enCurso {
                    NavigationLink(value: hoy.id) {
                        TarjetaHoy(escapada: hoy)
                            .origenZoom(hoy.id, en: zoom)
                    }
                    .buttonStyle(.plain)
                }

                // Escapadas y planes de un día juntos, por fecha. El viaje en curso
                // ya sale como "Hoy": no se repite debajo.
                let restantes = proximas.filter { $0.id != enCurso?.id }
                // En una empresa no hay planes de un día.
                let linea = ElementoProximo.ordenar(escapadas: restantes,
                                                    planes: almacen.capacidades.planesDeUnDia ? almacen.planesProximos : [])
                let siguientes = Array(linea.dropFirst())

                TarjetaFechaEspecial { fecha in
                    nuevaConFecha = FechaParaNueva(fecha: fecha)
                }

                // Lo primero que toca (escapada o plan de un día) va en la tarjeta grande
                // con la cuenta atrás; lo demás, debajo y mezclado por fecha.
                if let primero = linea.first {
                    switch primero {
                    case .escapada(let primera):
                        NavigationLink(value: primera.id) {
                            TarjetaCuentaAtras(escapada: primera)
                                .origenZoom(primera.id, en: zoom)
                        }
                        .buttonStyle(.plain)
                    case .plan(let plan):
                        Button {
                            abrir(plan)
                        } label: {
                            TarjetaCuentaAtrasPlan(plan: plan)
                        }
                        .buttonStyle(.plain)
                    }

                    if !siguientes.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Antetitulo(texto: "En el horizonte")
                                .padding(.horizontal, 4)
                                .padding(.top, 6)

                            ForEach(siguientes) { elemento in
                                fila(elemento)
                            }
                        }
                    }
                } else if !almacen.escapadasCargadas {
                    ProgressView("Conectando…")
                        .padding(.top, 60)
                } else if enCurso == nil {
                    ContentUnavailableView {
                        Label(almacen.esEmpresa ? "Sin viajes próximos" : "Sin escapadas próximas", systemImage: "airplane")
                    } description: {
                        Text(almacen.esEmpresa
                             ? "Añade el próximo viaje de trabajo con el +."
                             : "Añade vuestro próximo viaje con el +. Para teatro, cine o una cena, elegid «Nuevo plan de un día».")
                    } actions: {
                        Button(almacen.esEmpresa ? "Crear viaje" : "Crear escapada") {
                            mostrandoNueva = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 40)
                }

                // Planes de un día ya pasados: plegados al final.
                let pasados = almacen.capacidades.planesDeUnDia ? almacen.planesPasados : []
                if !pasados.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { verPlanesPasados.toggle() }
                        } label: {
                            Label(verPlanesPasados ? "Ocultar los planes pasados" : "Planes pasados (\(pasados.count))",
                                  systemImage: verPlanesPasados ? "chevron.up" : "chevron.down")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 4)
                        }
                        .tint(Tema.coral)

                        if verPlanesPasados {
                            ForEach(pasados) { plan in
                                Button {
                                    abrir(plan)
                                } label: {
                                    FilaPlanSuelto(plan: plan)
                                        .opacity(0.65)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Hucha común para el próximo viaje. En una empresa, el panel de visados
                // para los gestores (Empresa.swift).
                if almacen.escapadasCargadas {
                    if almacen.capacidades.visados && almacen.soyGestor { TarjetaPanelVisados() }
                    if almacen.capacidades.hucha { TarjetaHucha() }
                }
            }
            .padding()
            // Un día nuevo: todo se vuelve a calcular, también «Mañana», «En 3 días», la
            // tarjeta de «Hoy» y lo que ya pasó.
            .id(almacen.dia)
        }
        .background(Tema.papel)
        .navigationDestination(for: String.self) { id in
            DetalleEscapadaView(escapadaId: id)
                .destinoZoom(id, en: zoom)
        }
        .sheet(item: $nuevaConFecha) { f in
            NuevaEscapadaView(existente: nil, fechaSugerida: f.fecha)
        }
        .sheet(item: $planAbierto) { plan in
            FormularioPlanSuelto(existente: plan)
        }
        .alert("🎁 Plan sorpresa", isPresented: Binding(get: { sorpresaTocada != nil },
                                                      set: { if !$0 { sorpresaTocada = nil } })) {
            Button("¡Qué ganas!", role: .cancel) {}
        } message: {
            if let p = sorpresaTocada {
                Text("\(p.textoCuando). \(p.textoRevelacion).\(p.notas.isEmpty ? "" : "\n\n\(p.notas)")")
            }
        }
        // Al tocar el aviso de un plan de un día se abre ese plan.
        .onAppear { abrirPlanDelAviso() }
        .onChange(of: avisos.planPendiente) { _, _ in abrirPlanDelAviso() }
        .onChange(of: almacen.planes.count) { _, _ in abrirPlanDelAviso() }
    }

    /// Abre el plan o, si es una sorpresa que aún no se puede ver, solo cuándo se desvela.
    /// (Con la copia tapada no se abre el formulario: al guardar se perdería el plan de verdad.)
    private func abrir(_ plan: PlanSuelto) {
        if plan.tapado {
            sorpresaTocada = plan
        } else if let real = almacen.planes.first(where: { $0.id == plan.id }) {
            planAbierto = real
        } else {
            planAbierto = plan
        }
    }

    private func abrirPlanDelAviso() {
        guard let id = avisos.planPendiente else { return }
        let visible = almacen.planesProximos.first { $0.id == id }
            ?? almacen.planesPasados.first { $0.id == id }
        guard let plan = visible else { return }        // aún no ha llegado: se reintenta al llegar
        avisos.planPendiente = nil
        abrir(plan)
    }

    /// Una fila de la línea de Próximas: escapada (abre su ficha) o plan (abre el plan).
    @ViewBuilder
    private func fila(_ elemento: ElementoProximo) -> some View {
        switch elemento {
        case .escapada(let escapada):
            NavigationLink(value: escapada.id) {
                FilaEscapada(escapada: escapada)
                    .origenZoom(escapada.id, en: zoom)
            }
            .buttonStyle(.plain)
        case .plan(let plan):
            Button {
                abrir(plan)
            } label: {
                FilaPlanSuelto(plan: plan)
            }
            .buttonStyle(.plain)
        }
    }
}

struct TarjetaCuentaAtras: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    let escapada: Escapada

    var body: some View {
        let oculto = escapada.sorpresaOculta(para: sesion.miId)
        let objetivo = almacen.primeraSalida(de: escapada) ?? escapada.fechaInicio.inicioDelDia
        let tareas = almacen.checklistDe(escapada.id)
        let hechas = tareas.filter { $0.completado }.count
        let textoPista = escapada.pistaSorpresa.isEmpty
            ? "Se revela el \(escapada.fechaRevelacion.formatted(date: .abbreviated, time: .omitted))"
            : "💡 Pista: \(escapada.pistaSorpresa)"

        let antetitulo = oculto ? "Sorpresa" : (escapada.haEmpezado ? "En curso" : "Próxima parada")
        let subtitulo = oculto ? "🔒 Destino secreto" : "\(escapada.destino) · \(escapada.rangoFechasCorto)"

        VStack(alignment: .leading, spacing: 0) {
            // Portada: la foto del destino con el título encima, como en una revista.
            PortadaDestino(destino: escapada.destino, pais: escapada.paisCodigo, emoji: escapada.icono,
                           oculta: oculto, tamanoEmoji: 64, emojiEnEsquina: true)
                .frame(height: 210)
                .overlay { Tema.veloFoto }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Antetitulo(texto: antetitulo, color: Color.white.opacity(0.9))
                        Text(oculto ? "Plan sorpresa" : escapada.titulo)
                            .font(.titular(.title))
                            .foregroundStyle(Color.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        Text(subtitulo)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(18)
                    .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
                }
                .overlay(alignment: .topLeading) {
                    PuntoNovedad(escapadaId: escapada.id)
                        .padding(14)
                }

            VStack(alignment: .leading, spacing: 16) {
                if oculto {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.fill")
                            .font(.subheadline)
                            .foregroundStyle(Tema.coral)
                            .cajaEscalable(34, relativoA: .subheadline)
                            .background(Tema.coralSuave, in: Circle())
                        Text(textoPista)
                            .font(.subheadline)
                            .foregroundStyle(Tema.tinta)
                        Spacer(minLength: 0)
                    }
                }

                TimelineView(.periodic(from: .now, by: 30)) { contexto in
                    let resto = Int(objetivo.timeIntervalSince(contexto.date))
                    if resto <= 0 {
                        Label("¡Ya estáis de escapada!", systemImage: "sparkles")
                            .font(.titular(.headline))
                            .foregroundStyle(Tema.coral)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Tema.coralSuave, in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
                    } else {
                        let dias = resto / 86400
                        let horas = (resto % 86400) / 3600
                        let minutos = (resto % 3600) / 60
                        HStack(spacing: 10) {
                            CajaContador(valor: "\(dias)", etiqueta: dias == 1 ? "Día" : "Días", destacado: true)
                            CajaContador(valor: String(format: "%02d", horas), etiqueta: "Horas", destacado: false)
                            CajaContador(valor: String(format: "%02d", minutos), etiqueta: "Minutos", destacado: false)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Preparativos listos")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Tema.tintaSuave)
                        Spacer()
                        Text("\(hechas)/\(tareas.count)")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(Tema.coral)
                    }
                    BarraProgreso(valor: tareas.isEmpty ? 0 : Double(hechas) / Double(tareas.count))
                }
            }
            .padding(18)
        }
        .tarjetaRevista(radio: 26)
    }
}

struct CajaContador: View {
    let valor: String
    let etiqueta: String
    let destacado: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(valor)
                .font(.cifra(.title))
                .foregroundStyle(destacado ? Color.white : Tema.tinta)
            Text(etiqueta)
                .font(.caption2.weight(.medium))
                .foregroundStyle(destacado ? Color.white.opacity(0.9) : Tema.tintaSuave)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(destacado ? Tema.coral : Tema.caja, in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
    }
}

struct FilaEscapada: View {
    @EnvironmentObject var sesion: Sesion
    let escapada: Escapada

    var body: some View {
        let oculto = escapada.sorpresaOculta(para: sesion.miId)
        let dias = escapada.diasHastaInicio

        HStack(spacing: 14) {
            // Miniatura con la foto del destino (o su degradado con el emoji).
            PortadaDestino(destino: escapada.destino, pais: escapada.paisCodigo, emoji: escapada.icono,
                           oculta: oculto, tamanoEmoji: 28)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(oculto ? "Plan sorpresa" : escapada.titulo)
                    .font(.titular(.headline))
                    .foregroundStyle(Tema.tinta)
                    .lineLimit(1)
                Text(oculto ? "🔒 \(escapada.pistaSorpresa.isEmpty ? "Destino secreto" : escapada.pistaSorpresa)" : escapada.destino)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
                    .lineLimit(1)
                if !oculto {
                    Text(escapada.rangoFechasCorto)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
            Spacer(minLength: 0)
            PuntoNovedad(escapadaId: escapada.id)
            Chip(texto: escapada.haEmpezado ? "En curso" : (dias == 0 ? "¡Hoy!" : "En \(dias) d"), color: Tema.coral)
        }
        .padding(12)
        .tarjetaRevista(radio: 20)
    }
}
