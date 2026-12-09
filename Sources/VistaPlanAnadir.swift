import SwiftUI

// ============================================================================
// PESTAÑA PLAN: AÑADIR UN PLAN (o una reunión, en una empresa)
// Parte de PlanSecciones (VistaPlan.swift), separada solo para que se lea mejor:
// el código es el mismo que estaba allí.
// ============================================================================

extension PlanSecciones {
    // MARK: Añadir un plan

    var seccionAnadir: some View {
        Section {
            TextField("Sitio o plan (ej: Museo del Prado)", text: $nombre)
                .focused($nombreEnfocado)
                // Los planes nuevos se sitúan en el mapa desde la ficha entera (VistaDetalle,
                // `UbicadorPlanes.situarViaje`): aquí solo funcionaba con esta fila en pantalla.
                // «Poner hora» / «Cambiar hora, día o ubicación» se abre con `hoja = .horaPlan(…)`:
                // la ventana va en la lista entera (VistaDetalle), así se abre aunque esta fila no se vea.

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
                    .foregroundStyle(Tema.tintaSuave)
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
                    .font(.headline)
            }
            .disabled(nombre.recortado.isEmpty || (enVariosDias && diasElegidos.isEmpty))

            // Se queda abierto para añadir varios seguidos; lo escrito no se pierde al cerrarlo.
            Button {
                nombreEnfocado = false
                anadiendo = false
            } label: {
                Text("Cerrar")
                    .foregroundStyle(Tema.tintaSuave)
            }
        } header: {
            Text(textoCabeceraAnadir)
        } footer: {
            Text("En «Ubicación exacta» escribe el sitio y elige una de las sugerencias del mapa: así sale justo en el mapa del día y «Cómo llegar» te lleva a la puerta. Si no la pones, la app lo busca sola por el nombre. «Ocupa todo el día» es para planes como un parque de atracciones o una excursión: se queda fijo arriba del día. «Varios días» pone el mismo plan en cada día que marques (por ejemplo, 3 días en Mérida), como «todo el día». «Si llueve» sirve para proponeros un plan B cuando el día venga con lluvia.")
        }
    }

    // MARK: Añadir una reunión (empresa)

    var seccionAnadirReunion: some View {
        Section {
            Picker("Tipo", selection: $esReunion) {
                Text("💼 Reunión o junta").tag(true)
                Text("📌 Otra cita").tag(false)
            }
            .pickerStyle(.segmented)

            TextField(esReunion ? "Asunto (ej: Junta con el cliente)" : "Qué (ej: Comida de trabajo, traslado…)", text: $nombre)
                .focused($nombreEnfocado)

            // Varios días: ferias, congresos… (el mismo en cada día marcado, como «todo el día»).
            if escapada.totalDias > 1 {
                Toggle("Varios días (feria, congreso…)", isOn: $variosDias)
                    .onChange(of: variosDias) { _, activo in
                        if activo && diasElegidos.isEmpty { diasElegidos = [diaActivo] }
                    }
            }
            if enVariosDias {
                SelectorVariosDias(escapada: escapada, seleccion: $diasElegidos)
                Text(textoVariosDias)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            } else {
                Toggle("Todo el día", isOn: $todoElDia)
                if !todoElDia {
                    DatePicker("Empieza", selection: $inicioReunion, displayedComponents: .hourAndMinute)
                        .onChange(of: inicioReunion) { antes, nuevo in
                            // La hora de fin se mueve con la de inicio (misma duración).
                            let duracion = max(15 * 60, finReunion.timeIntervalSince(antes))
                            finReunion = nuevo.addingTimeInterval(duracion)
                        }
                    Toggle("Hora de fin", isOn: $conFin)
                    if conFin {
                        DatePicker("Termina", selection: $finReunion, displayedComponents: .hourAndMinute)
                    }
                }
            }

            // Lugar: oficina, hotel, sala… (se elige del mapa; si no, no se busca solo).
            CampoUbicacionPlan(texto: $ubicacionTexto, elegida: $ubicacionElegida, escapada: escapada)

            TextField("Con quién (nombre, teléfono o correo)", text: $contacto)
                .textContentType(.name)
            TextField("Notas (orden del día, qué llevar…)", text: $notas, axis: .vertical)
                .lineLimit(2...5)
            TextField("Enlace de videollamada o documentos (opcional)", text: $url)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button {
                anadir()
            } label: {
                Label(textoBotonAnadir, systemImage: "plus.circle.fill")
                    .font(.headline)
            }
            .disabled(nombre.recortado.isEmpty || (enVariosDias && diasElegidos.isEmpty))

            Button {
                nombreEnfocado = false
                anadiendo = false
            } label: {
                Text("Cerrar")
                    .foregroundStyle(Tema.tintaSuave)
            }
        } header: {
            Text(enVariosDias ? "Añadir en varios días"
                 : (escapada.totalDias > 1 ? "Agenda del día \(diaActivo)" : "Agenda"))
        } footer: {
            Text("Sale en la agenda del día con la hora, el lugar y con quién. La ve todo el equipo y va en el itinerario del viajero (PDF). En «Lugar» elige una sugerencia del mapa para que «Cómo llegar» os lleve a la puerta.")
        }
    }

    // MARK: Varios días

    /// El plan nuevo va en varios días (solo si el viaje tiene más de uno).
    var enVariosDias: Bool {
        variosDias && escapada.totalDias > 1
    }

    var textoVariosDias: String {
        let dias = diasElegidos.sorted()
        guard let primero = dias.first else { return "Marca los días en los que lo vais a hacer." }
        if let texto = PlanVariosDias.textoDias(dias) {
            return "\(texto): se añade en cada uno como «todo el día»."
        }
        return "Día \(primero): se añade como «todo el día». Marca también los demás días."
    }

    var textoCabeceraAnadir: String {
        guard escapada.totalDias > 1 else { return "Añadir un plan" }
        return enVariosDias ? "Añadir en varios días" : "Añadir al día \(diaActivo)"
    }

    var textoBotonAnadir: String {
        guard enVariosDias else { return "Añadir al día \(diaActivo)" }
        let dias = diasElegidos.sorted()
        if dias.count == 1, let unico = dias.first { return "Añadir al día \(unico)" }
        return "Añadir a \(dias.count) días"
    }

    /// "días 3 a 5" de un plan de varios días.
    func textoDiasGrupo(_ a: Actividad) -> String {
        let dias = PlanVariosDias.copias(de: a, almacen: almacen).map { $0.dia }
        return PlanVariosDias.textoDias(dias)?.lowercased() ?? "día \(a.dia)"
    }

    // MARK: Lógica

    func anadir() {
        let sitio = nombre.recortado
        guard !sitio.isEmpty else { return }
        var actividad = Actividad()
        actividad.escapadaId = escapada.id
        actividad.dia = diaActivo
        actividad.nombreSitio = sitio
        actividad.urlSitio = url.recortado
        actividad.todoElDia = todoElDia
        // La hora del selector es la del destino en un viaje con zona (ZonaHoraria.swift).
        actividad.hora = (conHora && !todoElDia) ? escapada.fecha(delDia: diaActivo, reloj: hora) : nil
        actividad.ambiente = ambiente
        if let lugar = ubicacionElegida {
            // Sitio exacto elegido en el mapa: ya no hace falta buscarlo por el nombre.
            actividad.latitud = lugar.latitud
            actividad.longitud = lugar.longitud
            actividad.ubicacionBuscada = true
            actividad.direccion = lugar.direccion
        }
        if almacen.capacidades.agendaReuniones {
            // Reunión o cita: siempre con hora (salvo «todo el día»), con quién y notas.
            actividad.esReunion = esReunion
            actividad.contacto = contacto.recortado
            actividad.notas = notas.recortado
            let conHoras = !todoElDia && !enVariosDias          // varios días = «todo el día»
            actividad.hora = conHoras ? escapada.fecha(delDia: diaActivo, reloj: inicioReunion) : nil
            if conHoras && conFin, let h = actividad.hora {
                let fin = escapada.fecha(delDia: diaActivo, reloj: finReunion)
                actividad.horaFin = fin > h ? fin : nil
            }
            // «Junta con el cliente» no es un sitio: sin lugar elegido, no se busca en el mapa.
            if ubicacionElegida == nil { actividad.ubicacionBuscada = true }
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
        contacto = ""
        notas = ""
        // La siguiente reunión, por defecto, empieza cuando acaba esta (el fin se mueve
        // solo con la misma duración: onChange de inicioReunion).
        if almacen.capacidades.agendaReuniones && conFin && finReunion > inicioReunion {
            inicioReunion = finReunion
        }
    }
}
