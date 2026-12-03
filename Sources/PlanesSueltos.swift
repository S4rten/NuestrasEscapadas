import SwiftUI
import EventKit

// ============================================================================
// PLANES DE UN DÍA (Próximas › + › Nuevo plan de un día)
// Teatro, cine, una cena, un concierto… Solo lo básico: qué, qué día, a qué
// hora (si la hay), dónde y una nota. No tienen retos, listas, sellos ni revista:
// no son escapadas. Se pueden añadir al calendario del iPhone.
// Colección de Firestore: parejas/{codigo}/planes/{id}
// (la web aún no los muestra).
// ============================================================================

struct PlanSuelto: Identifiable, Codable, Equatable {
    var id: String = nuevoId()
    var titulo: String = ""
    var emoji: String = "🎭"
    var fecha: Date = Date()        // el día; con `conHora`, también la hora
    var conHora: Bool = false
    var lugar: String = ""
    var notas: String = ""
    var creadoPorId: String = ""
    var creadoEn: Date = Date()

    enum CodingKeys: String, CodingKey {
        case id, titulo, emoji, fecha, conHora, lugar, notas, creadoPorId, creadoEn
    }

    /// Emojis para elegir rápido.
    static let emojis = ["🎭", "🎬", "🎵", "🍽️", "🍻", "⚽", "🎨", "🎉", "🏛️", "🧘", "🎳", "📍"]

    /// Ya pasó el día del plan.
    var yaPasado: Bool { Date() >= fecha.inicioDelDia.sumando(dias: 1) }

    /// «sáb 14 dic · 20:30» o «sáb 14 dic» (con el año si no es el actual).
    var textoCuando: String {
        let es = Locale(identifier: "es_ES")
        let cal = Calendar.current
        let conAno = cal.component(.year, from: fecha) != cal.component(.year, from: Date())
        var formato = Date.FormatStyle(locale: es).weekday(.abbreviated).day().month(.abbreviated)
        if conAno { formato = formato.year() }
        var texto = fecha.formatted(formato)
        if conHora {
            texto += " · " + fecha.formatted(Date.FormatStyle(locale: es).hour(.twoDigits(amPM: .omitted)).minute())
        }
        return texto
    }

    /// Días que faltan (0 = hoy; nil si ya pasó).
    var diasHasta: Int? {
        let dias = Calendar.current.dateComponents([.day], from: Date().inicioDelDia, to: fecha.inicioDelDia).day ?? 0
        return dias < 0 ? nil : dias
    }

    /// «Hoy», «Mañana», «En 5 días»… (nil si ya pasó).
    var cuentaAtras: String? {
        let dias = Calendar.current.dateComponents([.day], from: Date().inicioDelDia, to: fecha.inicioDelDia).day ?? 0
        switch dias {
        case ..<0: return nil
        case 0: return "Hoy"
        case 1: return "Mañana"
        default: return "En \(dias) días"
        }
    }

    /// Junta el día de `dia` con la hora de `hora` (sin hora: el principio del día).
    static func unir(dia: Date, hora: Date?) -> Date {
        let cal = Calendar.current
        guard let hora else { return dia.inicioDelDia }
        var c = cal.dateComponents([.year, .month, .day], from: dia)
        let h = cal.dateComponents([.hour, .minute], from: hora)
        c.hour = h.hour
        c.minute = h.minute
        return cal.date(from: c) ?? dia
    }
}

extension PlanSuelto {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.valor(.id, nuevoId())
        titulo = c.valor(.titulo, "")
        emoji = c.valor(.emoji, "🎭")
        fecha = c.valor(.fecha, Date())
        conHora = c.valor(.conHora, false)
        lugar = c.valor(.lugar, "")
        notas = c.valor(.notas, "")
        creadoPorId = c.valor(.creadoPorId, "")
        creadoEn = c.valor(.creadoEn, Date())
    }
}

extension Almacen {
    /// Planes de hoy en adelante, del más cercano al más lejano.
    var planesProximos: [PlanSuelto] {
        planes.filter { !$0.yaPasado }.sorted { $0.fecha < $1.fecha }
    }

