import SwiftUI

// ============================================================================
// LIBERAR ESPACIO EN LA NUBE (Ajustes › Diagnóstico › Espacio en la nube)
// Las fotos de los retos y los billetes de viajes que terminaron hace más de
// un año se pueden quitar de la nube, en dos pasos y en este orden:
//   1. Guardar una copia de seguridad con esas imágenes en Archivos.
//   2. Borrarlas de la nube (solo las que han entrado en la copia).
// Los retos siguen como hechos; los billetes desaparecen de sus reservas.
// Todo vuelve con Ajustes › Copia de seguridad › Restaurar desde una copia.
// ============================================================================

struct LiberarEspacioView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    // Lo que se puede liberar, fijado al abrir (no cambia mientras se hace la copia).
    @State private var retosABorrar: [Reto] = []
    @State private var billetesABorrar: [Billete] = []
    @State private var cargado = false

    @State private var copia: CopiaSeguridad? = nil
    @State private var documento: DocumentoCopia? = nil
    @State private var preparando = false
    @State private var exportando = false
    @State private var copiaGuardada = false
    @State private var confirmandoBorrar = false
    @State private var borrando = false
    @State private var terminado = false
    @State private var mensaje: String? = nil

    private var total: Int { retosABorrar.count + billetesABorrar.count }

    /// Las imágenes que de verdad han entrado en la copia (las demás no se tocan).
    private var enLaCopia: Int {
        guard let c = copia else { return 0 }
        return retosABorrar.filter { c.fotos[$0.id] != nil }.count
            + billetesABorrar.filter { c.imagenesBilletes[$0.id] != nil }.count
    }

    private var nombreArchivo: String {
        "Escapadas-fotos-antiguas-\(Date().formatted(.iso8601.year().month().day()))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Las fotos de los retos y los billetes son lo que más ocupa en la nube gratis. Los de viajes que terminaron hace más de un año se pueden guardar en Archivos y quitar de la nube.")
                        .font(.subheadline)
                        .foregroundStyle(Tema.tinta)
                }

                if cargado && total == 0 && !terminado {
                    Section {
                        Text("No hay fotos ni billetes de viajes de hace más de un año.")
                            .font(.subheadline)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                } else if total > 0 {
                    Section {
                        ForEach(viajes) { e in
                            HStack {
                                Text("\(e.icono) \(e.destino)")
                                    .foregroundStyle(Tema.tinta)
                                Spacer(minLength: 8)
                                Text(resumen(e))
                                    .font(.caption)
                                    .foregroundStyle(Tema.tintaSuave)
                            }
                        }
                    } header: {
                        CabeceraSeccion(titulo: "Viajes de hace más de un año")
                    }

                    pasoCopia
                    pasoBorrar
                }
            }
            .fondoPapel()
            .navigationTitle("Liberar espacio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(terminado ? "Listo" : "Cerrar") { dismiss() }
                }
            }
            .interactiveDismissDisabled(preparando || borrando)
            .onAppear {
                guard !cargado else { return }
                let liberables = almacen.imagenesLiberables()
                retosABorrar = liberables.retos
                billetesABorrar = liberables.billetes
                cargado = true
            }
            .fileExporter(isPresented: $exportando, document: documento, contentType: .json, defaultFilename: nombreArchivo) { resultado in
                switch resultado {
                case .success:
                    copiaGuardada = true
                case .failure(let error):
                    mensaje = "No se pudo guardar la copia: \(error.localizedDescription)"
                }
                documento = nil
            }
            .confirmationDialog(
                "¿Borrar \(enLaCopia) \(enLaCopia == 1 ? "imagen" : "imágenes") de la nube?",
                isPresented: $confirmandoBorrar,
                titleVisibility: .visible
            ) {
                Button("Borrar de la nube", role: .destructive) { borrar() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se borran para los dos iPhones y la web, y no se puede deshacer: solo volverán restaurando la copia que acabáis de guardar en Archivos. Los retos siguen como hechos; los billetes desaparecen de sus reservas.")
            }
            .alert("Liberar espacio", isPresented: Binding(get: { mensaje != nil }, set: { if !$0 { mensaje = nil } })) {
                Button("Vale", role: .cancel) {}
            } message: {
                Text(mensaje ?? "")
            }
        }
    }

    // MARK: Paso 1: la copia

    private var pasoCopia: some View {
        Section {
            if copiaGuardada {
                Label("Copia guardada en Archivos", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Tema.salvia)
            } else {
                Button {
                    prepararCopia()
                } label: {
                    HStack {
                        Label("Guardar copia con estas imágenes", systemImage: "externaldrive.badge.icloud")
                        Spacer()
                        if preparando { ProgressView() }
                    }
                }
                .disabled(preparando || borrando)
            }
            if copia != nil && enLaCopia < total {
                Text("⚠️ \(total - enLaCopia) no se \(total - enLaCopia == 1 ? "ha" : "han") podido descargar (¿sin conexión?). Esas se quedan en la nube.")
                    .font(.caption)
                    .foregroundStyle(Tema.ambar)
            }
        } header: {
            CabeceraSeccion(titulo: "1. Guardar una copia")
        } footer: {
            Text("Guardadla en iCloud Drive o en «En mi iPhone». Es una copia de seguridad normal: tiene todos vuestros datos y estas imágenes. No la compartáis.")
        }
    }

    // MARK: Paso 2: borrar

    private var pasoBorrar: some View {
        Section {
            if terminado {
                Label("Hecho: ya no ocupan espacio en la nube", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Tema.salvia)
            } else {
                Button(role: .destructive) {
                    confirmandoBorrar = true
                } label: {
                    HStack {
                        Label("Borrar \(enLaCopia) \(enLaCopia == 1 ? "imagen" : "imágenes") de la nube", systemImage: "trash")
                        Spacer()
                        if borrando { ProgressView() }
                    }
                }
                .disabled(!copiaGuardada || enLaCopia == 0 || borrando)
            }
        } header: {
            CabeceraSeccion(titulo: "2. Borrarlas de la nube")
        } footer: {
            Text(copiaGuardada
                 ? "Solo se borran las que están dentro de la copia."
                 : "Se activa cuando la copia esté guardada.")
        }
    }

    // MARK: Datos

    private var viajes: [Escapada] {
        let ids = Set(retosABorrar.map { $0.escapadaId } + billetesABorrar.map { $0.escapadaId })
        return almacen.escapadasDeHaceMasDeUnAno().filter { ids.contains($0.id) }
    }

    private func resumen(_ e: Escapada) -> String {
        let fotos = retosABorrar.filter { $0.escapadaId == e.id }.count
        let billetes = billetesABorrar.filter { $0.escapadaId == e.id }.count
        var partes: [String] = []
        if fotos > 0 { partes.append("\(fotos) \(fotos == 1 ? "foto" : "fotos")") }
        if billetes > 0 { partes.append("\(billetes) \(billetes == 1 ? "billete" : "billetes")") }
        return partes.joined(separator: " · ")
    }

    private func prepararCopia() {
        preparando = true
        let viajes = Set(retosABorrar.map { $0.escapadaId } + billetesABorrar.map { $0.escapadaId })
        Task {
            let c = await almacen.crearCopia(codigo: sesion.codigo, conImagenes: true, soloImagenesDe: viajes)
            preparando = false
            copia = c
            do {
                documento = DocumentoCopia(datos: try CopiaSeguridad.codificador().encode(c))
                exportando = true
            } catch {
                mensaje = "No se pudo crear la copia: \(error.localizedDescription)"
            }
        }
    }

    private func borrar() {
        guard let c = copia, copiaGuardada else { return }
        borrando = true
        Task {
            let n = await almacen.liberarEspacio(retos: retosABorrar, billetes: billetesABorrar, copia: c)
            borrando = false
            if n > 0 {
                terminado = true
                mensaje = "Listo: \(n) \(n == 1 ? "imagen borrada" : "imágenes borradas") de la nube."
                await EspacioNube.compartido.medir(codigo: sesion.codigo, almacen: almacen)
            } else {
                mensaje = "No se ha podido borrar nada. Revisad la conexión y probad otra vez."
            }
        }
    }
}
