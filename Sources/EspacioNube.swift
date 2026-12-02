import SwiftUI
import FirebaseFirestore

// ============================================================================
// ESPACIO EN LA NUBE GRATIS (Ajustes › Diagnóstico): Firebase gratis guarda
// hasta 1 GB para los dos. Las fotos de los retos y los billetes van dentro de
// Firestore, así que son lo que más ocupa. Si se llena, la nube deja de guardar
// cosas nuevas.
// Se calcula en el propio iPhone con la copia de la nube que ya tiene (sin
// descargar nada ni gastar lecturas): el tamaño de cada documento según las
// reglas de Firestore, más sus índices. Las fotos que este iPhone no ha visto
// nunca se cuentan con la media de las que sí tiene. Es una estimación.
// ============================================================================

struct MedidaEspacioNube: Codable, Equatable {
    var fecha: Date = Date()
    var bytesFotos: Double = 0
    var bytesBilletes: Double = 0
    var bytesResto: Double = 0
    var fotos: Int = 0
    var billetes: Int = 0
    var documentos: Int = 0
    var estimadas: Int = 0                  // fotos o billetes que no están en este iPhone (contados con la media)

    var total: Double { bytesFotos + bytesBilletes + bytesResto }
    var proporcion: Double { min(1, total / EspacioNube.limiteGratis) }
    var porcentaje: Int { Int((proporcion * 100).rounded()) }
}

@MainActor
final class EspacioNube: ObservableObject {
    static let compartido = EspacioNube()

    /// 1 GB: lo que guarda gratis Firestore (plan Spark).
    nonisolated static let limiteGratis: Double = 1_073_741_824
    /// Tamaño medio de una foto si este iPhone no tiene ninguna para medirla.
    private static let fotoMedia: Double = 450_000

    @Published private(set) var ultima: MedidaEspacioNube? = nil
    @Published private(set) var midiendo = false
    private var codigoCargado = ""

    private func clave(_ codigo: String) -> String { "escapadas_espacio_nube_\(codigo)" }

    /// La última medida guardada en este iPhone (para enseñarla al momento).
    func cargarGuardada(codigo: String) {
        guard codigoCargado != codigo else { return }
        codigoCargado = codigo
        if let datos = UserDefaults.standard.data(forKey: clave(codigo)),
           let m = try? JSONDecoder().decode(MedidaEspacioNube.self, from: datos) {
            ultima = m
        } else {
            ultima = nil
        }
    }

    /// Mide si la última medida es más antigua que `antiguedad` (o no hay ninguna).
    func medirSiHaceFalta(codigo: String, almacen: Almacen, antiguedad: TimeInterval = 6 * 3600) async {
        cargarGuardada(codigo: codigo)
        if let u = ultima, Date().timeIntervalSince(u.fecha) < antiguedad { return }
        // Con los datos aún llegando, la medida saldría corta.
        guard almacen.todoCargado else { return }
        await medir(codigo: codigo, almacen: almacen)
    }

    func medir(codigo: String, almacen: Almacen) async {
        guard !codigo.isEmpty, !midiendo else { return }
        midiendo = true
        defer { midiendo = false }
        let base = Firestore.firestore().collection("parejas").document(codigo)
        var m = MedidaEspacioNube()

        // Documentos normales (viajes, gastos, planes…): están todos en la copia del iPhone.
        var nombres = Coleccion.allCases.filter { $0 != .fotos && $0 != .billetesDatos }.map { $0.rawValue }
        nombres += ["miembros", "solicitudes"]
        for nombre in nombres {
            guard let instantanea = try? await base.collection(nombre).getDocuments(source: .cache) else { continue }
            for documento in instantanea.documents {
                m.bytesResto += Double(Self.tamano(documento))
                m.documentos += 1
            }
        }
        if let espacio = try? await base.getDocument(source: .cache), espacio.exists {
            m.bytesResto += Double(Self.tamano(espacio))
            m.documentos += 1
        }

        // Fotos y billetes: se miden los que hay en este iPhone; los demás, con la media.
        let fotos = await medirImagenes(base.collection(Coleccion.fotos.rawValue),
                                        cuantos: almacen.retos.filter { $0.completado }.count)
        let billetes = await medirImagenes(base.collection(Coleccion.billetesDatos.rawValue),
                                           cuantos: almacen.billetes.count)
        m.bytesFotos = fotos.bytes
        m.fotos = fotos.cuantos
        m.bytesBilletes = billetes.bytes
        m.billetes = billetes.cuantos
        m.estimadas = fotos.estimadas + billetes.estimadas
        m.fecha = Date()

        ultima = m
        codigoCargado = codigo
        if let datos = try? JSONEncoder().encode(m) {
            UserDefaults.standard.set(datos, forKey: clave(codigo))
        }
    }

    private func medirImagenes(_ coleccion: CollectionReference, cuantos: Int) async -> (bytes: Double, cuantos: Int, estimadas: Int) {
        let enIPhone = (try? await coleccion.getDocuments(source: .cache))?.documents ?? []
        let medidos = enIPhone.map { Double(Self.tamano($0)) }
        let suma = medidos.reduce(0, +)
        let total = max(cuantos, medidos.count)
        let faltan = max(0, total - medidos.count)
        let media = medidos.isEmpty ? Self.fotoMedia : suma / Double(medidos.count)
        return (suma + Double(faltan) * media, total, faltan)
    }

    // MARK: Tamaño según las reglas de Firestore