    /// Planes ya pasados, del más reciente al más antiguo.
    var planesPasados: [PlanSuelto] {
        planes.filter(\.yaPasado).sorted { $0.fecha > $1.fecha }
    }
}

// MARK: - Planes y escapadas juntos, por fecha (Próximas)

/// Lo que sale en Próximas: escapadas y planes de un día mezclados en orden de fecha.
enum ElementoProximo: Identifiable {
    case escapada(Escapada)
    case plan(PlanSuelto)

    var id: String {
        switch self {
        case .escapada(let e): return "escapada-" + e.id
        case .plan(let p): return "plan-" + p.id
        }
    }

    /// El día en que empieza.
    var dia: Date {
        switch self {
        case .escapada(let e): return e.fechaInicio.inicioDelDia
        case .plan(let p): return p.fecha.inicioDelDia
        }
    }

    private var hora: Date {
        switch self {
        case .escapada(let e): return e.fechaInicio
        case .plan(let p): return p.fecha
        }
    }

    var esPlan: Bool {
        if case .plan = self { return true }
        return false
    }

    var escapada: Escapada? {
        if case .escapada(let e) = self { return e }
        return nil
    }

    /// Por día; el mismo día, primero el plan (el teatro antes de salir de viaje,
    /// o una cena ese mismo día) y después por hora.
    static func ordenar(escapadas: [Escapada], planes: [PlanSuelto]) -> [ElementoProximo] {
        let todos = escapadas.map { ElementoProximo.escapada($0) } + planes.map { ElementoProximo.plan($0) }
        return todos.sorted { a, b in
            if a.dia != b.dia { return a.dia < b.dia }
            if a.esPlan != b.esPlan { return a.esPlan }
            return a.hora < b.hora
        }
    }
}

// MARK: - Calendario

extension Calendario {
    private static func clavePlan(_ id: String) -> String { "planes_calendario_\(id)" }

    /// Cuándo se añadió este plan al calendario desde este iPhone.
    static func fechaAnadida(plan id: String) -> Date? {
        UserDefaults.standard.object(forKey: clavePlan(id)) as? Date
    }

    /// Con hora: evento de 2 h con aviso 1 h antes. Sin hora: todo el día.
    static func anadir(_ plan: PlanSuelto) async throws {
        let store = EKEventStore()
        let permitido = try await store.requestWriteOnlyAccessToEvents()
        guard permitido, let calendario = store.defaultCalendarForNewEvents else { throw ErrorCalendario.sinPermiso }

        let evento = EKEvent(eventStore: store)
        evento.calendar = calendario
        evento.title = "\(plan.emoji) \(plan.titulo)"
        if plan.conHora {
            evento.startDate = plan.fecha
            evento.endDate = plan.fecha.addingTimeInterval(2 * 3600)
            evento.addAlarm(EKAlarm(relativeOffset: -3600))
        } else {
            evento.startDate = plan.fecha.inicioDelDia
            evento.endDate = plan.fecha.inicioDelDia
            evento.isAllDay = true
        }
        if !plan.lugar.recortado.isEmpty { evento.location = plan.lugar }
        evento.notes = [plan.notas.recortado, "Añadido desde Nuestras Escapadas"]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        try store.save(evento, span: .thisEvent, commit: true)
        UserDefaults.standard.set(Date(), forKey: clavePlan(plan.id))
    }
}

// MARK: - Portada, fila y tarjeta grande (en Próximas, con la plantilla de las escapadas)

/// La foto del plan según su emoji (FotosPlanes.swift). Debajo queda su degradado
/// con el emoji, que es lo que se ve mientras carga o si la foto no llega.
struct PortadaPlan: View {
    let plan: PlanSuelto
    var tamanoEmoji: CGFloat = 46
    var emojiEnEsquina = false
    /// Ancho que se pide a Commons (500 en la fila, 1280 en la tarjeta grande).
    var anchoFoto = 500

