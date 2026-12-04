import SwiftUI

// ============================================================================
// VARIOS ESPACIOS EN EL MISMO IPHONE
//  · Cada espacio es un código (la pareja, los amigos…) con sus propios viajes,
//    gastos y miembros. El iPhone guarda la lista (Sesion.espacios) y abre uno.
//  · Con el mismo usuario anónimo de Firebase: las reglas solo miran que este
//    iPhone esté en «accesos» de cada espacio, así que no cambian.
//  · El título, el emoji y el tipo (pareja o grupo) están en el documento del
//    espacio, para que todos lo vean igual.
//  · SelectorEspacio: arriba en Próximas. SeccionEspacio: en Ajustes.
// ============================================================================

/// Botón de Próximas para cambiar de espacio o añadir otro.
struct SelectorEspacio: View {
    @EnvironmentObject var sesion: Sesion
    @State private var anadiendo = false

    var body: some View {
        Menu {
            Section("Tus espacios") {
                ForEach(sesion.espacios) { e in
                    Button {
                        if e.codigo != sesion.codigo { sesion.cambiar(a: e.codigo) }
                    } label: {
                        if e.codigo == sesion.codigo {
                            Label("\(e.emojiVisible) \(e.tituloVisible)", systemImage: "checkmark")
                        } else {
                            Text("\(e.emojiVisible) \(e.tituloVisible)")
                        }
                    }
                }
            }
            Button {
                anadiendo = true
            } label: {
                Label("Añadir otro espacio", systemImage: "plus")
            }
        } label: {
            HStack(spacing: 3) {
                Text(sesion.espacioActual?.emojiVisible ?? "💑")
                Image(systemName: "chevron.down")
                    .font(.caption2.bold())
            }
        }
        .accessibilityLabel("Espacio: \(sesion.espacioActual?.tituloVisible ?? ""). Cambiar o añadir otro")
        .sheet(isPresented: $anadiendo) {
            BienvenidaView(anadiendo: true)
        }
    }
}

/// Ajustes › Este espacio: título, emoji y si es de pareja o de un grupo de amigos.
struct SeccionEspacio: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    @State private var titulo = ""
    @State private var emoji = ""
    @State private var confirmandoGrupo = false

    private var tipo: TipoEspacio { almacen.tipoEspacio }

    private var textoPie: String {
        switch tipo {
        case .empresa:
            return almacen.soyGestor
                ? "Sois gestor de viajes: elegís quién viaja, seguís los visados y decidís quién entra. Podéis nombrar más gestores en Seguridad."
                : "Los gestores de viajes eligen quién viaja y deciden quién entra. Vosotros podéis actualizar el estado de vuestro visado en cada viaje."
        case .grupo:
            return "Un grupo puede tener las personas que queráis: cada gasto se reparte entre quienes elijáis y la app calcula quién paga a quién."
        case .pareja:
            return "Para viajar con amigos, crea otro espacio desde el botón de arriba a la izquierda en Próximas (junto a tu nombre); podréis cambiar de uno a otro cuando queráis."
        }
    }

    private var cambiado: Bool {
        titulo.recortado != almacen.tituloEspacio || emoji.recortado != almacen.emojiEspacio
    }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                TextField(tipo.emojiPorDefecto, text: $emoji)
                    .frame(width: 44)
                    .multilineTextAlignment(.center)
                    .onChange(of: emoji) { _, nuevo in
                        // Un solo emoji (o lo que quepa en un carácter).
                        if nuevo.count > 1, let ultimo = nuevo.last { emoji = String(ultimo) }
                    }
                TextField(tipo.tituloPorDefecto, text: $titulo)
                    .textInputAutocapitalization(.sentences)
            }
            .disabled(!almacen.soyGestor)       // en una empresa, solo los gestores
            if cambiado && almacen.soyGestor {
                Button("Guardar título y emoji") {
                    almacen.guardarDatosEspacio(titulo: titulo, emoji: emoji, tipo: tipo)
                    sesion.actualizarDatos(codigo: sesion.codigo, titulo: titulo.recortado,
                                           emoji: emoji.recortado, tipo: tipo)
                }
            }
            HStack {
                Text("Con quién")
                Spacer()
                Text(tipo.etiqueta)
                    .foregroundStyle(Tema.tintaSuave)
            }
            if tipo == .pareja {
                Button("Convertir en grupo de amigos") { confirmandoGrupo = true }
            }
        } header: {
            Text("Este espacio")
        } footer: {
            Text(textoPie)
        }
        .onAppear {
            titulo = almacen.tituloEspacio
            emoji = almacen.emojiEspacio
        }
        .confirmationDialog("¿Convertir en grupo de amigos?", isPresented: $confirmandoGrupo, titleVisibility: .visible) {
            Button("Convertir en grupo") {
                almacen.guardarDatosEspacio(titulo: titulo, emoji: emoji, tipo: .grupo)
                sesion.actualizarDatos(codigo: sesion.codigo, titulo: titulo.recortado,
                                       emoji: emoji.recortado, tipo: .grupo)
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Podrá entrar más gente y los gastos se repartirán entre varios. Los gastos que ya tenéis se repartirán entre todos los miembros (los de «solo de quien paga» seguirán siendo suyos). No se puede deshacer desde la app.")
        }
    }
}