    /// Documento: nombre + campos + 32 bytes, y sus índices automáticos.
    nonisolated static func tamano(_ documento: DocumentSnapshot) -> Int {
        let nombreDoc = documento.reference.path.split(separator: "/").reduce(0) { $0 + $1.utf8.count + 1 } + 16
        var bytes = nombreDoc + 32
        var indices = 0
        for (campo, valor) in documento.data() ?? [:] {
            bytes += campo.utf8.count + 1 + tamano(valor: valor)
            indices += entradasIndice(nombreDoc: nombreDoc, campo: campo, valor: valor)
        }
        return bytes + indices
    }

    nonisolated static func tamano(valor: Any) -> Int {
        switch valor {
        case let s as String: return s.utf8.count + 1
        case let d as Data: return d.count
        case let m as [String: Any]: return m.reduce(0) { $0 + $1.key.utf8.count + 1 + tamano(valor: $1.value) }
        case let a as [Any]: return a.reduce(0) { $0 + tamano(valor: $1) }
        case is Timestamp: return 8
        case is GeoPoint: return 16
        case let r as DocumentReference: return r.path.utf8.count + 16
        case is NSNull: return 1
        default: return 8                   // números y sí/no
        }
    }

    /// Cada campo tiene dos índices (ascendente y descendente); las listas, uno por elemento.
    /// De los textos y datos largos solo se indexan los primeros 1500 bytes.
    nonisolated private static func entradasIndice(nombreDoc: Int, campo: String, valor: Any) -> Int {
        switch valor {
        case let m as [String: Any]:
            return m.reduce(0) { $0 + entradasIndice(nombreDoc: nombreDoc, campo: campo + "." + $1.key, valor: $1.value) }
        case let a as [Any]:
            return a.reduce(0) { $0 + nombreDoc + campo.utf8.count + 1 + min(tamano(valor: $1), 1500) + 32 }
        default:
            return 2 * (nombreDoc + campo.utf8.count + 1 + min(tamano(valor: valor), 1500) + 32)
        }
    }

    /// "182 MB"
    nonisolated static func texto(_ bytes: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }
}

// ============================================================================
// SECCIÓN EN AJUSTES › DIAGNÓSTICO
// ============================================================================

struct SeccionEspacioNube: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var espacio = EspacioNube.compartido
    @State private var liberando = false

    var body: some View {
        Section {
            if let m = espacio.ultima {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Usado")
                        Spacer()
                        Text("≈ \(EspacioNube.texto(m.total)) de 1 GB")
                            .font(.cifra(.subheadline))
                            .foregroundStyle(m.proporcion >= 0.8 ? Color.red : Tema.tinta)
                    }
                    BarraProgreso(valor: m.proporcion, color: m.proporcion >= 0.8 ? Color.red : (m.proporcion >= 0.5 ? Tema.ambar : Tema.salvia))
                    Text("\(m.porcentaje) % del espacio gratis")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                fila("📸 Fotos de los retos", detalle: "\(m.fotos)", bytes: m.bytesFotos)
                fila("🎫 Billetes y fotos guardadas", detalle: "\(m.billetes)", bytes: m.bytesBilletes)
                fila("🗂️ Todo lo demás", detalle: "\(m.documentos) documentos", bytes: m.bytesResto)
                if m.proporcion >= 0.8 {
                    Text("⚠️ Queda poco: cuando se llene, la nube dejará de guardar cosas nuevas. Borrad fotos de retos o billetes de viajes que ya pasaron (una copia de seguridad con imágenes los guarda antes en Archivos).")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                // Fotos y billetes de viajes de hace más de un año: se ofrecen para liberar espacio.
                let liberables = almacen.imagenesLiberables()
                let cuantas = liberables.retos.count + liberables.billetes.count
                if cuantas > 0 {
                    Button {
                        liberando = true
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Liberar espacio", systemImage: "archivebox")
                            Text("\(cuantas) \(cuantas == 1 ? "imagen" : "imágenes") de viajes de hace más de un año: se guardan en Archivos y se quitan de la nube.")
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                    }
                }
                if m.estimadas > 0 {
                    Text("\(m.estimadas) \(m.estimadas == 1 ? "imagen no se ha visto" : "imágenes no se han visto") nunca en este iPhone: se cuentan con el tamaño medio de las demás.")
                        .font(.caption2)
                        .foregroundStyle(Tema.tintaSuave)
                }
                Text("Medido \(m.fecha.formatted(.relative(presentation: .named))).")
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            } else if !espacio.midiendo {
                Text("Todavía sin medir.")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }

            Button {
                Task { await espacio.medir(codigo: sesion.codigo, almacen: almacen) }
            } label: {
                HStack {
                    Label("Medir ahora", systemImage: "internaldrive")
                    Spacer()
                    if espacio.midiendo { ProgressView() }
                }
            }
            .disabled(espacio.midiendo)
        } header: {
            Text("Espacio en la nube")
        } footer: {
            Text("Firebase gratis guarda hasta 1 GB para los dos. Se calcula en este iPhone, sin gastar datos, y es aproximado.")
        }
        .task { await espacio.medirSiHaceFalta(codigo: sesion.codigo, almacen: almacen) }
        .sheet(isPresented: $liberando) {
            LiberarEspacioView()
        }
    }

    private func fila(_ titulo: String, detalle: String, bytes: Double) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titulo)
            Spacer(minLength: 8)
            Text("\(detalle) · ≈ \(EspacioNube.texto(bytes))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Tema.tintaSuave)
        }
    }
}

/// Aviso en Ajustes › Sincronización si la nube gratis está casi llena (80 % o más).
struct AvisoEspacioNube: View {
    @ObservedObject private var espacio = EspacioNube.compartido

    var body: some View {
        if let m = espacio.ultima, m.proporcion >= 0.8 {
            Label("La nube gratis está al \(m.porcentaje) % (≈ \(EspacioNube.texto(m.total)) de 1 GB). Mira «Diagnóstico».",
                  systemImage: "exclamationmark.icloud")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }
}
