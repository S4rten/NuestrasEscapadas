import SwiftUI

// ============================================================================
// PESTAÑA LISTA: preparativos compartidos + notas e ideas
// ============================================================================

private struct OpcionAsignacion: Identifiable {
    let id: String          // "" = ambos
    let etiqueta: String
}

struct ListaSecciones: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    let escapada: Escapada
    var mostrarIdeas: Bool = true
    /// Para abrir «Idea desde un enlace» (IdeasDesdeEnlace.swift) desde la ficha entera.
    var hoja: Binding<HojaDetalle?>? = nil

    @State private var textoTarea = ""
    @State private var asignadoA = ""
    @State private var textoIdea = ""

    private var opciones: [OpcionAsignacion] {
        var lista = [
            OpcionAsignacion(id: "", etiqueta: almacen.esEmpresa ? "Todo el equipo" : (almacen.esGrupo ? "Todos" : "Ambos")),
            OpcionAsignacion(id: sesion.miId, etiqueta: sesion.miNombre)
        ]
        for miembro in almacen.miembros where miembro.id != sesion.miId {
            lista.append(OpcionAsignacion(id: miembro.id, etiqueta: miembro.nombre))
        }
        return lista
    }

    private func etiquetaAsignacion(_ id: String) -> String {
        if id.isEmpty { return almacen.esEmpresa ? "Todo el equipo" : (almacen.esGrupo ? "Todos" : "Ambos") }
        if id == sesion.miId { return sesion.miNombre }
        return almacen.miembros.first(where: { $0.id == id })?.nombre ?? (almacen.esGrupo ? "Alguien" : "Pareja")
    }

    /// A quién toca la tarea: botones en pareja; con un grupo, un desplegable (no caben).
    @ViewBuilder
    private var selectorAsignado: some View {
        let picker = Picker("Asignado a", selection: $asignadoA) {
            ForEach(opciones) { opcion in
                Text(opcion.etiqueta).tag(opcion.id)
            }
        }
        if almacen.esGrupo {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented)
        }
    }

    /// Color de la etiqueta de cada tarea: gris «Ambos», coral lo tuyo y azul marino lo de tu pareja.
    private func colorAsignacion(_ id: String) -> Color {
        if id.isEmpty { return Tema.tintaSuave }
        return id == sesion.miId ? Tema.coral : Tema.marino
    }

    var body: some View {
        let tareas = almacen.checklistDe(escapada.id)
        let hechas = tareas.filter { $0.completado }.count

        Section {
            HStack(spacing: 10) {
                TextField(almacen.esEmpresa ? "¿Qué hay que preparar? (documentos, cargador, muestras…)" : "¿Qué hay que llevar o preparar?",
                          text: $textoTarea)
                    .onSubmit { anadirTarea() }
                Button {
                    anadirTarea()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .disabled(textoTarea.recortado.isEmpty)
            }

            selectorAsignado

            ForEach(tareas) { tarea in
                HStack(spacing: 10) {
                    Image(systemName: tarea.completado ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(tarea.completado ? Tema.salvia : Tema.tintaSuave)
                    Text(tarea.texto)
                        .strikethrough(tarea.completado)
                        .foregroundStyle(tarea.completado ? Tema.tintaSuave : Tema.tinta)
                    Spacer()
                    Chip(texto: etiquetaAsignacion(tarea.asignadoAId), color: colorAsignacion(tarea.asignadoAId))
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    almacen.actualizar(tarea.id, en: .checklist, campos: ["completado": !tarea.completado])
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        almacen.borrarConDeshacer(id: tarea.id, de: .checklist, texto: "Tarea borrada")
                    } label: {
                        Label("Borrar", systemImage: "trash")
                    }
                }
            }
        } header: {
            CabeceraConCuenta(titulo: almacen.esEmpresa ? "Checklist del viaje" : "Checklist compartida",
                              hechas: hechas, total: tareas.count)
        }

        SeccionMaletaSugerida(escapada: escapada)

        SeccionPlantillasMaleta(escapada: escapada)

        if mostrarIdeas {
            Section {
                HStack(spacing: 10) {
                    TextField("Idea, restaurante o enlace…", text: $textoIdea)
                        .onSubmit { anadirIdea() }
                    Button {
                        anadirIdea()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.borderless)
                    .disabled(textoIdea.recortado.isEmpty)
                }

                // Pegar un enlace de TikTok, Instagram o Google Maps: la app saca el sitio solo.
                if let hoja = hoja {
                    HStack(spacing: 10) {
                        PasteButton(payloadType: String.self) { textos in
                            guard let texto = textos.first, LectorEnlaces.primerEnlace(en: texto) != nil else { return }
                            DispatchQueue.main.async {
                                hoja.wrappedValue = .ideaEnlace(texto)
                            }
                        }
                        .buttonBorderShape(.capsule)
                        .labelStyle(.titleAndIcon)
                        Text("un enlace de TikTok, Instagram o Google Maps")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }

                // Las ideas que más os gustan, arriba.
                let ideasOrdenadas = almacen.ideasDe(escapada.id).sorted { a, b in
                    let pa = puntuacion(a.votos)
                    let pb = puntuacion(b.votos)
                    return pa != pb ? pa > pb : a.creadaEn < b.creadaEn
                }
                ForEach(ideasOrdenadas) { idea in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 10) {
                            // Portada del vídeo o la foto (ideas sacadas de un enlace).
                            if let portada = idea.imagenMiniatura {
                                Image(uiImage: portada)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 44, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(idea.texto)
                                    .font(.subheadline)
                                if !idea.direccion.isEmpty {
                                    Text(idea.direccion)
                                        .font(.caption2)
                                        .foregroundStyle(Tema.tintaSuave)
                                        .lineLimit(1)
                                }
                            }
                        }
                        HStack(spacing: 8) {
                            if idea.autorId != sesion.miId {
                                Text("de \(almacen.nombre(de: idea.autorId, miId: sesion.miId))")
                                    .font(.caption2)
                                    .foregroundStyle(Tema.tintaSuave)
                            }
                            if idea.texto.lowercased().hasPrefix("http"), let enlace = urlDesdeTexto(idea.texto) {
                                BotonEnlace(titulo: "Abrir", url: enlace)
                            }
                            // Idea de un enlace: volver a ver el vídeo y llegar al sitio.
                            if !idea.enlace.isEmpty, let enlace = urlDesdeTexto(idea.enlace) {
                                let fuente = FuenteEnlace(rawValue: idea.fuente) ?? .web
                                BotonEnlace(titulo: fuente.textoAbrir, url: enlace, icono: fuente.icono)
                            }
                            if let lugar = idea.lugarMapa {
                                BotonComoLlegar(lugar: lugar, titulo: "Ir")
                            }
                            Spacer(minLength: 0)
                            // Pasarla a un día del Plan (sin hora); si ya está, se ve el día.
                            // Si la idea tiene sitio en el mapa, el plan sale ya en su sitio.
                            MenuAlPlan(escapada: escapada, texto: idea.texto, enlaceExtra: idea.enlace,
                                       latitud: idea.latitud, longitud: idea.longitud, direccion: idea.direccion)
                        }
                        BotonesVoto(coleccion: .ideas, id: idea.id, votos: idea.votos)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            almacen.borrarConDeshacer(id: idea.id, de: .ideas, texto: "Idea borrada")
                        } label: {
                            Label("Borrar", systemImage: "trash")
                        }
                    }
                }
            } header: {
                CabeceraSeccion(titulo: "Notas rápidas e ideas")
            } footer: {
                Text("Votad 👍 o 👎 cada idea: las que más os gustan suben arriba. Con «Al plan» la pasáis al día que elijáis, sin hora (se la ponéis luego en el Plan).")
            }
        }
    }

    private func anadirTarea() {
        let texto = textoTarea.recortado
        guard !texto.isEmpty else { return }
        var tarea = ItemChecklist()
        tarea.escapadaId = escapada.id
        tarea.texto = texto
        tarea.asignadoAId = asignadoA
        almacen.guardar(tarea, en: .checklist)
        textoTarea = ""
    }

    private func anadirIdea() {
        let texto = textoIdea.recortado
        guard !texto.isEmpty else { return }
        // Enlace de TikTok, Instagram, YouTube o mapas: se abre la ventana que saca el sitio.
        if let hoja = hoja, LectorEnlaces.esEnlaceEspecial(texto) {
            hoja.wrappedValue = .ideaEnlace(texto)
            textoIdea = ""
            return
        }
        var idea = Idea()
        idea.escapadaId = escapada.id
        idea.texto = texto
        idea.autorId = sesion.miId
        almacen.guardar(idea, en: .ideas)
        textoIdea = ""
    }
}
