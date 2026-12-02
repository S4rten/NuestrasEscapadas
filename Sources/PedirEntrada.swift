import SwiftUI

// ============================================================================
// PEDIR PERMISO PARA ENTRAR: con el espacio cerrado a iPhones nuevos, un iPhone
// que no está dentro (por ejemplo, tras reinstalar la app con otro método) ya no
// se queda fuera. Pide permiso con un número de 4 cifras, y en los iPhones de
// dentro sale «Un iPhone quiere entrar» con ese mismo número. Al dejarle entrar,
// el iPhone nuevo entra solo. Sin tocar la consola de Firebase.
// La parte de la nube está en Almacen.swift (MARK: Pedir permiso para entrar) y
// las reglas, en firestore.rules (match /solicitudes/{uid}).
// ============================================================================

/// Petición de un iPhone para entrar: parejas/{codigo}/solicitudes/{UID de ese iPhone}.
struct SolicitudEntrada: Identifiable, Codable, Equatable {
    var id: String = ""                     // UID anónimo de Firebase del iPhone que pide entrar
    var miId: String = ""                   // ID de la persona dentro de la app
    var nombre: String = ""
    var numero: String = ""                 // 4 cifras que salen en los dos iPhones
    var creadaEn: Date = Date()
    var estado: String = "pendiente"        // "pendiente" o "rechazada"

    enum CodingKeys: String, CodingKey {
        case id, miId, nombre, numero, creadaEn, estado
    }
}

extension SolicitudEntrada {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.valor(.id, "")
        miId = c.valor(.miId, "")
        nombre = c.valor(.nombre, "")
        numero = c.valor(.numero, "")
        creadaEn = c.valor(.creadaEn, Date())
        estado = c.valor(.estado, "pendiente")
    }
}

/// Cómo va la petición de ESTE iPhone.
enum EstadoPeticion: Equatable {
    case ninguna
    case enviando
    case esperando(numero: String)
    case rechazada
    case admitida
    case error(String)
}

// ============================================================================
// EL iPHONE QUE NO PUEDE ENTRAR (Próximas y Bienvenida)
// ============================================================================

struct TarjetaPedirEntrada: View {
    @Environment(Almacen.self) var almacen
    let codigo: String
    let miId: String
    let nombre: String
    /// true: al dejarle entrar, la app se conecta sola (Próximas).
    /// false: lo hace la pantalla que la usa (Bienvenida, que pregunta «¿Quién eres?»).
    var reconectar: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(Tema.ambar)
                Text("Espacio cerrado a iPhones nuevos")
                    .font(.titular(.headline))
                    .foregroundStyle(Tema.tinta)
            }

            switch almacen.peticion {
            case .ninguna:
                Text("Para la nube, este iPhone es nuevo (pasa al reinstalar la app de otra forma). Pide permiso y tu pareja te deja entrar desde su iPhone, sin abrir el espacio.")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
                botonPedir("Pedir permiso para entrar")
            case .enviando:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Enviando la petición…")
                        .font(.caption)
                }
            case .esperando(let numero):
                Text("Esperando a que tu pareja te deje entrar…")
                    .font(.caption)
                Text(numero)
                    .font(.system(size: 40, weight: .bold, design: .monospaced))
                    .frame(maxWidth: .infinity)
                Text("En su iPhone saldrá «Un iPhone quiere entrar» con este mismo número (tiene que abrir la app). Comprobad que coincide.")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
                Button("Cancelar la petición", role: .destructive) {
                    almacen.cancelarPeticion(codigo: codigo)
                }
                .font(.caption)
                .buttonStyle(.borderless)
            case .rechazada:
                Text("Tu pareja no te ha dejado entrar.")
                    .font(.caption.bold())
                    .foregroundStyle(.red)
                botonPedir("Pedir otra vez")
            case .admitida:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("¡Ya te han dejado entrar! Cargando vuestros viajes…")
                        .font(.caption)
                }
            case .error(let mensaje):
                Text(mensaje)
                    .font(.caption)
                    .foregroundStyle(.red)
                botonPedir("Intentarlo otra vez")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tema.ambar.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func botonPedir(_ titulo: String) -> some View {
        Button {
            Task { await almacen.pedirEntrada(codigo: codigo, miId: miId, nombre: nombre, reconectar: reconectar) }
        } label: {
            Label(titulo, systemImage: "hand.raised.fill")
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        // Coral, como los demás botones principales (con ámbar el texto blanco apenas se leería).
        .tint(Tema.coral)
    }
}

