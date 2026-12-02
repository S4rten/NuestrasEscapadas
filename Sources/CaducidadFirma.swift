import SwiftUI

// ============================================================================
// CADUCIDAD DE LA APP: instalada con Sideloadly y un Apple ID gratuito, la app
// solo vale 7 días; después no abre hasta reinstalarla (no se pierde nada si se
// reinstala encima, con el mismo Apple ID). La fecha exacta se lee del propio
// archivo de firma que va dentro de la app (embedded.mobileprovision) para
// avisar antes, sobre todo si va a caducar en mitad de un viaje.
// ============================================================================

enum FirmaApp {
    /// Cuándo caduca la firma de esta instalación (nil si no se puede leer).
    static let caducidad: Date? = leerCaducidad()

    private static func leerCaducidad() -> Date? {
        // El archivo va firmado, pero por dentro lleva un plist en texto normal.
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let datos = try? Data(contentsOf: url),
              let inicio = datos.range(of: Data("<?xml".utf8)),
              let fin = datos.range(of: Data("</plist>".utf8), in: inicio.lowerBound..<datos.endIndex)
        else { return nil }
        let plist = datos.subdata(in: inicio.lowerBound..<fin.upperBound)
        guard let diccionario = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil) as? [String: Any]
        else { return nil }
        return diccionario["ExpirationDate"] as? Date
    }

    /// "hoy a las 14:05", "mañana a las 14:05" o "el jueves, 3 de diciembre a las 14:05".
    static func textoCuando(_ fecha: Date) -> String {
        let calendario = Calendar.current
        let hora = fecha.formatted(date: .omitted, time: .shortened)
        let aLas = calendario.component(.hour, from: fecha) == 1 ? "a la \(hora)" : "a las \(hora)"
        if calendario.isDateInToday(fecha) { return "hoy \(aLas)" }
        if calendario.isDateInTomorrow(fecha) { return "mañana \(aLas)" }
        return "el \(fecha.formatted(.dateTime.weekday(.wide).day().month(.wide))) \(aLas)"
    }

    /// "quedan 3 días", "quedan 20 h"…
    static func textoQueda(_ fecha: Date) -> String {
        let segundos = fecha.timeIntervalSinceNow
        if segundos <= 0 { return "ya ha caducado" }
        let horas = Int(segundos / 3600)
        if horas < 1 { return "queda menos de 1 h" }
        if horas < 48 { return "quedan \(horas) h" }
        return "quedan \(horas / 24) días"
    }
}

extension Almacen {
    /// Viaje (en curso o por empezar) durante el que caduca la app, si lo hay.
    func viajeQueCorta(caducidad: Date) -> Escapada? {
        escapadas
            .filter { !$0.yaVivida }
            .filter { caducidad >= $0.fechaInicio.inicioDelDia && caducidad < $0.fechaFin.inicioDelDia.sumando(dias: 1) }
            .min { $0.fechaInicio < $1.fechaInicio }
    }
}

/// Aviso en Próximas: la app caduca pronto o en mitad de un viaje.
struct AvisoCaducidadApp: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    var body: some View {
        if let caduca = FirmaApp.caducidad, caduca > Date() {
            let horas = caduca.timeIntervalSinceNow / 3600
            let cuando = FirmaApp.textoCuando(caduca)
            if let viaje = almacen.viajeQueCorta(caducidad: caduca) {
                // Nunca destapa una sorpresa: sin título ni destino.
                let nombre = viaje.sorpresaOculta(para: sesion.miId) ? "vuestro plan sorpresa 🎁" : "\(viaje.icono) \(viaje.titulo)"
                if viaje.haEmpezado {
                    tarjeta(
                        titulo: "La app caduca \(cuando)",
                        texto: "Caducará durante \(nombre). Si tenéis el ordenador a mano, reinstaladla antes con Sideloadly, encima de la que tenéis (sin borrarla). Si caduca, no se pierde nada: vuelve a abrir al reinstalarla.",
                        urgente: horas < 24
                    )
                } else {
                    tarjeta(
                        titulo: "La app caducará en mitad del viaje",
                        texto: "Caduca \(cuando), durante \(nombre). Reinstaladla con Sideloadly justo antes de salir, encima de la que tenéis (sin borrarla): así os durará 7 días.",
                        urgente: horas < 24
                    )
                }
            } else if horas < 48 {
                tarjeta(
                    titulo: "La app caduca \(cuando)",
                    texto: "Reinstaladla antes con Sideloadly, encima de la que tenéis (sin borrarla). Si caduca, no se pierde nada, pero no abrirá hasta reinstalarla.",
                    urgente: horas < 24
                )
            }
        }
    }

    private func tarjeta(titulo: String, texto: String, urgente: Bool) -> some View {
        let color: Color = urgente ? .red : Tema.ambar
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hourglass")
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                    .font(.caption.bold())
                Text(texto)
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
