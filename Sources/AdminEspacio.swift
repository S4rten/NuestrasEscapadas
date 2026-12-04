import SwiftUI

// ============================================================================
// ADMIN DEL ESPACIO
// Quien crea el espacio (pareja, grupo o empresa) es su admin: el campo `admin`
// del espacio lleva el UID de su iPhone (Almacen.guardarDatosEspacio). Puede
// pasárselo a otro iPhone en Ajustes › Seguridad y es el único que puede borrar
// el espacio entero (Almacen.borrarEspacioEntero). En los espacios de antes, sin
// admin, lo reclama el iPhone que lleva más tiempo dentro.
// Los demás iPhones ven «El admin ha borrado este espacio» y se les quita.
// ============================================================================

/// Ajustes › «Borrar el espacio entero» (solo el admin).
struct SeccionBorrarEspacio: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var red = MonitorConexion.compartido
    /// Al terminar (cerrar Ajustes).
    let alTerminar: () -> Void

    @State private var confirmando = false
    @State private var ultimoAviso = false
    @State private var borrando = false
    @State private var error: String? = nil

    private var titulo: String {
        sesion.espacioActual?.tituloVisible ?? "este espacio"
    }

    var body: some View {
        Section {
            Button(role: .destructive) {
                confirmando = true
            } label: {
                HStack {
                    Label(borrando ? "Borrando…" : "Borrar el espacio entero", systemImage: "trash.fill")
                    Spacer()
                    if borrando { ProgressView() }
                }
            }
            .disabled(borrando || !red.hayConexion)

            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Tema.ambar)
            }
        } header: {
            Text("Admin del espacio")
        } footer: {
            Text((red.hayConexion ? "" : "Hace falta conexión. ")
                 + "Eres el admin. Borra de la nube todos los viajes, gastos, fotos, billetes y demás, y saca a todos los iPhones: no se puede deshacer. Antes se guarda una copia en este iPhone (Archivos › En mi iPhone › Escapadas › Copias automáticas).")
        }
        .confirmationDialog("¿Borrar «\(titulo)» entero?", isPresented: $confirmando, titleVisibility: .visible) {
            Button("Sí, borrar el espacio", role: .destructive) {
                ultimoAviso = true
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borra para todos, no solo en este iPhone. Si solo quieres irte, usa «Salir de este espacio».")
        }
        .alert("¿Seguro? No se puede deshacer", isPresented: $ultimoAviso) {
            Button("Borrar para siempre", role: .destructive) { borrar() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Todos los iPhones perderán «\(titulo)» y nadie podrá volver a entrar con su código.")
        }
    }

    private func borrar() {
        let codigo = sesion.codigo
        borrando = true
        error = nil
        Task {
            // Por si acaso: una última copia en este iPhone antes de borrar nada.
            await CopiaAutomatica.hacerAhora(almacen: almacen, codigo: codigo)
            do {
                try await almacen.borrarEspacioEntero()
                await Avisos.compartido.quitarAvisos(deEspacio: codigo)
                almacen.desconectar()
                sesion.salir()
                alTerminar()
            } catch {
                borrando = false
                self.error = "No se pudo terminar de borrar (\(error.localizedDescription)). Vuelve a intentarlo con conexión: sigue donde se quedó."
            }
        }
    }
}

/// «El admin ha borrado este espacio»: en los demás iPhones, se quita de la lista.
private struct AvisoEspacioBorrado: ViewModifier {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    func body(content: Content) -> some View {
        content
            .alert("El admin ha borrado este espacio", isPresented: Binding(
                get: { almacen.espacioBorrado },
                set: { _ in }
            )) {
                Button("Entendido") {
                    let codigo = sesion.codigo
                    Task { await Avisos.compartido.quitarAvisos(deEspacio: codigo) }
                    almacen.desconectar()
                    sesion.salir()
                }
            } message: {
                Text("«\(sesion.espacioActual?.tituloVisible ?? "Este espacio")» ya no existe: sus viajes y datos se han borrado de la nube. Se quita de este iPhone.")
            }
    }
}

extension View {
    func avisoEspacioBorrado() -> some View {
        modifier(AvisoEspacioBorrado())
    }
}
