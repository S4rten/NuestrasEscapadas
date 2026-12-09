import SwiftUI

// ============================================================================
// VIAJES DE EMPRESA (espacio de tipo «empresa»)
//  · Gestores: los UIDs del campo `gestores` del espacio. Son los que crean y
//    borran viajes, eligen quién viaja, cambian el visado de cualquiera y
//    gestionan quién entra. El resto son viajeros.
//  · Viajeros de cada viaje: `Escapada.viajeros` (vacío = todo el equipo).
//  · Visados: SOLO el estado de cada viajero en cada viaje (colección `visados`,
//    id «viaje_persona»). Nunca se guardan pasaportes ni datos personales.
//  · Las reglas de Firestore hacen cumplir los roles (firestore.rules).
// ============================================================================

// MARK: - Estado del visado

enum EstadoVisado: String, CaseIterable, Identifiable {
    case sinRevisar
    case noHaceFalta
    case pendiente
    case documentacion
    case cita
    case solicitado
    case concedido
    case denegado

    var id: String { rawValue }

    var etiqueta: String {
        switch self {
        case .sinRevisar: return "Sin revisar"
        case .noHaceFalta: return "No hace falta"
        case .pendiente: return "Hace falta, sin empezar"
        case .documentacion: return "Reuniendo documentación"
        case .cita: return "Cita pedida"
        case .solicitado: return "Solicitado, en trámite"
        case .concedido: return "Concedido"
        case .denegado: return "Denegado"
        }
    }

    var icono: String {
        switch self {
        case .sinRevisar: return "questionmark.circle"
        case .noHaceFalta: return "checkmark.circle"
        case .pendiente: return "exclamationmark.circle"
        case .documentacion: return "doc.text"
        case .cita: return "calendar.badge.clock"
        case .solicitado: return "hourglass"
        case .concedido: return "checkmark.seal.fill"
        case .denegado: return "xmark.octagon.fill"
        }
    }

    /// Semáforo: listo (verde), en marcha (naranja) o hay que hacer algo (rojo).
    var semaforo: SemaforoVisado {
        switch self {
        case .noHaceFalta, .concedido: return .listo
        case .documentacion, .cita, .solicitado: return .enMarcha
        case .sinRevisar, .pendiente, .denegado: return .falta
        }
    }

    /// Ya no hace falta hacer nada para este viajero.
    var listo: Bool { semaforo == .listo }
}

enum SemaforoVisado: Int, Comparable {
    case falta = 0, enMarcha = 1, listo = 2

    static func < (a: SemaforoVisado, b: SemaforoVisado) -> Bool { a.rawValue < b.rawValue }

    var emoji: String {
        switch self {
        case .listo: return "🟢"
        case .enMarcha: return "🟠"
        case .falta: return "🔴"
        }
    }

    var color: Color {
        switch self {
        case .listo: return Tema.salvia
        case .enMarcha: return Tema.ambar
        case .falta: return .red
        }
    }

    /// El peor de una lista (el viaje entero va como su viajero más retrasado).
    nonisolated static func peor(_ estados: [EstadoVisado]) -> SemaforoVisado {
        estados.map(\.semaforo).min() ?? .listo
    }
}

// MARK: - Visado (solo el estado: ni pasaporte ni datos personales)

struct Visado: Identifiable, Codable {
    var id: String = ""
    var escapadaId: String = ""
    var personaId: String = ""
    var estado: String = EstadoVisado.sinRevisar.rawValue
    var actualizadoEn: Date = Date()
    var actualizadoPorId: String = ""

    enum CodingKeys: String, CodingKey {
        case id, escapadaId, personaId, estado, actualizadoEn, actualizadoPorId
    }

    var estadoVisado: EstadoVisado { EstadoVisado(rawValue: estado) ?? .sinRevisar }

    /// Un documento por viaje y viajero: «idDelViaje_idDeLaPersona».
    nonisolated static func idPara(escapada: String, persona: String) -> String {
        "\(escapada)_\(persona)"
    }
}