    var body: some View {
        Rectangle()
            .fill(Tema.degradado(para: plan.titulo))
            .overlay(alignment: emojiEnEsquina ? .topTrailing : .center) {
                Text(plan.emoji)
                    .font(.system(size: tamanoEmoji))
                    .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 3)
                    .padding(emojiEnEsquina ? 16 : 0)
            }
            .overlay {
                FotoPlan(plan: plan, ancho: anchoFoto)
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Igual que la fila de una escapada (FilaEscapada).
struct FilaPlanSuelto: View {
    let plan: PlanSuelto

    var body: some View {
        HStack(spacing: 14) {
            PortadaPlan(plan: plan, tamanoEmoji: 28)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(plan.titulo)
                    .font(.titular(.headline))
                    .foregroundStyle(Tema.tinta)
                    .lineLimit(1)
                Text(plan.lugar.recortado.isEmpty ? "Plan de un día" : plan.lugar)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
                    .lineLimit(1)
                Text(plan.textoCuando)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Tema.tintaSuave)
            }
            Spacer(minLength: 0)
            if let dias = plan.diasHasta {
                Chip(texto: dias == 0 ? "¡Hoy!" : "En \(dias) d", color: Tema.coral)
            }
        }
        .padding(12)
        .tarjetaRevista(radio: 20)
        .accessibilityElement(children: .combine)
    }
}

/// Igual que la tarjeta de la próxima escapada (TarjetaCuentaAtras), con la cuenta atrás.
struct TarjetaCuentaAtrasPlan: View {
    let plan: PlanSuelto

