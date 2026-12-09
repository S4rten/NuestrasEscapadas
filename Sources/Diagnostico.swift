import SwiftUI
import OSLog

// ============================================================================
// DIAGNÓSTICO (Ajustes › Diagnóstico): para saber por qué algo no va.
//  · Nube: si contesta de verdad y si hay cambios esperando a subir.
//  · Esta instalación: el identificador con el que se instaló (Sideloadly le
//    añade un sufijo, y las claves de Google restringidas a la app lo
//    necesitan) y cuándo caduca la firma.
//  · Mapa de Google: si la clave guardada tiene buena pinta.
//  · Copia automática: cuándo se hizo la última.
//  · Los mensajes que dejan Google Maps y Firebase al fallar.
// ============================================================================

struct DiagnosticoView: View {
    @Environment(Almacen.self) var almacen
    @ObservedObject private var red = MonitorConexion.compartido

    @State private var registros: [String] = []
    @State private var buscando = false

    private static let identificadorEsperado = "com.pareja.nuestrasescapadas"

    private var identificador: String {
        Bundle.main.bundleIdentifier ?? "desconocido"
    }

    var body: some View {
        Form {
            seccionNube
            // Cambios que la nube no ha aceptado (FallosNube.swift).
            SeccionFallosNube()
            // Cierres y bloqueos de la app en este iPhone (RegistroCierres.swift).
            SeccionCierres()
            // Cuánto ocupáis de la nube gratis (EspacioNube.swift).
            SeccionEspacioNube()
            seccionInstalacion
            if !almacen.claveMapas.isEmpty {
                seccionMapa
            }
            seccionCopia
            seccionMensajes
        }
        .fondoPapel()
        .navigationTitle("Diagnóstico")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Nube

    private var seccionNube: some View {
        Section {
            fila("Estado", almacen.textoEstadoNube, mal: !almacen.nubeAlDia)
            fila("Internet", red.hayConexion ? "Hay conexión" : "Sin conexión", mal: !red.hayConexion)
            fila("Respuesta de la nube", textoRespuesta, mal: !almacen.nubeConfirmada)
            fila("Cambios sin subir", textoPendientes, mal: almacen.subidaAtascada)
            fila("Datos que no se pueden leer", textoIlegibles, mal: almacen.totalIlegibles > 0)
            if almacen.totalIlegibles > 0 {
                aviso("Hay cosas en la nube que este iPhone no sabe leer, así que no salen en la app. Suele pasar si el otro iPhone tiene una versión más nueva: instalad la misma en los dos. No se borra nada.")
            }
        } header: {
            Text("Nube")
        } footer: {
            Text("Si hay internet pero la nube no responde o los cambios no suben, lo más habitual es que Google rechace la app: mira «Identificador de esta app» aquí debajo. Mientras tanto, todo se guarda en este iPhone: no borres la app.")
        }
    }

    private var textoRespuesta: String {
        if almacen.nubeConfirmada { return "Al día" }
        if let desde = almacen.sinConfirmarDesde { return "Sin respuesta desde \(cuando(desde))" }
        return "Sin respuesta"
    }

    private var textoIlegibles: String {
        Almacen.textoIlegibles(almacen.documentosIlegibles)
    }

    private var textoPendientes: String {
        guard almacen.cambiosPendientes else { return "Ninguno" }
        if let desde = almacen.pendientesDesde { return "Esperando desde \(cuando(desde))" }
        return "Esperando a subir"
    }

    // MARK: Instalación

    private var seccionInstalacion: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Identificador de esta app")
                Text(identificador)
                    .font(.caption.monospaced())
                    .foregroundStyle(Tema.tintaSuave)
                    .textSelection(.enabled)
                if identificador != Self.identificadorEsperado {
                    aviso("Sideloadly lo ha instalado con un sufijo. Las claves de Google limitadas a «Apps para iOS» (la de Firebase y la del mapa) tienen que incluir este identificador exacto; si no, Google rechaza la app: la nube no responde y el mapa sale gris.")
                    BotonCopiar(etiqueta: "Copiar", valor: identificador)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Firma de la app")
                Text(textoFirma)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
        } header: {
            Text("Esta instalación")
        } footer: {
            Text("Con un Apple ID gratuito la app vale 7 días. Al reinstalarla con Sideloadly con el mismo Apple ID y sin borrarla antes, no se pierde nada.")
        }
    }

    private var textoFirma: String {
        guard let caduca = FirmaApp.caducidad else {
            return "No se puede saber (esta instalación no lleva archivo de firma)."
        }
        return "Caduca \(FirmaApp.textoCuando(caduca)) (\(FirmaApp.textoQueda(caduca)))."
    }

    // MARK: Mapa de Google