extension Visado {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        escapadaId = c.valor(.escapadaId, "")
        personaId = c.valor(.personaId, "")
        id = c.valor(.id, Visado.idPara(escapada: escapadaId, persona: personaId))
        estado = c.valor(.estado, EstadoVisado.sinRevisar.rawValue)
        actualizadoEn = c.valor(.actualizadoEn, Date())
        actualizadoPorId = c.valor(.actualizadoPorId, "")
    }
}

/// Un viajero de un viaje y cómo va su visado.
struct VisadoDeViajero: Identifiable {
    let persona: String
    let estado: EstadoVisado
    var id: String { persona }
}

// MARK: - Cuentas (sin vistas, para las pruebas)

enum CuentasVisados {
    /// Días antes del viaje en que se avisa si queda algún visado sin resolver.
    nonisolated static let diasDeAviso = [30, 14, 7]

    /// Los viajeros de un viaje: los elegidos o, si no se eligió a nadie, todo el equipo.
    nonisolated static func viajeros(elegidos: [String], equipo: [String]) -> [String] {
        elegidos.isEmpty ? equipo : elegidos
    }

    /// Cuándo avisar (a las 10:00 de 30, 14 y 7 días antes), solo lo que aún no ha pasado.
    nonisolated static func fechasDeAviso(inicio: Date, ahora: Date,
                                          calendario: Calendar = .current) -> [(dias: Int, fecha: Date)] {
        var lista: [(dias: Int, fecha: Date)] = []
        let dia = calendario.startOfDay(for: inicio)
        for d in diasDeAviso {
            guard let antes = calendario.date(byAdding: .day, value: -d, to: dia),
                  let fecha = calendario.date(bySettingHour: 10, minute: 0, second: 0, of: antes),
                  fecha > ahora else { continue }
            lista.append((d, fecha))
        }
        return lista
    }

    /// Avisos de visados sin resolver de un viaje (ninguno si ya está todo resuelto).
    nonisolated static func avisos(escapadaId: String, nombre: String, inicio: Date, pendientes: Int,
                                   soloMio: Bool, ahora: Date) -> [AvisoCalculado] {
        guard pendientes > 0 else { return [] }
        let que = soloMio
            ? "Tu visado aún no está resuelto."
            : (pendientes == 1 ? "Queda 1 visado sin resolver." : "Quedan \(pendientes) visados sin resolver.")
        return fechasDeAviso(inicio: inicio, ahora: ahora).map { f in
            AvisoCalculado(
                id: "visado\(f.dias)-\(escapadaId)",
                fecha: f.fecha,
                titulo: "🛂 Visados: faltan \(f.dias) días",
                cuerpo: "\(que) Viaje: \(nombre)."
            )
        }
    }

    /// La tarjeta de la ficha sale si queda algo sin resolver y faltan 30 días o menos.
    nonisolated static func tocaAvisarEnFicha(diasHastaInicio: Int, pendientes: Int) -> Bool {
        pendientes > 0 && diasHastaInicio <= 30 && diasHastaInicio >= 0
    }
}

// MARK: - Almacén

extension Almacen {
    /// IDs de las personas que viajan (los elegidos o, si no, todo el equipo).
    func viajerosDe(_ e: Escapada) -> [String] {
        CuentasVisados.viajeros(elegidos: e.viajeros, equipo: miembros.map(\.id))
    }

    func visado(de e: Escapada, persona: String) -> EstadoVisado {
        let id = Visado.idPara(escapada: e.id, persona: persona)
        return visados.first(where: { $0.id == id })?.estadoVisado ?? .sinRevisar
    }

    /// Estado de cada viajero de un viaje, en el orden de los viajeros.
    func visadosDe(_ e: Escapada) -> [VisadoDeViajero] {
        viajerosDe(e).map { VisadoDeViajero(persona: $0, estado: visado(de: e, persona: $0)) }
    }

