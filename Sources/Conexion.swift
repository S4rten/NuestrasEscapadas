import SwiftUI
import Network

// ============================================================================
// SIN CONEXIÓN: Firestore guarda una copia de todo en el iPhone, así que la app
// funciona en el avión. Aquí se vigila la red para avisar con claridad de que
// los cambios se guardan en el iPhone y se sincronizan solos al volver.
// ============================================================================

@MainActor
final class MonitorConexion: ObservableObject {
    static let compartido = MonitorConexion()

    @Published private(set) var hayConexion = true

    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] ruta in
            let conectado = ruta.status == .satisfied
            Task { @MainActor in
                // Solo si cambia: la red avisa a menudo aunque siga igual (y cada aviso redibuja).
                guard let self = self, self.hayConexion != conectado else { return }
                self.hayConexion = conectado
            }
        }
        monitor.start(queue: DispatchQueue(label: "nuestrasescapadas.monitor-conexion"))
    }
}

struct BannerSinConexion: View {
    @Environment(Almacen.self) var almacen
    @ObservedObject private var red = MonitorConexion.compartido

    var body: some View {
        if !red.hayConexion {
            aviso(
                icono: "wifi.slash",
                titulo: "Sin conexión",
                texto: "Podéis seguir usando la app con normalidad: los cambios se guardan en este iPhone y se sincronizan solos al volver la conexión.",
                color: Tema.ambar
            )
        } else if almacen.nubeConProblemas {
            // Hay internet, pero la nube no contesta o no acepta los cambios (Almacen.comprobarNube).
            aviso(
                icono: "exclamationmark.icloud",
                titulo: almacen.subidaAtascada ? "Los cambios no llegan a la nube" : "La nube no responde",
                texto: "Hay internet, pero la nube no contesta. Puede que este wifi no tenga internet de verdad o que Google esté rechazando la app: mira Ajustes › Diagnóstico. Lo que hagáis se guarda en este iPhone; no borres la app.",
                color: .red
            )
        } else if almacen.subidaRetrasada {
            aviso(
                icono: "arrow.triangle.2.circlepath",
                titulo: "Sincronizando…",
                texto: "Subiendo a la nube los cambios hechos sin conexión.",
                color: Tema.marino
            )
        }
    }

    private func aviso(icono: String, titulo: String, texto: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icono)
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