    var body: some View {
        // Sin hora, se cuenta hasta el principio del día.
        let objetivo = plan.conHora ? plan.fecha : plan.fecha.inicioDelDia
        let subtitulo = plan.lugar.recortado.isEmpty ? plan.textoCuando : "\(plan.lugar) · \(plan.textoCuando)"

        VStack(alignment: .leading, spacing: 0) {
            PortadaPlan(plan: plan, tamanoEmoji: 64, emojiEnEsquina: true, anchoFoto: 1280)
                .frame(height: 210)
                .overlay { Tema.veloFoto }
                .overlay(alignment: .topLeading) {
                    Text("Foto: Wikimedia Commons")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .shadow(color: Color.black.opacity(0.4), radius: 2)
                        .padding(8)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Antetitulo(texto: "Próximo plan", color: Color.white.opacity(0.9))
                        Text(plan.titulo)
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

            TimelineView(.periodic(from: .now, by: 30)) { contexto in
                let resto = Int(objetivo.timeIntervalSince(contexto.date))
                if resto <= 0 {
                    Label("¡Es hoy! A disfrutar", systemImage: "sparkles")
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
            .padding(18)
        }
        .tarjetaRevista(radio: 26)
    }
}

// MARK: - Crear, ver y cambiar un plan

struct FormularioPlanSuelto: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let existente: PlanSuelto?

    @State private var titulo: String
    @State private var emoji: String
    @State private var dia: Date
    @State private var conHora: Bool
    @State private var hora: Date
    @State private var lugar: String
    @State private var notas: String
    @State private var confirmarBorrado = false
    @State private var anadiendo = false
    @State private var avisoCalendario: String? = nil
    @State private var cerrarTrasAviso = false

    init(existente: PlanSuelto?) {
        self.existente = existente
        let p = existente ?? PlanSuelto()
        _titulo = State(initialValue: p.titulo)
        _emoji = State(initialValue: p.emoji)
        _dia = State(initialValue: p.fecha)
        _conHora = State(initialValue: existente == nil ? true : p.conHora)
        // Plan nuevo: a las 20:00 por defecto (lo típico para teatro o cine).
        let horaInicial = existente == nil
            ? (Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: Date()) ?? Date())
            : p.fecha
        _hora = State(initialValue: horaInicial)
        _lugar = State(initialValue: p.lugar)
        _notas = State(initialValue: p.notas)
    }

    private var listo: Bool { !titulo.recortado.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Qué plan es (teatro, cine, cena…)", text: $titulo)
                        .font(.titular(.headline))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PlanSuelto.emojis, id: \.self) { e in
                                Button {
                                    emoji = e
                                } label: {
                                    Text(e)
                                        .font(.title2)
                                        .cajaEscalable(44, relativoA: .title2)
                                        .background(
                                            Circle().fill(e == emoji ? Tema.coralSuave : Color.clear)
                                        )
                                        .overlay(
                                            Circle().strokeBorder(e == emoji ? Tema.coral : Color.clear, lineWidth: 2)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(e == emoji ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("Cuándo") {
                    DatePicker("Día", selection: $dia, displayedComponents: .date)
                    Toggle("A una hora concreta", isOn: $conHora)
                    if conHora {
                        DatePicker("Hora", selection: $hora, displayedComponents: .hourAndMinute)
                    }
                }

                Section("Dónde") {
                    TextField("Sitio (opcional)", text: $lugar)
                    if !lugar.recortado.isEmpty, let url = urlMapa(consulta: lugar) {
                        Link(destination: url) {
                            Label("Ver en Mapas", systemImage: "map")
                        }
                        .tint(Tema.coral)
                    }
                }

                Section("Notas") {
                    TextField("Entradas, con quién quedáis…", text: $notas, axis: .vertical)
                        .lineLimit(2...6)
                }

                Section {
                    Button {
                        Task { await anadirAlCalendario() }
                    } label: {
                        HStack {
                            Label(existente.flatMap { Calendario.fechaAnadida(plan: $0.id) } == nil
                                  ? "Añadir al calendario" : "Volver a añadir al calendario",
                                  systemImage: "calendar.badge.plus")
                            Spacer()
                            if anadiendo { ProgressView() }
                        }
                    }
                    .disabled(!listo || anadiendo)
                    .tint(Tema.coral)
                } footer: {
                    if let p = existente, let cuando = Calendario.fechaAnadida(plan: p.id) {
                        Text("Ya lo añadiste el \(cuando.formatted(date: .abbreviated, time: .omitted)) desde este iPhone.")
                    } else {
                        Text(conHora ? "Con aviso 1 hora antes." : "Como evento de todo el día.")
                    }
                }

                if existente != nil {
                    Section {
                        Button("Borrar plan", role: .destructive) {
                            confirmarBorrado = true
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Tema.papel)
            .navigationTitle(existente == nil ? "Nuevo plan" : "Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        guardar()
                        dismiss()
                    }
                    .disabled(!listo)
                }
            }
            .confirmationDialog("¿Borrar este plan?", isPresented: $confirmarBorrado, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    if let p = existente { almacen.borrar(id: p.id, de: .planes) }
                    dismiss()
                }
            } message: {
                Text("Se borra para los dos. Si lo añadiste al calendario, allí sigue.")
            }
            .alert(avisoCalendario ?? "", isPresented: Binding(
                get: { avisoCalendario != nil },
                set: { if !$0 { avisoCalendario = nil } }
            )) {
                Button("Vale") {
                    if cerrarTrasAviso { dismiss() }
                }
            }
        }
    }

    /// El plan con lo que hay escrito ahora mismo.
    private func construir() -> PlanSuelto {
        var p = existente ?? PlanSuelto()
        p.titulo = titulo.recortado
        p.emoji = emoji
        p.conHora = conHora
        p.fecha = PlanSuelto.unir(dia: dia, hora: conHora ? hora : nil)
        p.lugar = lugar.recortado
        p.notas = notas.recortado
        if existente == nil {
            p.creadoPorId = sesion.miId
            p.creadoEn = Date()
        }
        return p
    }

    private func guardar() {
        almacen.guardar(construir(), en: .planes)
    }

    /// Guarda el plan (así no se pierde lo escrito) y lo añade al calendario.
    private func anadirAlCalendario() async {
        let plan = construir()
        almacen.guardar(plan, en: .planes)
        anadiendo = true
        defer { anadiendo = false }
        do {
            try await Calendario.anadir(plan)
            cerrarTrasAviso = true
            avisoCalendario = "Añadido al calendario y guardado"
        } catch {
            cerrarTrasAviso = false
            avisoCalendario = error.localizedDescription
        }
    }
}