    private var claveMapa: String {
        almacen.claveMapas.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var resumenClave: String {
        guard claveMapa.count > 8 else { return claveMapa }
        return "\(claveMapa.prefix(4))…\(claveMapa.suffix(4))"
    }

    /// Una clave de Google solo tiene letras, números, «-» y «_».
    private var claveConCaracteresRaros: Bool {
        claveMapa.unicodeScalars.contains { s in
            !(s.isASCII && (CharacterSet.alphanumerics.contains(s) || s == "-" || s == "_"))
        }
    }

    private var estadoActivacionMapa: String {
        guard let enUso = MapasGoogle.claveEnUso else {
            return "Todavía no: abre el mapa de un día en el Plan y vuelve aquí."
        }
        return enUso == claveMapa
            ? "Sí, con esta clave."
            : "Con otra clave: cierra la app del todo y vuelve a abrirla."
    }

    private var seccionMapa: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Clave guardada")
                Text("\(resumenClave) · \(claveMapa.count) caracteres")
                    .font(.caption.monospaced())
                    .foregroundStyle(Tema.tintaSuave)
                if !claveMapa.hasPrefix("AIza") {
                    aviso("No empieza por «AIza»: no parece una clave de Google.")
                }
                if claveMapa.count != 39 {
                    aviso("Las claves de Google tienen 39 caracteres: puede que se haya copiado cortada o con algo de más.")
                }
                if claveConCaracteresRaros {
                    aviso("Tiene caracteres que no son de una clave (espacios, comillas, puntos…). Vuelve a copiarla.")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Google Maps activado en esta apertura")
                Text(estadoActivacionMapa)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
        } header: {
            Text("Mapa de Google")
        }
    }

    // MARK: Copia automática

    private var seccionCopia: some View {
        Section {
            if !CopiaAutomatica.activada {
                fila("Copia automática", "Desactivada", mal: true)
            } else if let ultima = CopiaAutomatica.ultima(codigo: almacen.codigoActual) {
                fila("Última copia automática", cuando(ultima), mal: Date().timeIntervalSince(ultima) > 8 * 24 * 3600)
            } else {
                fila("Última copia automática", "Todavía ninguna", mal: false)
            }
        } header: {
            Text("Copia de seguridad")
        }
    }

    // MARK: Mensajes

    private var seccionMensajes: some View {
        Section {
            Button {
                leerRegistros()
            } label: {
                HStack {
                    Label("Ver mensajes de Google y Firebase", systemImage: "text.magnifyingglass")
                    Spacer()
                    if buscando { ProgressView() }
                }
            }
            .disabled(buscando)

            ForEach(Array(registros.enumerated()), id: \.offset) { _, linea in
                Text(linea)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
            }
        } header: {
            Text("Mensajes")
        } footer: {
            Text("Solo los de esta vez que has abierto la app. Si el mapa sale gris o no sincroniza: abre el mapa del Plan, vuelve aquí y pulsa el botón. Google y Firebase dicen ahí por qué fallan.")
        }
    }

    /// Lee los mensajes de la última hora que han dejado Google Maps y Firebase en esta app.
    private func leerRegistros() {
        buscando = true
        Task {
            let lineas = await Task.detached(priority: .userInitiated) { () -> [String] in
                guard let almacenRegistros = try? OSLogStore(scope: .currentProcessIdentifier) else {
                    return ["No se pudieron leer los mensajes."]
                }
                let desde = almacenRegistros.position(date: Date().addingTimeInterval(-3600))
                guard let entradas = try? almacenRegistros.getEntries(at: desde) else {
                    return ["No se pudieron leer los mensajes."]
                }
                var lista: [String] = []
                for case let entrada as OSLogEntryLog in entradas {
                    let mensaje = entrada.composedMessage
                    let bajo = mensaje.lowercased()
                    // Mensajes internos de iOS que no dicen nada útil.
                    if bajo.contains("com.apple.gms") { continue }
                    if entrada.subsystem.lowercased().contains("google")
                        || bajo.contains("google")
                        || bajo.contains("firebase")
                        || bajo.contains("firestore")
                        || bajo.contains("gms")
                        || bajo.contains("api key")
                        || bajo.contains("apikey")
                        || bajo.contains("clientparameters") {
                        lista.append(mensaje)
                    }
                }
                return Array(lista.suffix(20))
            }.value
            registros = lineas.isEmpty
                ? ["Ni Google Maps ni Firebase han dejado mensajes en la última hora."]
                : lineas
            buscando = false
        }
    }

    // MARK: Piezas

    private func fila(_ titulo: String, _ valor: String, mal: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titulo)
            Spacer(minLength: 12)
            Text(valor)
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(mal ? Tema.ambar : Tema.tintaSuave)
        }
    }

    private func aviso(_ texto: String) -> some View {
        Text("⚠️ " + texto)
            .font(.caption)
            .foregroundStyle(Tema.ambar)
    }

    /// "las 14:05" si es de hoy; si no, "el 3 dic, 14:05".
    private func cuando(_ fecha: Date) -> String {
        let hora = fecha.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(fecha) {
            return Calendar.current.component(.hour, from: fecha) == 1 ? "la \(hora)" : "las \(hora)"
        }
        return "el \(fecha.formatted(date: .abbreviated, time: .shortened))"
    }
}
