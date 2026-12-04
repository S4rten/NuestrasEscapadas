import SwiftUI

// ============================================================================
// COPIA AUTOMÁTICA: una vez por semana la app guarda sola una copia de
// seguridad en Archivos › En mi iPhone › Escapadas › Copias automáticas.
//  · Sin fotos ni billetes, para que ocupe poco (para eso está la copia manual).
//  · Se quedan las 4 últimas (un mes); las más viejas se borran solas.
//  · Se recupera igual que una copia manual: Ajustes › Copia de seguridad ›
//    Restaurar desde una copia (solo vuelve a crear lo que falte).
//  · Se queda en este iPhone: no se sube a ningún sitio.
//  · Lleva el código del espacio, así que se guarda con la protección completa
//    de iOS: solo se puede leer con el iPhone desbloqueado.
// ============================================================================

enum ClaveCopiaAuto {
    static let activada = "escapadas_copia_auto"
    static let ultima = "escapadas_copia_auto_ultima"
}

@MainActor
enum CopiaAutomatica {
    static let carpeta = "Copias automáticas"
    private static let prefijo = "Escapadas-auto-"
    private static let cadaCuanto: TimeInterval = 7 * 24 * 3600
    private static let cuantasGuardar = 4

    static var activada: Bool {
        (UserDefaults.standard.object(forKey: ClaveCopiaAuto.activada) as? Bool) ?? true
    }

    // Con varios espacios, cada uno tiene su copia semanal y sus 4 últimas. Las copias se
    // distinguen por las 4 primeras letras del código («Escapadas-auto-K7QM-2026-12-04.json»).

    /// Las 4 primeras letras del código: con eso basta para separar las copias de cada espacio.
    nonisolated static func etiqueta(_ codigo: String) -> String {
        String(codigo.prefix(4))
    }

    /// Cuándo se hizo la última copia de un espacio (la de antes de haber varios, si no hay).
    static func ultima(codigo: String) -> Date? {
        let d = UserDefaults.standard
        var segundos = d.double(forKey: ClaveCopiaAuto.ultima + "_" + etiqueta(codigo))
        if segundos <= 0 { segundos = d.double(forKey: ClaveCopiaAuto.ultima) }
        return segundos > 0 ? Date(timeIntervalSince1970: segundos) : nil
    }

    /// Hace la copia si está activada, ya han llegado los datos y hace más de una semana de la última.
    static func hacerSiToca(almacen: Almacen, codigo: String) async {
        guard activada, !codigo.isEmpty, almacen.escapadasCargadas, !almacen.escapadas.isEmpty else { return }
        if let ultima = ultima(codigo: codigo), Date().timeIntervalSince(ultima) < cadaCuanto { return }
        await hacerAhora(almacen: almacen, codigo: codigo)
    }

