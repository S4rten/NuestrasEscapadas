import SwiftUI
import MetricKit

// ============================================================================
// CIERRES INESPERADOS (Ajustes › Diagnóstico › Cierres de la app)
// Como la app se instala con Sideloadly, Apple no le manda a nadie los informes de
// cierres. Aquí se guardan en el propio iPhone (no se suben a ningún sitio):
//  · Informes de iOS (MetricKit): al abrir la app, iOS entrega lo que pasó en un cierre
//    o bloqueo anterior. Se guarda un resumen y el informe completo para compartirlo.
//  · Marca propia: si la app estaba en primer plano y la siguiente vez arranca sin
//    haber pasado a segundo plano, es que se cerró sola mientras la usabais (esto
//    funciona aunque iOS no entregue su informe).
// ============================================================================

struct InformeCierre: Codable, Identifiable, Equatable {
    var id: String
    var fecha: Date
    /// «Cierre inesperado», «Se quedó colgada»…
    var tipo: String
    /// Resumen en claro (motivo, versión de la app y de iOS).
    var detalle: String
    /// Nombre del informe completo de iOS en la carpeta de informes ("" si no hay).
    var archivo: String = ""
}

@MainActor
final class RegistroCierres: NSObject, ObservableObject, MXMetricManagerSubscriber {
    static let compartido = RegistroCierres()

    @Published private(set) var informes: [InformeCierre] = []
    private var arrancado = false

    /// Como mucho se guardan estos (los más recientes).
    nonisolated static let maximo = 15

    private enum Clave {
        static let enPrimerPlano = "cierres_en_primer_plano_v1"
        static let primerPlanoDesde = "cierres_primer_plano_desde_v1"
        /// Al borrar los informes: los de iOS de antes no vuelven a entrar.
        static let borradoHasta = "cierres_borrado_hasta_v1"
    }

