import SwiftUI
import UIKit
import AppIntents

// ============================================================================
// COMPARTIR DESDE TIKTOK, INSTAGRAM O GOOGLE MAPS SIN COPIAR EL ENLACE
// La app ofrece a la app Atajos la acción «Guardar en Escapadas». Con un atajo
// que sale en el menú Compartir (se crea una vez: Ajustes › Compartir desde
// otras apps), desde TikTok basta con Compartir › Más › «Guardar en Escapadas»:
// la app se abre, preguntáis para qué viaje es, y sale la ventana «Idea desde
// un enlace» (IdeasDesdeEnlace.swift) ya leyendo el vídeo.
// No es una extensión: no gasta otro identificador de app con la firma gratuita.
// ============================================================================

/// Lo último que ha llegado desde Atajos (RaizView abre la ventana para guardarlo).
@MainActor
final class EnlaceCompartido: ObservableObject {
    static let compartido = EnlaceCompartido()
    @Published var pendiente: TextoCompartido? = nil
}

struct TextoCompartido: Identifiable, Equatable {
    let id = UUID()
    let texto: String
}

/// Acción de Atajos: abre la app con el enlace o el texto compartido.
struct GuardarEnEscapadasIntent: AppIntent {
    static var title: LocalizedStringResource = "Guardar en Escapadas"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Enlace o texto")
    var texto: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let limpio = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if !limpio.isEmpty {
            EnlaceCompartido.compartido.pendiente = TextoCompartido(texto: limpio)
        }
        return .result()
    }
}

// ============================================================================
// VENTANA: ¿PARA QUÉ VIAJE ES?
// ============================================================================

struct GuardarEnlaceCompartidoView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let texto: String
    @State private var elegidaId: String? = nil

    /// Viajes en curso o próximos (sin las sorpresas que aún no se pueden ver).
    private var candidatas: [Escapada] {
        almacen.escapadas
            .filter { !$0.yaVivida && !$0.sorpresaOculta(para: sesion.miId) }
            .sorted { $0.fechaInicio < $1.fechaInicio }
    }

    var body: some View {
        if let id = elegidaId, let e = almacen.escapada(id) {
            IdeaDesdeEnlaceView(escapada: e, textoPegado: texto)
        } else {
            NavigationStack {
                List {
                    Section {
                        Label(texto, systemImage: "link")
                            .font(.caption)
                            .lineLimit(3)
                            .foregroundStyle(Tema.tintaSuave)
                    } header: {
                        Text("Lo que has compartido")
                    }

                    if !almacen.escapadasCargadas {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Cargando vuestros viajes…")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                    } else if candidatas.isEmpty {
                        Section {
                            Text("No tenéis ningún viaje próximo. Cread antes la escapada (botón + de Próximas) y volved a compartir el enlace.")
                                .font(.subheadline)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                    } else {
                        Section {
                            ForEach(candidatas) { e in
                                Button {
                                    elegidaId = e.id
                                } label: {
                                    HStack(spacing: 12) {
                                        Text(e.icono)
                                            .font(.title2)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(e.titulo)
                                                .font(.titular(.headline))
                                                .foregroundStyle(Tema.tinta)
                                            Text("\(e.destino) · \(e.fechaInicio.formatted(date: .abbreviated, time: .omitted))")
                                                .font(.caption)
                                                .foregroundStyle(Tema.tintaSuave)
                                        }
                                        Spacer(minLength: 0)
                                        if e.diaDeHoy != nil {
                                            Chip(texto: "En curso", color: Tema.salvia)
                                        }
                                        Image(systemName: "chevron.right")
                                            .font(.caption.bold())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                        } header: {
                            Text("¿Para qué viaje es?")
                        } footer: {
                            Text("Se guarda como idea en la pestaña Lista de ese viaje, con el sitio en el mapa si la app lo encuentra.")
                        }
                    }
                }
                .fondoPapel()
                .navigationTitle("Guardar en Escapadas")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { dismiss() }
                    }
                }
            }
            // Con un solo viaje posible, no hace falta preguntar.
            .task(id: almacen.escapadasCargadas) {
                if elegidaId == nil && almacen.escapadasCargadas && candidatas.count == 1 {
                    elegidaId = candidatas.first?.id
                }
            }
        }
    }
}

// ============================================================================
// AJUSTES › COMPARTIR DESDE OTRAS APPS (cómo crear el atajo, una sola vez)
// ============================================================================

struct SeccionCompartirAtajo: View {
    var body: some View {
        Section {
            NavigationLink {
                GuiaCompartirAtajoView()
            } label: {
                Label("Compartir desde TikTok, Instagram o Maps", systemImage: "square.and.arrow.up.on.square")
            }
        } header: {
            Text("Compartir desde otras apps")
        } footer: {
            Text("Para guardar ideas desde el botón Compartir de otras apps, sin copiar ni pegar el enlace.")
        }
    }
}

struct GuiaCompartirAtajoView: View {
    @Environment(\.openURL) private var abrirURL

    private let pasos: [String] = [
        "Abre la app Atajos y toca + (arriba a la derecha) para crear un atajo nuevo.",
        "Toca «Añadir acción», busca «Escapadas» y elige «Guardar en Escapadas».",
        "Toca ⓘ (abajo) y activa «Mostrar en hoja de compartir». Arriba saldrá «Recibir … de la hoja de compartir»: deja URL y Texto.",
        "En la acción, toca «Enlace o texto» y elige «Entrada del atajo».",
        "Ponle de nombre «Guardar en Escapadas» (arriba, en el nombre del atajo) y toca OK."
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Array(pasos.enumerated()), id: \.offset) { i, paso in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)")
                            .font(.subheadline.bold())
                            .frame(width: 26, height: 26)
                            .background(Color.accentColor.opacity(0.15))
                            .clipShape(Circle())
                        Text(paso)
                            .font(.subheadline)
                    }
                    .padding(.vertical, 2)
                }
                Button {
                    if let url = URL(string: "shortcuts://") { abrirURL(url) }
                } label: {
                    Label("Abrir Atajos", systemImage: "arrow.up.forward.app")
                }
            } header: {
                Text("Una sola vez, en cada iPhone")
            } footer: {
                Text("Si «Escapadas» no sale al buscar la acción, abre la app una vez y vuelve a Atajos.")
            }

            Section {
                Label("TikTok: Compartir › Más (…) › Guardar en Escapadas", systemImage: "play.rectangle")
                Label("Instagram: avión de papel › Compartir en… › Guardar en Escapadas", systemImage: "camera")
                Label("Google Maps y YouTube: Compartir › Guardar en Escapadas", systemImage: "map")
            } header: {
                Text("Después, desde cualquier app")
            } footer: {
                Text("La app se abre, eliges el viaje y saca sola el sitio del vídeo o del mapa, como al pegar el enlace en Lista › Ideas.")
            }
        }
        .fondoPapel()
        .navigationTitle("Compartir desde otras apps")
        .navigationBarTitleDisplayMode(.inline)
    }
}