    /// Guarda una copia ya mismo. Devuelve el error, o nil si ha ido bien.
    @discardableResult
    static func hacerAhora(almacen: Almacen, codigo: String) async -> String? {
        let copia = await almacen.crearCopia(codigo: codigo, conImagenes: false)
        do {
            let datos = try CopiaSeguridad.codificador().encode(copia)
            let destino = try carpetaCopias()
            let nombre = prefijo + etiqueta(codigo) + "-" + Date().formatted(.iso8601.year().month().day()) + ".json"
            // Lleva el código del espacio: solo se puede leer con el iPhone desbloqueado.
            try datos.write(to: destino.appendingPathComponent(nombre), options: [.atomic, .completeFileProtection])
            let ahora = Date().timeIntervalSince1970
            UserDefaults.standard.set(ahora, forKey: ClaveCopiaAuto.ultima + "_" + etiqueta(codigo))
            UserDefaults.standard.set(ahora, forKey: ClaveCopiaAuto.ultima)
            borrarAntiguas(en: destino, codigo: codigo)
            protegerLasDeAntes(en: destino)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Documentos/Copias automáticas (se ve en Archivos › En mi iPhone › Escapadas).
    private static func carpetaCopias() throws -> URL {
        let documentos = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let url = documentos.appendingPathComponent(carpeta, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Las copias guardadas antes de esta versión se escribieron sin protección: se les pone.
    /// Solo cambia el permiso de lectura del archivo, no su contenido. Nunca toca otros archivos.
    private static func protegerLasDeAntes(en carpeta: URL) {
        let fm = FileManager.default
        guard let archivos = try? fm.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil) else { return }
        for copia in archivos where esCopiaAutomatica(copia.lastPathComponent) {
            let actual = (try? fm.attributesOfItem(atPath: copia.path))?[.protectionKey] as? FileProtectionType
            guard actual != .complete else { continue }
            try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: copia.path)
        }
    }

    /// «Escapadas-auto-AAAA-MM-DD.json»: así nunca se toca ningún otro archivo de la carpeta.
    nonisolated static func esCopiaAutomatica(_ nombre: String) -> Bool {
        nombre.hasPrefix("Escapadas-auto-") && nombre.hasSuffix(".json")
    }

    /// Deja solo las últimas copias automáticas de este espacio. Nunca toca ningún otro archivo.
    private static func borrarAntiguas(en carpeta: URL, codigo: String) {
        let fm = FileManager.default
        guard let archivos = try? fm.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil) else { return }
        let nombres = archivos.map(\.lastPathComponent)
        for vieja in copiasQueSobran(nombres, codigo: codigo, guardar: cuantasGuardar) {
            try? fm.removeItem(at: carpeta.appendingPathComponent(vieja))
        }
    }

    /// Las copias de un espacio que sobran (las más viejas a partir de `guardar`). Las de
    /// antes de haber varios espacios («Escapadas-auto-AAAA-MM-DD.json») cuentan como de
    /// cualquier espacio, así se van yendo solas.
    nonisolated static func copiasQueSobran(_ nombres: [String], codigo: String, guardar: Int) -> [String] {
        let propio = "Escapadas-auto-" + etiqueta(codigo) + "-"
        let suyas = nombres.filter { n in
            guard esCopiaAutomatica(n) else { return false }
            if n.hasPrefix(propio) { return true }
            // De antes: solo el prefijo y la fecha («Escapadas-auto-AAAA-MM-DD.json»), sin
            // etiqueta (un código puede empezar por un número: se mira el largo).
            return n.count == "Escapadas-auto-".count + "AAAA-MM-DD.json".count
        }
        // La fecha va al final del nombre (AAAA-MM-DD.json): se ordena por ella.
        let ordenadas = suyas.sorted { String($0.suffix(15)) > String($1.suffix(15)) }
        return Array(ordenadas.dropFirst(guardar))
    }
}

/// Sección de Ajustes: copia automática semanal.
struct SeccionCopiaAutomatica: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    @AppStorage(ClaveCopiaAuto.activada) private var activada = true
    /// Solo para redibujar al hacer una copia; la fecha que se enseña es la de este espacio.
    @AppStorage(ClaveCopiaAuto.ultima) private var ultimaGeneral: Double = 0
    private var ultima: Double {
        _ = ultimaGeneral
        return CopiaAutomatica.ultima(codigo: sesion.codigo)?.timeIntervalSince1970 ?? 0
    }
    @State private var guardando = false
    @State private var mensaje: String? = nil

    var body: some View {
        Section {
            Toggle("Copia automática cada semana", isOn: $activada)

            if activada {
                Button {
                    guardarAhora()
                } label: {
                    HStack {
                        Label("Hacer una copia ahora", systemImage: "clock.arrow.circlepath")
                        Spacer()
                        if guardando { ProgressView() }
                    }
                }
                .disabled(guardando || !almacen.escapadasCargadas)

                if ultima > 0 {
                    Text("Última: \(Date(timeIntervalSince1970: ultima).formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                if let mensaje = mensaje {
                    Text(mensaje)
                        .font(.caption)
                        .foregroundStyle(mensaje.hasPrefix("✅") ? Tema.salvia : Tema.ambar)
                }
            }
        } header: {
            Text("Copia automática")
        } footer: {
            Text("Se guarda sola en Archivos › En mi iPhone › Escapadas › \(CopiaAutomatica.carpeta) (las 4 últimas de cada espacio, sin fotos ni billetes) y no se sube a ningún sitio. Para recuperarla: «Restaurar desde una copia». Contiene vuestros datos y el código del espacio: no la compartas.")
        }
    }

    private func guardarAhora() {
        guardando = true
        mensaje = nil
        Task {
            let error = await CopiaAutomatica.hacerAhora(almacen: almacen, codigo: sesion.codigo)
            guardando = false
            mensaje = error.map { "No se pudo guardar la copia: \($0)" } ?? "✅ Copia guardada en Archivos."
        }
    }
}