    nonisolated static var carpeta: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Cierres", isDirectory: true)
    }

    private static var archivoLista: URL { carpeta.appendingPathComponent("lista.json") }

    // MARK: Arranque

    /// Al abrir la app (RaizView): lee lo guardado, mira si la última vez se cerró sola y
    /// empieza a recibir los informes de iOS.
    func arrancar() {
        guard !arrancado else { return }
        arrancado = true
        informes = Self.leerLista()
        let d = UserDefaults.standard
        if d.bool(forKey: Clave.enPrimerPlano) {
            let desde = d.object(forKey: Clave.primerPlanoDesde) as? Date ?? Date()
            anadir([(InformeCierre(id: "marca-\(Int(desde.timeIntervalSince1970))", fecha: desde,
                                   tipo: "Se cerró sola",
                                   detalle: "La app se cerró mientras la usabais (sin pasar a segundo plano). Si iOS entrega su informe, sale aparte con más detalle."),
                   nil)])
            d.set(false, forKey: Clave.enPrimerPlano)
        }
        MXMetricManager.shared.add(self)
        // Lo que iOS ya entregó en las últimas 24 h (aunque la app no lo recogiera).
        anadir(MXMetricManager.shared.pastDiagnosticPayloads.flatMap { Self.resumir($0) })
    }

    /// La app pasa a primer plano o sale de él (RaizView, con scenePhase; también al abrirla).
    func cambioDeFase(_ fase: ScenePhase) {
        arrancar()          // la primera vez: antes de tocar la marca, se mira la de la última vez
        let d = UserDefaults.standard
        if fase == .active {
            d.set(true, forKey: Clave.enPrimerPlano)
            d.set(Date(), forKey: Clave.primerPlanoDesde)
        } else {
            d.set(false, forKey: Clave.enPrimerPlano)
        }
    }

    // MARK: Informes de iOS

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        // Los datos se sacan aquí mismo (iOS llama desde otro hilo).
        let nuevos = payloads.flatMap { RegistroCierres.resumir($0) }
        Task { @MainActor in RegistroCierres.compartido.anadir(nuevos) }
    }

    /// Resumen de cada cierre o bloqueo de un informe de iOS, con su informe completo.
    nonisolated static func resumir(_ p: MXDiagnosticPayload) -> [(InformeCierre, Data?)] {
        var lista: [(InformeCierre, Data?)] = []
        let fecha = p.timeStampEnd
        func meter(_ diagnostico: MXDiagnostic, tipo: String, motivo: String, indice: Int) {
            let meta = diagnostico.metaData
            let version = "app \(diagnostico.applicationVersion) (\(meta.applicationBuildVersion))"
            let id = "ios-\(Int(fecha.timeIntervalSince1970))-\(tipo)-\(indice)"
            let detalle = [motivo, version, meta.osVersion].filter { !$0.isEmpty }.joined(separator: " · ")
            lista.append((InformeCierre(id: id, fecha: fecha, tipo: tipo, detalle: detalle, archivo: id + ".json"),
                          diagnostico.jsonRepresentation()))
        }
        for (i, c) in (p.crashDiagnostics ?? []).enumerated() {
            var motivo = textoSenal(c.signal?.intValue)
            if let razon = c.exceptionReason {
                motivo += " · \(razon.exceptionName): \(razon.composedMessage)"
            } else if let fin = c.terminationReason, !fin.isEmpty {
                motivo += " · \(fin)"
            }
            meter(c, tipo: "Cierre inesperado", motivo: motivo, indice: i)
        }
        for (i, h) in (p.hangDiagnostics ?? []).enumerated() {
            let segundos = h.hangDuration.converted(to: .seconds).value
            meter(h, tipo: "Se quedó colgada", motivo: String(format: "%.1f s sin responder", segundos)
                    .replacingOccurrences(of: ".", with: ","), indice: i)
        }
        for (i, c) in (p.cpuExceptionDiagnostics ?? []).enumerated() {
            meter(c, tipo: "Demasiado procesador", motivo: "iOS la paró por usar el procesador demasiado tiempo", indice: i)
        }
        for (i, e) in (p.diskWriteExceptionDiagnostics ?? []).enumerated() {
            meter(e, tipo: "Demasiadas escrituras", motivo: "iOS avisó de que escribía demasiado en el disco", indice: i)
        }
        return lista
    }

    /// Qué significa la señal con la que se cerró, en claro.
    nonisolated static func textoSenal(_ senal: Int?) -> String {
        switch senal {
        case 5?: return "Error de la app (SIGTRAP: por ejemplo, un dato que faltaba o una lista más corta de lo esperado)"
        case 6?: return "La app se abortó (SIGABRT)"
        case 9?: return "iOS la cerró (SIGKILL: memoria, tiempo de arranque o vigilancia)"
        case 10?, 11?: return "Acceso a memoria no válido (\(senal == 10 ? "SIGBUS" : "SIGSEGV"))"
        case 4?: return "Instrucción no válida (SIGILL)"
        case let s?: return "Señal \(s)"
        case nil: return "Sin señal"
        }
    }

    // MARK: Guardar

    private func anadir(_ nuevos: [(InformeCierre, Data?)]) {
        guard !nuevos.isEmpty else { return }
        try? FileManager.default.createDirectory(at: Self.carpeta, withIntermediateDirectories: true)
        let borradoHasta = UserDefaults.standard.object(forKey: Clave.borradoHasta) as? Date ?? .distantPast
        var lista = informes
        for (informe, datos) in nuevos where !lista.contains(where: { $0.id == informe.id }) {
            // iOS vuelve a dar los informes del último día: los ya borrados no se recuperan.
            if informe.id.hasPrefix("ios-") && informe.fecha <= borradoHasta { continue }
            if let datos, !informe.archivo.isEmpty {
                try? datos.write(to: Self.carpeta.appendingPathComponent(informe.archivo), options: .atomic)
            }
            lista.append(informe)
        }
        lista.sort { $0.fecha > $1.fecha }
        // Los que sobran se van con su informe completo.
        for viejo in lista.dropFirst(Self.maximo) where !viejo.archivo.isEmpty {
            try? FileManager.default.removeItem(at: Self.carpeta.appendingPathComponent(viejo.archivo))
        }
        informes = Array(lista.prefix(Self.maximo))
        Self.guardarLista(informes)
    }

    /// Borra todos los informes guardados.
    func borrarTodo() {
        try? FileManager.default.removeItem(at: Self.carpeta)
        UserDefaults.standard.set(Date(), forKey: Clave.borradoHasta)
        informes = []
    }

    /// El informe completo de iOS, para compartirlo (nil si no hay).
    func urlInforme(_ informe: InformeCierre) -> URL? {
        guard !informe.archivo.isEmpty else { return nil }
        let url = Self.carpeta.appendingPathComponent(informe.archivo)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func leerLista() -> [InformeCierre] {
        guard let datos = try? Data(contentsOf: archivoLista) else { return [] }
        let decodificador = JSONDecoder()
        decodificador.dateDecodingStrategy = .iso8601
        return (try? decodificador.decode([InformeCierre].self, from: datos)) ?? []
    }

    private static func guardarLista(_ lista: [InformeCierre]) {
        let codificador = JSONEncoder()
        codificador.dateEncodingStrategy = .iso8601
        guard let datos = try? codificador.encode(lista) else { return }
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        try? datos.write(to: archivoLista, options: .atomic)
    }
}

/// Ajustes › Diagnóstico: los cierres y bloqueos de la app en este iPhone.
struct SeccionCierres: View {
    @ObservedObject private var registro = RegistroCierres.compartido
    @State private var confirmandoBorrar = false

    var body: some View {
        Section {
            if registro.informes.isEmpty {
                Text("Ninguno guardado en este iPhone.")
                    .foregroundStyle(Tema.tintaSuave)
            } else {
                ForEach(registro.informes) { informe in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(informe.tipo)
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            Text(informe.fecha.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                        Text(informe.detalle)
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                            .textSelection(.enabled)
                        if let url = registro.urlInforme(informe) {
                            ShareLink(item: url) {
                                Label("Compartir el informe completo", systemImage: "square.and.arrow.up")
                                    .font(.caption)
                            }
                        }
                    }
                }
                Button("Borrar los informes", role: .destructive) { confirmandoBorrar = true }
            }
        } header: {
            Text("Cierres de la app")
        } footer: {
            Text("Se guardan solo en este iPhone. Si la app se cierra sola, aquí sale cuándo y, si iOS entrega su informe, por qué. Puede que iOS solo lo entregue con Ajustes › Privacidad y seguridad › Análisis y mejoras › «Compartir con desarrolladores de apps» activado.")
        }
        .confirmationDialog("¿Borrar los informes de cierres?", isPresented: $confirmandoBorrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { registro.borrarTodo() }
            Button("Cancelar", role: .cancel) {}
        }
    }
}