    /// Cuántos viajeros de este viaje tienen el visado sin resolver. `soloMio`: solo el mío.
    func visadosSinResolver(_ e: Escapada, soloMio: Bool = false) -> Int {
        visadosDe(e).filter { !$0.estado.listo && (!soloMio || $0.persona == miIdActual) }.count
    }

    /// Un gestor cambia el de cualquiera; un viajero, solo el suyo.
    func puedoCambiarVisado(de persona: String) -> Bool {
        soyGestor || persona == miIdActual
    }

    func guardarVisado(_ estado: EstadoVisado, escapada e: Escapada, persona: String) {
        guard esEmpresa, puedoCambiarVisado(de: persona) else { return }
        let v = Visado(id: Visado.idPara(escapada: e.id, persona: persona),
                       escapadaId: e.id, personaId: persona, estado: estado.rawValue,
                       actualizadoEn: Date(), actualizadoPorId: miIdActual)
        guardar(v, en: .visados, anotar: false)
    }

    /// Viajes que aún no han terminado, por fecha (para el panel del gestor).
    var viajesPorVenir: [Escapada] {
        escapadas.filter { !$0.yaVivida }.sorted { $0.fechaInicio < $1.fechaInicio }
    }
}

// MARK: - Viajeros de un viaje (formulario del viaje)

struct SeccionViajeros: View {
    @Environment(Almacen.self) var almacen
    @Binding var seleccion: Set<String>
    let editable: Bool

    var body: some View {
        Section {
            Toggle("Todo el equipo", isOn: Binding(
                get: { seleccion.isEmpty },
                set: { todos in
                    // Al quitar «todo el equipo» se empieza con todos marcados, para ir desmarcando.
                    seleccion = todos ? [] : Set(almacen.miembros.map(\.id))
                }
            ))
            .disabled(!editable)

            if !seleccion.isEmpty {
                ForEach(almacen.miembros) { m in
                    Toggle(m.nombre, isOn: Binding(
                        get: { seleccion.contains(m.id) },
                        set: { si in
                            if si { seleccion.insert(m.id) } else { seleccion.remove(m.id) }
                        }
                    ))
                    .disabled(!editable)
                }
            }
        } header: {
            Text("Quién viaja")
        } footer: {
            Text(editable
                 ? "Cada viajero ve el estado de su visado en la ficha del viaje."
                 : "Solo un gestor de viajes puede cambiar quién viaja.")
        }
    }
}

// MARK: - Visados de un viaje (se abre desde la ficha)

struct VisadosViajeView: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let escapada: Escapada

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(almacen.visadosDe(escapada)) { fila in
                        FilaVisado(escapada: escapada, persona: fila.persona, estado: fila.estado)
                    }
                } header: {
                    Text("Viajeros")
                } footer: {
                    Text(almacen.soyGestor
                         ? "Como gestor podéis cambiar el estado de cualquier viajero."
                         : "Podéis cambiar el estado de vuestro visado; el de los demás, solo un gestor.")
                }

                Section {
                    if let url = urlRequisitos {
                        Button {
                            openURL(url)
                        } label: {
                            Label("Requisitos de entrada (exteriores.gob.es)", systemImage: "safari")
                        }
                    }
                } footer: {
                    Text("Aquí solo se guarda el estado del visado. Nunca apuntéis números de pasaporte ni datos personales.")
                }
            }
            .navigationTitle("Visados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
        }
    }

    private var urlRequisitos: URL? {
        if !escapada.paisCodigo.isEmpty, let nombre = Exteriores.nombresCandidatos(escapada.paisCodigo).first {
            return Exteriores.url(nombre: nombre)
        }
        return URL(string: Exteriores.paginaGeneral)
    }
}

