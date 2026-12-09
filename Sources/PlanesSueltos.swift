import SwiftUI
import EventKit
import CoreLocation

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
    /// El sitio exacto, si se eligió de la lista al escribirlo (para el tiempo y «Cómo llegar»).
    var latitud: Double? = nil
    var longitud: Double? = nil
    var direccion: String = ""
    /// El «lugar» con el que se eligió ese sitio: si luego se cambia el texto (por ejemplo,
    /// desde la web, que no tiene la lista), esas coordenadas ya no valen.
    var lugarSituado: String = ""
    var creadoPorId: String = ""
    var creadoEn: Date = Date()
    /// Plan sorpresa: la otra persona solo ve el día (y la hora) hasta unas horas antes.
    var esSorpresa: Bool = false
    var pistaSorpresa: String = ""
    /// Cuántas horas antes se desvela (antes de la hora o, sin hora, del principio del día).
    var horasRevelarAntes: Int = 3
    /// Solo en memoria (no se guarda): es la copia tapada que ve quien no la ha preparado.
    var tapado: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, titulo, emoji, fecha, conHora, lugar, notas
        case latitud, longitud, direccion, lugarSituado
        case creadoPorId, creadoEn
        case esSorpresa, pistaSorpresa, horasRevelarAntes
    }

    /// Para elegir cuándo se desvela una sorpresa.
    static let opcionesRevelar = [1, 2, 3, 6, 12, 24, 48]

    /// Cuándo deja de ser secreto: X horas antes de la hora o, sin hora, del principio del día.
    var momentoRevelacion: Date {
        let base = conHora ? fecha : fecha.inicioDelDia
        return base.addingTimeInterval(-Double(max(0, horasRevelarAntes)) * 3600)
    }

    /// La sorpresa solo se tapa a quien NO la ha preparado (y sin saber quién la hizo, no se tapa).
    func sorpresaOculta(para miId: String, ahora: Date = Date()) -> Bool {
        esSorpresa && !creadoPorId.isEmpty && creadoPorId != miId && ahora < momentoRevelacion
    }

    /// Lo que puede ver `miId`: el plan tal cual o, si es una sorpresa aún oculta, una copia
    /// con el día y la hora y nada más (ni qué es, ni dónde, ni la foto).
    func paraVer(miId: String, ahora: Date = Date()) -> PlanSuelto {
        guard sorpresaOculta(para: miId, ahora: ahora) else { return self }
        var p = self
        p.titulo = "Plan sorpresa"
        p.emoji = "🎁"
        p.lugar = ""
        p.notas = pistaSorpresa.recortado.isEmpty ? "" : "💡 Pista: \(pistaSorpresa.recortado)"
        p.latitud = nil
        p.longitud = nil
        p.direccion = ""
        p.lugarSituado = ""
        p.tapado = true
        return p
    }

    /// «Se desvela el sáb 14 dic a las 17:30».
    var textoRevelacion: String {
        let es = Locale(identifier: "es_ES")
        let dia = momentoRevelacion.formatted(Date.FormatStyle(locale: es).weekday(.abbreviated).day().month(.abbreviated))
        let hora = momentoRevelacion.formatted(Date.FormatStyle(locale: es).hour(.twoDigits(amPM: .omitted)).minute())
        return "Se desvela el \(dia) a las \(hora)"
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

    /// El sitio elegido de la lista, si sigue valiendo para el «lugar» de ahora.
    var sitioElegido: LugarElegido? {
        let texto = lugar.recortado
        guard let lat = latitud, let lon = longitud,
              !texto.isEmpty, lugarSituado.recortado == texto else { return nil }
        return LugarElegido(nombre: texto, direccion: direccion, latitud: lat, longitud: lon)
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
        latitud = try? c.decodeIfPresent(Double.self, forKey: .latitud)
        longitud = try? c.decodeIfPresent(Double.self, forKey: .longitud)
        direccion = c.valor(.direccion, "")
        lugarSituado = c.valor(.lugarSituado, "")
        creadoPorId = c.valor(.creadoPorId, "")
        creadoEn = c.valor(.creadoEn, Date())
        esSorpresa = c.valor(.esSorpresa, false)
        pistaSorpresa = c.valor(.pistaSorpresa, "")
        horasRevelarAntes = c.valor(.horasRevelarAntes, 3)
        tapado = false
    }
}

