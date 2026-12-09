import SwiftUI

// ============================================================================
// PONER O CAMBIAR LA HORA DE UN PLAN
// Para los planes que se añadieron sin hora (por ejemplo, desde las ideas):
// cuando ya sabéis a qué hora vais, se la ponéis aquí. También sirve para
// cambiarla, quitarla, marcar "todo el día" o moverlo a otro día.
// ============================================================================

struct FormularioHoraPlan: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var horarios = ServicioHorarios.compartido
    @ObservedObject private var festivos = ServicioFestivos.compartido

    let actividad: Actividad
    let escapada: Escapada

    @State private var dia: Int
    @State private var hora: Date
    @State private var todoElDia: Bool
    @State private var conHora = true                   // apagado: se guarda sin hora fija
    // Ubicación exacta (se puede elegir o cambiar aquí también).
    private let ubicacionOriginal: LugarElegido?
    @State private var ubicacionTexto: String
    @State private var ubicacionElegida: LugarElegido?
    // Varios días: cambios en los días de este plan (las copias se crean o se borran al guardar).
    @State private var diasAnadidos: Set<Int> = []
    @State private var diasQuitados: Set<Int> = []
    // Agenda de empresa: reunión, contacto y notas (solo en espacios de empresa).
    @State private var esReunion: Bool
    @State private var contacto: String
    @State private var notas: String
    @State private var conFin: Bool
    @State private var horaFin: Date

    init(actividad: Actividad, escapada: Escapada) {
        self.actividad = actividad
        self.escapada = escapada
        _dia = State(initialValue: min(max(actividad.dia, 1), escapada.totalDias))
        // En un viaje con zona, el selector enseña la hora de allí (ZonaHoraria.swift).
        let horaDeAlli: Date? = actividad.hora.map { escapada.horaParaSelector($0) }
        _hora = State(initialValue: horaDeAlli ?? Date().conHora(10))
        _todoElDia = State(initialValue: actividad.todoElDia)
        let original = LugarElegido(actividad: actividad)
        self.ubicacionOriginal = original
        _ubicacionElegida = State(initialValue: original)
        _ubicacionTexto = State(initialValue: original?.nombre ?? "")
        _esReunion = State(initialValue: actividad.esReunion)
        _contacto = State(initialValue: actividad.contacto)
        _notas = State(initialValue: actividad.notas)
        _conFin = State(initialValue: actividad.horaFin != nil)
        let finDeAlli: Date? = actividad.horaFin.map { escapada.horaParaSelector($0) }
        _horaFin = State(initialValue: finDeAlli ?? (horaDeAlli ?? Date().conHora(10)).addingTimeInterval(3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(actividad.nombreSitio)
                        .font(.headline)
                    if let h = actividad.hora, !actividad.todoElDia {
                        Text("Ahora: a las \(escapada.textoHora(h))")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    } else if !actividad.todoElDia {
                        Text("Ahora: sin hora fija")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }

                Section {
                    if escapada.totalDias > 1 {
                        Picker("Día", selection: $dia) {
                            ForEach(1...escapada.totalDias, id: \.self) { d in
                                Text("Día \(d) · \(escapada.fechaParaDia(d).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                                    .tag(d)
                            }
                        }
                    }

                    Toggle("Ocupa todo el día", isOn: $todoElDia)

                    if !todoElDia {
                        Toggle("Hora fija", isOn: $conHora)
                        if conHora {
                            DatePicker("Hora", selection: $hora, displayedComponents: .hourAndMinute)
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                        }
                    }

                    if let aviso = avisoApertura {
                        Text(aviso)
                            .font(.caption)
                            .foregroundStyle(aviso.hasPrefix("⚠️") ? Tema.ambar : Tema.tintaSuave)
                    }
                } header: {
                    Text("¿Cuándo?")
                }

                // Empresa: es una reunión, con quién y lo que hay que llevar (Empresa.swift).
                if almacen.esEmpresa {
                    Section {
                        Toggle("Es una reunión o junta", isOn: $esReunion)
                        // Hasta qué hora (solo con hora fija).
                        if !todoElDia && conHora {
                            Toggle("Hora de fin", isOn: $conFin)
                            if conFin {
                                DatePicker("Termina", selection: $horaFin, displayedComponents: .hourAndMinute)
                            }
                        }
                        TextField("Contacto (nombre, teléfono o correo)", text: $contacto)
                        TextField("Notas (orden del día, qué llevar…)", text: $notas, axis: .vertical)
                            .lineLimit(2...5)
                    } header: {
                        Text("Agenda")
                    } footer: {
                        Text("Sale en el plan del día con 💼 y el contacto. Lo ve todo el equipo.")
                    }
                }

                // El mismo plan en otros días (ej: 3 días en Mérida), como «todo el día».
                if escapada.totalDias > 1 {
                    Section {
                        SelectorVariosDias(escapada: escapada, seleccion: seleccionDias, diaFijo: dia)
                    } header: {
                        Text("Varios días")
                    } footer: {
                        Text(textoPieVariosDias)
                    }
                }

                Section {
                    CampoUbicacionPlan(texto: $ubicacionTexto, elegida: $ubicacionElegida, escapada: escapada)
                } header: {
                    Text("Ubicación exacta")
                } footer: {
                    Text(diasMarcados.subtracting([dia]).isEmpty
                         ? "Escribe el sitio y elige una de las sugerencias del mapa. Tocando el mapa afinas el punto exacto."
                         : "Escribe el sitio y elige una de las sugerencias del mapa. La ubicación se cambia en todos los días de este plan.")
                }

                let otros = otrosPlanes
                if !otros.isEmpty {
                    Section("Ese día ya tenéis") {
                        ForEach(otros) { e in
                            HStack(spacing: 10) {
                                Text(e.textoHora ?? "—")
                                    .font(.caption.bold().monospacedDigit())
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 48, alignment: .leading)
                                Text("\(e.icono) \(e.titulo)")
                                    .font(.subheadline)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                if actividad.hora != nil && !actividad.todoElDia {
                    Section {
                        Button(role: .destructive) {
                            quitarHora()
                        } label: {
                            Label("Quitar la hora (sin hora fija)", systemImage: "clock.badge.xmark")
                        }
                    }
                }
            }
            .fondoPapel()
            .navigationTitle(almacen.esEmpresa ? "Editar en la agenda"
                             : (actividad.hora == nil && !actividad.todoElDia ? "Poner hora" : "Editar plan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar() }
                }
            }
        }
    }

    /// Lo que ya hay ese día con hora (sin este plan), para elegir una hora que encaje.
    private var otrosPlanes: [EventoLinea] {
        almacen.eventos(de: escapada, dia: dia).filter { e in
            e.actividadId != actividad.id && (e.hora != nil || e.todoElDia)
        }
    }

    /// Horario de apertura de ese día (si se conoce) y aviso si a la hora elegida está cerrado.
    private var avisoApertura: String? {
        guard let h = horarios.horario(de: actividad), !h.horario.isEmpty else { return nil }
        let fecha = escapada.fechaParaDia(dia)
        let esFestivo = festivos.festivo(pais: escapada.paisCodigo.uppercased(), fecha: fecha) != nil
        switch HorarioOSM.estado(h.horario, fecha: fecha, esFestivo: esFestivo) {
        case .cerrado:
            return "⚠️ Ese día está cerrado\(esFestivo ? " (es festivo)" : "") según OpenStreetMap."
        case .abierto(let tramos):
            let texto = HorarioOSM.textoAbierto(tramos)
            guard !todoElDia, conHora else { return "🕐 \(texto)" }
            let c = Calendar.current.dateComponents([.hour, .minute], from: hora)
            let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let abierto = tramos.contains { $0.contains(m) || $0.contains(m + 1440) }
            return abierto ? "🕐 \(texto)" : "⚠️ A esa hora está cerrado (\(texto.lowercased()))."
        case .desconocido:
            return "🕐 \(HorarioOSM.traducir(h.horario))"
        }
    }

    /// Cambios de ubicación (solo si se ha tocado).
    private func camposUbicacion() -> [String: Any] {
        guard ubicacionElegida != ubicacionOriginal else { return [:] }
        if let l = ubicacionElegida {
            return ["latitud": l.latitud, "longitud": l.longitud, "direccion": l.direccion, "ubicacionBuscada": true]
        }
        // Se quitó: fuera del mapa (y sin volver a buscarlo solo).
        return ["latitud": NSNull(), "longitud": NSNull(), "direccion": "", "ubicacionBuscada": true]
    }

    /// Reunión, contacto y notas (solo si han cambiado y en una empresa).
    private func camposAgenda() -> [String: Any] {
        guard almacen.esEmpresa else { return [:] }
        var c: [String: Any] = [:]
        if esReunion != actividad.esReunion { c["esReunion"] = esReunion }
        if contacto.recortado != actividad.contacto { c["contacto"] = contacto.recortado }
        if notas.recortado != actividad.notas { c["notas"] = notas.recortado }
        // La hora de fin, en el día elegido (sin hora fija o «todo el día», sin fin).
        if !todoElDia && conHora && conFin {
            let fin = escapada.fecha(delDia: dia, reloj: horaFin)
            let inicio = escapada.fecha(delDia: dia, reloj: hora)
            if fin > inicio { c["horaFin"] = fin } else { c["horaFin"] = NSNull() }
        } else if actividad.horaFin != nil {
            c["horaFin"] = NSNull()
        }
        return c
    }

    private func guardar() {
        var campos: [String: Any] = camposUbicacion()
        campos.merge(camposAgenda()) { _, nuevo in nuevo }
        if dia != actividad.dia { campos["dia"] = dia }
        if todoElDia {
            campos["todoElDia"] = true
            campos["hora"] = NSNull()
        } else if conHora {
            campos["todoElDia"] = false
            campos["hora"] = escapada.fecha(delDia: dia, reloj: hora)
        } else {
            campos["todoElDia"] = false
            campos["hora"] = NSNull()
        }
        aplicarVariosDias(&campos)
        almacen.actualizar(actividad.id, en: .actividades, campos: campos)
        dismiss()
    }

    private func quitarHora() {
        var campos: [String: Any] = camposUbicacion()
        campos.merge(camposAgenda()) { _, nuevo in nuevo }
        campos["hora"] = NSNull()
        if actividad.horaFin != nil { campos["horaFin"] = NSNull() }   // sin hora, sin hora de fin
        campos["todoElDia"] = false
        if dia != actividad.dia { campos["dia"] = dia }
        aplicarVariosDias(&campos)
        almacen.actualizar(actividad.id, en: .actividades, campos: campos)
        dismiss()
    }

    // MARK: Varios días

    /// Días en los que están ahora las demás copias de este plan.
    private var diasDeOtrasCopias: Set<Int> {
        Set(PlanVariosDias.copias(de: actividad, almacen: almacen).filter { $0.id != actividad.id }.map { $0.dia })
    }

    /// Días marcados para las demás copias (con los cambios aún sin guardar).
    private var diasMarcados: Set<Int> {
        diasDeOtrasCopias.union(diasAnadidos).subtracting(diasQuitados)
    }

    private var seleccionDias: Binding<Set<Int>> {
        Binding(
            get: { diasMarcados },
            set: { nuevos in
                let base = diasDeOtrasCopias
                diasAnadidos = nuevos.subtracting(base)
                diasQuitados = base.subtracting(nuevos)
            }
        )
    }

    private var textoPieVariosDias: String {
        if let texto = PlanVariosDias.textoDias(Array(diasMarcados.union([dia]))) {
            return "\(texto). Los días que añadas llevan este plan como «todo el día»; si desmarcas uno, se quita de ese día."
        }
        return "Marca otros días para poner este plan también en ellos (por ejemplo, si pasáis 3 días en Mérida). Se añade como «todo el día»."
    }

    /// Crea las copias de los días añadidos, borra las de los días quitados y, si cambió
    /// la ubicación, la cambia también en las demás copias.
    private func aplicarVariosDias(_ campos: inout [String: Any]) {
        let otras = PlanVariosDias.copias(de: actividad, almacen: almacen).filter { $0.id != actividad.id }
        let deseados = diasMarcados.subtracting([dia])
        let existentes = Set(otras.map { $0.dia })
        let nuevos = deseados.subtracting(existentes).filter { (1...escapada.totalDias).contains($0) }

        // La ubicación nueva va a todos los días del plan.
        let ubicacion = camposUbicacion()
        for c in otras {
            if deseados.contains(c.dia) {
                if !ubicacion.isEmpty { almacen.actualizar(c.id, en: .actividades, campos: ubicacion) }
            } else {
                almacen.borrar(id: c.id, de: .actividades)
            }
        }

        guard !nuevos.isEmpty else { return }
        var grupo = actividad.grupoDias
        if grupo.isEmpty {
            grupo = nuevoId()
            campos["grupoDias"] = grupo
        }
        var base = actividad
        if let l = ubicacionElegida {
            base.latitud = l.latitud
            base.longitud = l.longitud
            base.direccion = l.direccion
            base.ubicacionBuscada = true
        } else if ubicacionOriginal != nil {
            base.latitud = nil
            base.longitud = nil
            base.direccion = ""
            base.ubicacionBuscada = true
        }
        for d in nuevos.sorted() {
            almacen.guardar(PlanVariosDias.copia(de: base, dia: d, grupo: grupo), en: .actividades, anotar: false)
        }
    }
}