/// Un viajero con su estado. Quien puede, lo cambia desde el menú.
struct FilaVisado: View {
    @Environment(Almacen.self) var almacen
    let escapada: Escapada
    let persona: String
    let estado: EstadoVisado

    var body: some View {
        let nombre = almacen.nombre(de: persona, miId: almacen.miIdActual)
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(nombre)
                    .font(.body.weight(.medium))
                Label(estado.etiqueta, systemImage: estado.icono)
                    .font(.caption)
                    .foregroundStyle(estado.semaforo.color)
            }
            Spacer()
            if almacen.puedoCambiarVisado(de: persona) {
                Menu {
                    ForEach(EstadoVisado.allCases) { opcion in
                        Button {
                            almacen.guardarVisado(opcion, escapada: escapada, persona: persona)
                        } label: {
                            Label(opcion.etiqueta, systemImage: opcion == estado ? "checkmark" : opcion.icono)
                        }
                    }
                } label: {
                    Text("Cambiar")
                        .font(.subheadline.weight(.semibold))
                }
            } else {
                Text(estado.semaforo.emoji)
            }
        }
    }
}

// MARK: - Aviso en la ficha del viaje

/// Sale bajo la portada si quedan visados sin resolver y faltan 30 días o menos.
/// Al gestor le cuenta todos; al viajero, solo el suyo.
struct TarjetaVisados: View {
    @Environment(Almacen.self) var almacen
    let escapada: Escapada
    let abrir: () -> Void

    var body: some View {
        let pendientes = almacen.visadosSinResolver(escapada, soloMio: !almacen.soyGestor)
        if almacen.capacidades.visados && !escapada.yaVivida
            && CuentasVisados.tocaAvisarEnFicha(diasHastaInicio: escapada.diasHastaInicio, pendientes: pendientes) {
            Section {
                Button(action: abrir) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "person.text.rectangle")
                            .foregroundStyle(Color.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(titulo(pendientes))
                                .font(.caption.bold())
                                .foregroundStyle(Tema.tinta)
                            Text("Faltan \(escapada.diasHastaInicio) días para el viaje. Tocad para ver los visados.")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
    }

    private func titulo(_ n: Int) -> String {
        if !almacen.soyGestor { return "Tu visado aún no está resuelto" }
        return n == 1 ? "1 visado sin resolver" : "\(n) visados sin resolver"
    }
}

// MARK: - Panel del gestor

/// Todos los viajes por venir con el semáforo de cada viajero.
struct PanelVisadosView: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        List {
            let viajes = almacen.viajesPorVenir
            if viajes.isEmpty {
                ContentUnavailableView("No hay viajes por venir", systemImage: "briefcase")
            }
            ForEach(viajes) { e in
                let filas = almacen.visadosDe(e)
                Section {
                    ForEach(filas) { fila in
                        FilaVisado(escapada: e, persona: fila.persona, estado: fila.estado)
                    }
                } header: {
                    HStack {
                        Text("\(SemaforoVisado.peor(filas.map(\.estado)).emoji) \(e.icono) \(e.titulo)")
                        Spacer()
                        Text(e.rangoFechasCorto)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .fondoPapel()
        .navigationTitle("Visados del equipo")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Tarjeta de Próximas para el gestor: cuántos visados quedan por resolver.
struct TarjetaPanelVisados: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        let pendientes = almacen.viajesPorVenir.reduce(0) { $0 + almacen.visadosSinResolver($1) }
        NavigationLink {
            PanelVisadosView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.text.rectangle")
                    .font(.title2)
                    .foregroundStyle(pendientes > 0 ? Color.red : Tema.salvia)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Visados del equipo")
                        .font(.headline)
                        .foregroundStyle(Tema.tinta)
                    Text(pendientes == 0
                         ? "Todo en orden en los viajes por venir."
                         : "\(pendientes) \(pendientes == 1 ? "visado" : "visados") sin resolver")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Tema.tintaSuave)
            }
            .padding(14)
            .background(Tema.tarjeta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