extension Almacen {
    /// Planes de hoy en adelante, del más cercano al más lejano. Las sorpresas que aún
    /// no se han desvelado salen tapadas para quien no las ha preparado.
    var planesProximos: [PlanSuelto] {
        let ahora = revelacionPlanes
        return planes.filter { !$0.yaPasado }
            .sorted { $0.fecha < $1.fecha }
            .map { $0.paraVer(miId: miIdActual, ahora: ahora) }
    }

    /// Planes ya pasados, del más reciente al más antiguo.
    var planesPasados: [PlanSuelto] {
        planes.filter(\.yaPasado).sorted { $0.fecha > $1.fecha }
    }

    /// La próxima sorpresa que se desvela para este iPhone (para volver a dibujar Próximas
    /// justo en ese momento).
    var proximaRevelacion: Date? {
        sorpresasOcultas.map(\.momentoRevelacion).min()
    }

    /// Los planes sorpresa que este iPhone aún no puede ver.
    var sorpresasOcultas: [PlanSuelto] {
        let ahora = revelacionPlanes
        return planes.filter { $0.sorpresaOculta(para: miIdActual, ahora: ahora) }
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
    static func evento(de plan: PlanSuelto) -> EventoCalendario {
        var lugar = plan.lugar.recortado
        // Con el sitio elegido de la lista va también su dirección (así el calendario lo sitúa).
        if let sitio = plan.sitioElegido, !sitio.direccion.recortado.isEmpty {
            lugar += ", " + sitio.direccion.recortado
        }
        let notas = plan.notas.recortado
        if plan.conHora {
            return EventoCalendario(titulo: "\(plan.emoji) \(plan.titulo)",
                                    inicio: plan.fecha, fin: plan.fecha.addingTimeInterval(2 * 3600),
                                    lugar: lugar, notas: notas, alarmaMinutos: 60)
        }
        let dia = plan.fecha.inicioDelDia
        return EventoCalendario(titulo: "\(plan.emoji) \(plan.titulo)", inicio: dia, fin: dia,
                                todoElDia: true, lugar: lugar, notas: notas)
    }

    /// Lo que sale en el evento: si cambia, hay que actualizarlo.
    static func firma(de plan: PlanSuelto) -> String {
        let e = evento(de: plan)
        return [e.titulo, "\(Int(e.inicio.timeIntervalSince1970))", "\(e.todoElDia)", e.lugar, e.notas]
            .joined(separator: "|")
    }

    /// Añade el plan o, si ya estaba, cambia su evento (sin duplicarlo).
    @discardableResult
    static func anadir(_ plan: PlanSuelto) async throws -> ResultadoCalendario {
        let r = try await poner([evento(de: plan)], clave: clavePlan(plan.id), firma: firma(de: plan))
        apuntarEspacio(de: plan.id)
        return r
    }

    // MARK: Planes de cada espacio
    // Con varios espacios en el iPhone, los planes de los amigos no están en los datos de la
    // pareja (y al revés): sin saber de qué espacio es cada plan apuntado, «quitar los
    // borrados» quitaría los eventos del otro espacio. Se guarda plan → código del espacio.

    /// El espacio abierto ahora (lo pone RaizView al conectar).
    static var espacioActual = ""
    private static let claveEspacios = "planes_calendario_espacios"

    private static func espaciosDePlanes() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: claveEspacios) as? [String: String]) ?? [:]
    }

    private static func apuntarEspacio(de planId: String) {
        guard !espacioActual.isEmpty else { return }
        var mapa = espaciosDePlanes()
        guard mapa[planId] != espacioActual else { return }
        mapa[planId] = espacioActual
        UserDefaults.standard.set(mapa, forKey: claveEspacios)
    }

    /// De los planes que faltan, los que son de `espacio`. Los apuntados antes de haber
    /// varios espacios (sin espacio) solo cuentan si este iPhone tiene uno solo: eran suyos.
    nonisolated static func borradosDelEspacio(_ ids: [String], espacios: [String: String],
                                               espacio: String, soloUnEspacio: Bool) -> [String] {
        ids.filter { id in
            if let dueno = espacios[id] { return dueno == espacio }
            return soloUnEspacio
        }
    }

    /// El evento del calendario ya no coincide con el plan (lo habéis cambiado).
    static func desactualizado(_ plan: PlanSuelto) -> Bool {
        guard let r = registro(clavePlan(plan.id)) else { return false }
        return r.firma != firma(de: plan)
    }

    /// Quita el evento del plan del calendario de este iPhone.
    static func quitar(plan id: String) async throws {
        try await quitar(clave: clavePlan(id))
    }

    /// Si el otro cambia un plan que tú añadiste al calendario, tu evento se actualiza solo.
    /// Solo cuando ya hay acceso completo: nunca pregunta nada por su cuenta.
    static func sincronizar(_ planes: [PlanSuelto]) async {
        guard accesoCompleto else { return }
        for plan in planes where !plan.yaPasado && desactualizado(plan) {
            _ = try? await anadir(plan)
        }
    }

    /// Se borra el plan pero su evento se queda en el calendario (lo habéis elegido así):
    /// se deja de apuntar para que luego no se quite por su cuenta.
    static func olvidar(plan id: String) {
        olvidar(clave: clavePlan(id))
    }

    /// Si el otro borra un plan que tú tenías en el calendario, tu evento se quita también.
    /// Solo con acceso completo (nunca pregunta nada) y solo de hoy en adelante: lo que ya
    /// pasó se queda en el calendario. Hay que llamarla con los planes ya confirmados por la nube.
    static func quitarPlanesBorrados(_ planes: [PlanSuelto], espacio: String, soloUnEspacio: Bool,
                                     hoy: Date = Date()) async {
        guard accesoCompleto, !espacio.isEmpty else { return }
        let claves = Array(UserDefaults.standard.dictionaryRepresentation().keys)
        // Con un solo espacio, los planes de su calendario son suyos: se apuntan ya, para
        // cuando haya más espacios.
        if soloUnEspacio {
            var mapa = espaciosDePlanes()
            let apuntados = claves.compactMap { c -> String? in
                guard c.hasPrefix("planes_calendario_"), c.hasSuffix("_registro") else { return nil }
                return String(c.dropFirst("planes_calendario_".count).dropLast("_registro".count))
            }
            var cambiado = false
            for id in apuntados where !id.isEmpty && mapa[id] == nil {
                mapa[id] = espacio
                cambiado = true
            }
            if cambiado { UserDefaults.standard.set(mapa, forKey: claveEspacios) }
        }
        let borrados = borradosDelEspacio(idsBorrados(claves: claves, planes: planes),
                                          espacios: espaciosDePlanes(), espacio: espacio,
                                          soloUnEspacio: soloUnEspacio)
        for id in borrados {
            guard let r = registro(clavePlan(id)), r.hasta >= hoy.inicioDelDia else { continue }
            _ = try? await quitar(clave: clavePlan(id))
        }
    }

    /// Los planes apuntados en este iPhone (clave «planes_calendario_<id>_registro», la de
    /// `clavePlan` + el registro de Calendario.swift) que ya no están entre los planes.
    nonisolated static func idsBorrados(claves: [String], planes: [PlanSuelto]) -> [String] {
        let prefijo = "planes_calendario_"
        let sufijo = "_registro"
        let vivos = Set(planes.map(\.id))
        let ids: [String] = claves.compactMap { clave -> String? in
            guard clave.hasPrefix(prefijo), clave.hasSuffix(sufijo),
                  clave.count > prefijo.count + sufijo.count else { return nil }
            let id = String(clave.dropFirst(prefijo.count).dropLast(sufijo.count))
            return vivos.contains(id) ? nil : id
        }
        return ids.sorted()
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
                // Una sorpresa tapada no lleva foto: solo el 🎁 (la foto daría pistas).
                if !plan.tapado {
                    FotoPlan(plan: plan, ancho: anchoFoto)
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Igual que la fila de una escapada (FilaEscapada).
struct FilaPlanSuelto: View {
    let plan: PlanSuelto
    @Environment(\.dynamicTypeSize) private var tamanoLetra

    /// Con la letra muy grande, los textos pueden ocupar varias líneas en vez de cortarse.
    private var lineas: Int { tamanoLetra.isAccessibilitySize ? 3 : 1 }

    var body: some View {
        HStack(spacing: 14) {
            PortadaPlan(plan: plan, tamanoEmoji: 28)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(plan.titulo)
                    .font(.titular(.headline))
                    .foregroundStyle(Tema.tinta)
                    .lineLimit(lineas)
                Text(plan.tapado ? plan.textoRevelacion : (plan.lugar.recortado.isEmpty ? "Plan de un día" : plan.lugar))
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
                    .lineLimit(lineas)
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
        // VoiceOver: una frase clara («En 5 d» se leería mal).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(plan.textoAccesible))
    }
}

extension PlanSuelto {
    /// «Plan de un día: Teatro, en Teatro Real, sábado, 12 de diciembre, a las 20:30. Faltan 5 días.»
    var textoAccesible: String {
        let es = Locale(identifier: "es_ES")
        var t = "Plan de un día: \(titulo)"
        if !lugar.recortado.isEmpty { t += ", en \(lugar.recortado)" }
        t += ", " + fecha.formatted(Date.FormatStyle(locale: es).weekday(.wide).day().month(.wide))
        if conHora {
            t += ", a las " + fecha.formatted(Date.FormatStyle(locale: es).hour(.twoDigits(amPM: .omitted)).minute())
        }
        t += "."
        if let dias = diasHasta {
            switch dias {
            case 0: t += " Es hoy."
            case 1: t += " Es mañana."
            default: t += " Faltan \(dias) días."
            }
        }
        return t
    }

    /// La cuenta atrás para VoiceOver: «Faltan 2 días, 3 horas y 1 minuto».
    static func textoFaltan(dias: Int, horas: Int, minutos: Int) -> String {
        func parte(_ n: Int, _ uno: String, _ varios: String) -> String { "\(n) \(n == 1 ? uno : varios)" }
        var partes: [String] = []
        if dias > 0 { partes.append(parte(dias, "día", "días")) }
        if dias > 0 || horas > 0 { partes.append(parte(horas, "hora", "horas")) }
        partes.append(parte(minutos, "minuto", "minutos"))
        let lista: String = partes.count > 1
            ? partes.dropLast().joined(separator: ", ") + " y " + partes[partes.count - 1]
            : partes[0]
        return "Faltan \(lista)"
    }
}

/// Igual que la tarjeta de la próxima escapada (TarjetaCuentaAtras), con la cuenta atrás.
struct TarjetaCuentaAtrasPlan: View {
    let plan: PlanSuelto
    /// La foto crece con la letra grande, para que quepan el título y el sitio.
    @ScaledMetric(relativeTo: .title) private var altoPortada: CGFloat = 210

    var body: some View {
        // En trozos (portada y cuentaAtras): todo junto tarda mucho en compilar.
        VStack(alignment: .leading, spacing: 0) {
            portada
            VStack(spacing: 0) {
                cuentaAtras
                // El tiempo de ese día, si tiene sitio y falta una semana o menos (TiempoPlan.swift).
                FilaTiempoPlan(plan: plan)
            }
            .padding(18)
        }
        .tarjetaRevista(radio: 26)
    }

    private var portada: some View {
        let subtitulo: String = plan.tapado
            ? "\(plan.textoCuando) · \(plan.textoRevelacion.lowercased())"
            : (plan.lugar.recortado.isEmpty ? plan.textoCuando : "\(plan.lugar) · \(plan.textoCuando)")
        return PortadaPlan(plan: plan, tamanoEmoji: 64, emojiEnEsquina: !plan.tapado, anchoFoto: 1280)
                .frame(height: min(altoPortada, 340))
                .overlay { Tema.veloFoto }
                .overlay(alignment: .topLeading) {
                    Text(plan.tapado ? "" : "Foto: Wikimedia Commons")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .shadow(color: Color.black.opacity(0.4), radius: 2)
                        .padding(8)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Antetitulo(texto: plan.tapado ? "Próximo plan · sorpresa" : "Próximo plan", color: Color.white.opacity(0.9))
                        Text(plan.titulo)
                            .font(.titular(.title))
                            .foregroundStyle(Color.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        Text(subtitulo)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(18)
                    .shadow(color: Color.black.opacity(0.25), radius: 6, x: 0, y: 2)
                }
    }

    private var cuentaAtras: some View {
        // Sin hora, se cuenta hasta el principio del día.
        let objetivo: Date = plan.conHora ? plan.fecha : plan.fecha.inicioDelDia
        return TimelineView(.periodic(from: .now, by: 30)) { contexto in
            contador(resto: Int(objetivo.timeIntervalSince(contexto.date)))
        }
    }

    @ViewBuilder
    private func contador(resto: Int) -> some View {
        if resto <= 0 {
            Label("¡Es hoy! A disfrutar", systemImage: "sparkles")
                .font(.titular(.headline))
                .foregroundStyle(Tema.coral)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Tema.coralSuave, in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
        } else {
            let dias: Int = resto / 86400
            let horas: Int = (resto % 86400) / 3600
            let minutos: Int = (resto % 3600) / 60
            HStack(spacing: 10) {
                CajaContador(valor: "\(dias)", etiqueta: dias == 1 ? "Día" : "Días", destacado: true)
                CajaContador(valor: String(format: "%02d", horas), etiqueta: "Horas", destacado: false)
                CajaContador(valor: String(format: "%02d", minutos), etiqueta: "Minutos", destacado: false)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(PlanSuelto.textoFaltan(dias: dias, horas: horas, minutos: minutos)))
        }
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
    /// El sitio elegido de la lista (con su punto exacto), si se ha elegido.
    @State private var lugarElegido: LugarElegido?
    /// Dónde se buscan primero los sitios (donde estáis o el último plan con sitio).
    @State private var cercaDe: CLLocationCoordinate2D? = nil
    @State private var notas: String
    @State private var esSorpresa: Bool
    @State private var pistaSorpresa: String
    @State private var horasRevelarAntes: Int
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
        _lugarElegido = State(initialValue: p.sitioElegido)
        _notas = State(initialValue: p.notas)
        _esSorpresa = State(initialValue: p.esSorpresa)
        _pistaSorpresa = State(initialValue: p.pistaSorpresa)
        _horasRevelarAntes = State(initialValue: p.horasRevelarAntes)
    }

    private var listo: Bool { !titulo.recortado.isEmpty }

    /// Ya está en el calendario de este iPhone.
    private var enCalendario: Bool {
        existente.flatMap { Calendario.fechaAnadida(plan: $0.id) } != nil
    }

    var body: some View {
        // En trozos (secciones y diálogo aparte): todo junto tarda mucho en compilar.
        NavigationStack {
            formulario
            .scrollContentBackground(.hidden)
            .background(Tema.papel)
            .navigationTitle(existente == nil ? "Nuevo plan" : "Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { barra }
            .confirmationDialog("¿Borrar este plan?", isPresented: $confirmarBorrado, titleVisibility: .visible) {
                botonesBorrar
            } message: {
                Text(enCalendario
                     ? "Se borra para los dos. También lo añadiste al calendario de este iPhone: ¿lo quitamos de allí?"
                     : "Se borra para los dos.")
            }
            .alert(avisoCalendario ?? "", isPresented: avisoVisible) {
                Button("Vale") {
                    if cerrarTrasAviso { dismiss() }
                }
            }
        }
    }

    private var avisoVisible: Binding<Bool> {
        Binding(get: { avisoCalendario != nil },
                set: { if !$0 { avisoCalendario = nil } })
    }

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancelar") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Guardar") {
                Task { await guardarYCerrar() }
            }
            .disabled(!listo || anadiendo)
        }
    }

    @ViewBuilder
    private var botonesBorrar: some View {
        if let p = existente, enCalendario {
            Button("Borrar y quitar del calendario", role: .destructive) {
                Task { await borrar(p, quitarDelCalendario: true) }
            }
            Button("Borrar solo el plan", role: .destructive) {
                Task { await borrar(p, quitarDelCalendario: false) }
            }
        } else if let p = existente {
            Button("Borrar", role: .destructive) {
                Task { await borrar(p, quitarDelCalendario: false) }
            }
        }
        Button("Cancelar", role: .cancel) {}
    }

    private var formulario: some View {
        Form {
            seccionQue
            seccionCuando
            seccionDonde
            Section("Notas") {
                TextField("Entradas, con quién quedáis…", text: $notas, axis: .vertical)
                    .lineLimit(2...6)
            }
            if almacen.capacidades.sorpresas { seccionSorpresa }      // Capacidades.swift
            seccionCalendario
            if existente != nil {
                Section {
                    Button("Borrar plan", role: .destructive) {
                        confirmarBorrado = true
                    }
                }
            }
        }
    }

    private var seccionQue: some View {
        Section {
            TextField("Qué plan es (teatro, cine, cena…)", text: $titulo)
                .font(.titular(.headline))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PlanSuelto.emojis, id: \.self) { e in
                        botonEmoji(e)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func botonEmoji(_ e: String) -> some View {
        let elegido: Bool = e == emoji
        return Button {
            emoji = e
        } label: {
            Text(e)
                .font(.title2)
                .cajaEscalable(44, relativoA: .title2)
                .background(Circle().fill(elegido ? Tema.coralSuave : Color.clear))
                .overlay(Circle().strokeBorder(elegido ? Tema.coral : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }

    private var seccionCuando: some View {
                Section("Cuándo") {
                    DatePicker("Día", selection: $dia, displayedComponents: .date)
                    Toggle("A una hora concreta", isOn: $conHora)
                    if conHora {
                        DatePicker("Hora", selection: $hora, displayedComponents: .hourAndMinute)
                    }
                }
    }

    private var seccionDonde: some View {
        Section {
            // Al escribir salen sitios del mapa (primero los de cerca): eligiendo uno se guarda
            // su punto exacto, para el tiempo del día, el calendario y «Cómo llegar».
            CampoUbicacionPlan(texto: $lugar, elegida: $lugarElegido, cerca: cercaDe,
                               marcador: "Sitio (opcional): busca el teatro, el cine…")
            if !lugar.recortado.isEmpty, let url = urlMapa(consulta: consultaMapa) {
                Link(destination: url) {
                    Label("Ver en \(AppMapas.preferida.nombre)", systemImage: "map")
                }
                .tint(Tema.coral)
            }
        } header: {
            Text("Dónde")
        }
        .onAppear {
            if cercaDe == nil { cercaDe = almacen.cercaniaPlanes() }
        }
    }

    /// Plan sorpresa: la otra persona solo ve el día y la hora (y la pista) hasta X horas antes.
    private var seccionSorpresa: some View {
        Section {
            Toggle(isOn: $esSorpresa) {
                Label("Es una sorpresa", systemImage: "gift")
            }
            if esSorpresa {
                Picker("Se desvela", selection: $horasRevelarAntes) {
                    ForEach(PlanSuelto.opcionesRevelar, id: \.self) { h in
                        Text(textoHorasAntes(h)).tag(h)
                    }
                }
                TextField("Pista (opcional): «ropa cómoda», «id con hambre»…", text: $pistaSorpresa)
            }
        } header: {
            Text("Sorpresa")
        } footer: {
            Text(esSorpresa
                 ? "Hasta entonces, la otra persona solo ve «🎁 Plan sorpresa», el día y la hora (y la pista). Ni qué es ni dónde: tampoco en los avisos."
                 : "Para preparar una cena o una entrada sin que la otra persona sepa qué es hasta unas horas antes.")
        }
    }

    private func textoHorasAntes(_ h: Int) -> String {
        switch h {
        case 24: return "1 día antes"
        case 48: return "2 días antes"
        case 1: return "1 hora antes"
        default: return "\(h) horas antes"
        }
    }

    /// Lo que se busca en el mapa: el sitio y, si se eligió de la lista, su dirección.
    private var consultaMapa: String {
        let texto = lugar.recortado
        guard let sitio = lugarElegido, !sitio.direccion.recortado.isEmpty else { return texto }
        return "\(texto), \(sitio.direccion.recortado)"
    }

    private var seccionCalendario: some View {
                Section {
                    Button {
                        Task { await anadirAlCalendario() }
                    } label: {
                        HStack {
                            Label(enCalendario ? "Actualizar en el calendario" : "Añadir al calendario",
                                  systemImage: "calendar.badge.plus")
                            Spacer()
                            if anadiendo { ProgressView() }
                        }
                    }
                    .disabled(!listo || anadiendo)
                    .tint(Tema.coral)
                } footer: {
                    if let p = existente, let cuando = Calendario.fechaAnadida(plan: p.id) {
                        Text("Ya lo añadiste el \(cuando.formatted(date: .abbreviated, time: .omitted)) desde este iPhone. Si cambiáis algo, al guardar se cambia también en el calendario, sin repetirlo.")
                    } else {
                        Text(conHora ? "Con aviso 1 hora antes." : "Como evento de todo el día.")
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
        // El punto exacto solo si se ha elegido de la lista (y vale para este mismo texto).
        if let sitio = lugarElegido, !p.lugar.isEmpty {
            p.latitud = sitio.latitud
            p.longitud = sitio.longitud
            p.direccion = sitio.direccion
            p.lugarSituado = p.lugar
        } else {
            p.latitud = nil
            p.longitud = nil
            p.direccion = ""
            p.lugarSituado = ""
        }
        p.notas = notas.recortado
        p.esSorpresa = esSorpresa
        p.pistaSorpresa = esSorpresa ? pistaSorpresa.recortado : ""
        p.horasRevelarAntes = horasRevelarAntes
        if existente == nil {
            p.creadoPorId = sesion.miId
            p.creadoEn = Date()
        } else if esSorpresa && p.creadoPorId.isEmpty {
            // Un plan de antes (o de la web) sin autor que pasa a ser sorpresa: la prepara quien la marca.
            p.creadoPorId = sesion.miId
        }
        return p
    }

    /// Guarda y cierra. Si el plan ya estaba en el calendario y ha cambiado, cambia también
    /// el evento (sin duplicarlo); si iOS no deja, avisa antes de cerrar.
    private func guardarYCerrar() async {
        let plan = construir()
        almacen.guardar(plan, en: .planes, antes: existente)
        guard Calendario.desactualizado(plan) else {
            dismiss()
            return
        }
        anadiendo = true
        defer { anadiendo = false }
        do {
            try await Calendario.anadir(plan)
            dismiss()
        } catch {
            cerrarTrasAviso = true
            avisoCalendario = "Plan guardado, pero el calendario no se ha podido cambiar. \(error.localizedDescription)"
        }
    }

    private func borrar(_ plan: PlanSuelto, quitarDelCalendario: Bool) async {
        almacen.borrarConDeshacer(id: plan.id, de: .planes, texto: "Plan borrado")
        guard quitarDelCalendario else {
            // Si estaba en el calendario, ahí se queda (y ya no se quita solo más tarde).
            Calendario.olvidar(plan: plan.id)
            dismiss()
            return
        }
        do {
            try await Calendario.quitar(plan: plan.id)
            dismiss()
        } catch {
            cerrarTrasAviso = true
            avisoCalendario = "Plan borrado, pero sigue en el calendario. \(error.localizedDescription)"
        }
    }

    /// Guarda el plan (así no se pierde lo escrito) y lo añade al calendario
    /// (o cambia el evento que ya había, sin duplicarlo).
    private func anadirAlCalendario() async {
        let plan = construir()
        almacen.guardar(plan, en: .planes, antes: existente)
        anadiendo = true
        defer { anadiendo = false }
        do {
            let r = try await Calendario.anadir(plan)
            cerrarTrasAviso = true
            avisoCalendario = r.actualizado ? "Actualizado en el calendario y guardado" : "Añadido al calendario y guardado"
        } catch {
            cerrarTrasAviso = false
            avisoCalendario = error.localizedDescription
        }
    }
}