// ============================================================================
// LOS iPHONES DE DENTRO: «Un iPhone quiere entrar»
// ============================================================================

/// Tarjeta en Próximas (solo si hay alguna petición esperando).
struct TarjetaSolicitudesEntrada: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        let pendientes = almacen.solicitudesPendientes
        if !pendientes.isEmpty {
            VStack(spacing: 12) {
                ForEach(pendientes) { s in
                    TarjetaSolicitud(solicitud: s)
                }
            }
        }
    }
}

/// Una petición en Próximas (cada una con su propia confirmación).
private struct TarjetaSolicitud: View {
    @Environment(Almacen.self) var almacen
    let solicitud: SolicitudEntrada
    @State private var confirmando = false

    var body: some View {
        let s = solicitud
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("📱")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Un iPhone quiere entrar")
                        .font(.titular(.headline))
                        .foregroundStyle(Tema.tinta)
                    Text("«\(s.nombre.isEmpty ? "Sin nombre" : s.nombre)» · \(s.creadaEn.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                Spacer(minLength: 0)
                Text(s.numero)
                    .font(.title3.bold().monospaced())
            }
            Text("Déjale entrar solo si en su iPhone sale el número \(s.numero). Si no sabéis quién es, rechazadlo.")
                .font(.caption)
                .foregroundStyle(Tema.tintaSuave)
            HStack(spacing: 10) {
                Button {
                    confirmando = true
                } label: {
                    Label("Dejar entrar", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(Tema.salvia)
                Button(role: .destructive) {
                    almacen.rechazarSolicitud(s)
                } label: {
                    Text("Rechazar")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tema.salvia.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .modifier(ConfirmarSolicitud(solicitud: s, confirmando: $confirmando))
    }
}

/// Filas en Ajustes › Seguridad (dentro de su sección).
struct FilasSolicitudesEntrada: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        ForEach(almacen.solicitudesPendientes) { s in
            FilaSolicitud(solicitud: s)
        }
    }
}

/// Una petición en Ajustes › Seguridad (con su propia confirmación).
private struct FilaSolicitud: View {
    @Environment(Almacen.self) var almacen
    let solicitud: SolicitudEntrada
    @State private var confirmando = false

    var body: some View {
        let s = solicitud
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "iphone")
                    .foregroundStyle(Tema.salvia)
                Text("«\(s.nombre.isEmpty ? "Sin nombre" : s.nombre)» quiere entrar")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Text(s.numero)
                    .font(.subheadline.bold().monospaced())
            }
            Text("Pedido \(s.creadaEn.formatted(.relative(presentation: .named))). Comprueba que en su iPhone sale el mismo número.")
                .font(.caption)
                .foregroundStyle(Tema.tintaSuave)
            HStack(spacing: 18) {
                Button("Dejar entrar") { confirmando = true }
                    .font(.caption.bold())
                    .foregroundStyle(Tema.salvia)
                    .buttonStyle(.borderless)
                Button("Rechazar", role: .destructive) { almacen.rechazarSolicitud(s) }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
        .modifier(ConfirmarSolicitud(solicitud: s, confirmando: $confirmando))
    }
}

/// «¿Dejar entrar a este iPhone?» con el número de la petición.
private struct ConfirmarSolicitud: ViewModifier {
    @Environment(Almacen.self) var almacen
    let solicitud: SolicitudEntrada
    @Binding var confirmando: Bool

    func body(content: Content) -> some View {
        content
            .confirmationDialog("¿Dejar entrar a este iPhone?", isPresented: $confirmando, titleVisibility: .visible) {
                Button("Sí, en su iPhone sale el \(solicitud.numero)") {
                    almacen.aceptarSolicitud(solicitud)
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Podrá ver y cambiar todos vuestros viajes, como tú. Más tarde puedes quitarle el acceso en Ajustes › Seguridad.")
            }
    }
}
