import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFirestore

// ============================================================================
// TUS ESPACIOS EN TODOS TUS DISPOSITIVOS (iPhone y web)
// Sin cuentas, igual que los espacios: un CÓDIGO PERSONAL (solo tuyo) guarda en
// `personas/{código}` la lista de tus espacios y tus dispositivos:
//   espacios.<código del espacio> = {miId, miNombre, titulo, emoji, tipo, fuera, cambiadoEn}
//   dispositivos.<uid>            = {nombre, plataforma ("ios" | "web"), visto}
// · Lo que añades o quitas en un dispositivo se apunta ahí (`fuera` = has salido)
//   y los demás lo recogen: el espacio aparece (como la misma persona, mismo miId)
//   o se va.
// · Al abrir un espacio, el dispositivo que ya está dentro da acceso a tus otros
//   dispositivos (accesos/{uid} con tu mismo miId): así entran aunque esté cerrado.
// La web hace lo mismo con los mismos nombres de campos.
// ============================================================================

/// Un espacio tal como va en tu lista personal de la nube.
struct EspacioPersonal: Equatable {
    var codigo: String
    var miId: String
    var miNombre: String
    var titulo: String = ""
    var emoji: String = ""
    var tipo: TipoEspacio = .pareja
    var fuera: Bool = false
    var cambiadoEn: Date = Date()

    var guardado: EspacioGuardado {
        EspacioGuardado(codigo: codigo, miId: miId, miNombre: miNombre, titulo: titulo, emoji: emoji, tipo: tipo)
    }

    var datos: [String: Any] {
        ["miId": miId, "miNombre": miNombre, "titulo": titulo, "emoji": emoji,
         "tipo": tipo.rawValue, "fuera": fuera, "cambiadoEn": cambiadoEn]
    }

    init(codigo: String, miId: String, miNombre: String, titulo: String = "", emoji: String = "",
         tipo: TipoEspacio = .pareja, fuera: Bool = false, cambiadoEn: Date = Date()) {
        self.codigo = codigo
        self.miId = miId
        self.miNombre = miNombre
        self.titulo = titulo
        self.emoji = emoji
        self.tipo = tipo
        self.fuera = fuera
        self.cambiadoEn = cambiadoEn
    }

    init(_ e: EspacioGuardado, fuera: Bool = false) {
        self.init(codigo: e.codigo, miId: e.miId, miNombre: e.miNombre, titulo: e.titulo, emoji: e.emoji,
                  tipo: e.tipo, fuera: fuera)
    }
}

/// Uno de tus dispositivos vinculados.
struct DispositivoPersonal: Identifiable, Equatable {
    let id: String              // UID anónimo de Firebase
    var nombre: String
    var plataforma: String      // "ios" o "web"
}

@MainActor
final class SincroEspacios: ObservableObject {
    static let compartido = SincroEspacios()

    private enum Clave {
        static let codigo = "escapadas_codigo_personal_v1"
        static let conocidos = "escapadas_espacios_sincronizados_v1"
    }

    /// Tu código personal ("" = este dispositivo no está vinculado).
    @Published private(set) var codigoPersonal: String
    @Published private(set) var dispositivos: [DispositivoPersonal] = []
    @Published private(set) var error: String? = nil
    @Published private(set) var trabajando = false
    /// UID de este dispositivo (cuando ya se sabe).
    @Published private(set) var miUid = ""

    /// Códigos de espacio que este dispositivo tenía la última vez que se sincronizó.
    private var conocidos: Set<String>
    private var escucha: ListenerRegistration? = nil
    private weak var sesion: Sesion?

    var vinculado: Bool { !codigoPersonal.isEmpty }

    /// Tus otros dispositivos (sin este).
    var otrosDispositivos: [DispositivoPersonal] { dispositivos.filter { $0.id != miUid } }

    private init() {
        let d = UserDefaults.standard
        codigoPersonal = d.string(forKey: Clave.codigo) ?? ""
        conocidos = Set(d.stringArray(forKey: Clave.conocidos) ?? [])
    }

    // MARK: Lógica (sin red, con pruebas en PruebasSincroEspacios)

    /// Código personal: "YO-" y 16 caracteres (más largo que el de un espacio).
    nonisolated static func generarCodigoPersonal() -> String {
        let alfabeto = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let grupos = (0..<4).map { _ in String((0..<4).map { _ in alfabeto.randomElement() ?? "X" }) }
        return "YO-" + grupos.joined(separator: "-")
    }

    nonisolated static func codigoPersonalValido(_ c: String) -> Bool {
        c.hasPrefix("YO-") && c.count >= 20
    }

    /// Lo que hay que publicar por cambios hechos aquí: lo nuevo (dentro) y lo quitado (fuera).
    nonisolated static func cambiosLocales(locales: [EspacioGuardado], conocidos: Set<String>) -> [EspacioPersonal] {
        let ahora = Set(locales.map(\.codigo))
        var lista = locales.filter { !conocidos.contains($0.codigo) }.map { EspacioPersonal($0) }
        for c in conocidos.subtracting(ahora).sorted() {
            lista.append(EspacioPersonal(codigo: c, miId: "", miNombre: "", fuera: true))
        }
        return lista
    }

    /// Lo que hay que hacer aquí por lo que dice la nube: qué añadir y qué quitar.
    nonisolated static func cambiosRemotos(remotos: [String: EspacioPersonal],
                                           locales: [EspacioGuardado]) -> (anadir: [EspacioPersonal], quitar: [String]) {
        let aqui = Set(locales.map(\.codigo))
        let anadir = remotos.values
            .filter { !$0.fuera && !aqui.contains($0.codigo) && Sesion.codigoValido($0.codigo) }
            .sorted { $0.cambiadoEn < $1.cambiadoEn }
        let quitar = remotos.values.filter { $0.fuera && aqui.contains($0.codigo) }.map(\.codigo).sorted()
        return (anadir, quitar)
    }

    /// Lee el mapa `espacios` del documento personal.
    nonisolated static func leerEspacios(_ mapa: [String: Any]) -> [String: EspacioPersonal] {
        var r: [String: EspacioPersonal] = [:]
        for (codigo, valor) in mapa {
            guard let d = valor as? [String: Any] else { continue }
            let fecha = (d["cambiadoEn"] as? Timestamp)?.dateValue() ?? (d["cambiadoEn"] as? Date) ?? .distantPast
            r[codigo] = EspacioPersonal(
                codigo: codigo,
                miId: d["miId"] as? String ?? "",
                miNombre: d["miNombre"] as? String ?? "",
                titulo: d["titulo"] as? String ?? "",
                emoji: d["emoji"] as? String ?? "",
                tipo: TipoEspacio(rawValue: d["tipo"] as? String ?? "") ?? .pareja,
                fuera: d["fuera"] as? Bool ?? false,
                cambiadoEn: fecha)
        }
        return r
    }

    // MARK: Arranque y escucha

    /// Al abrir la app: si este dispositivo está vinculado, escucha tu lista personal.
    func arrancar(sesion: Sesion) {
        self.sesion = sesion
        guard vinculado, escucha == nil else { return }
        Task { await escuchar() }
    }

    private func documento() -> DocumentReference {
        Firestore.firestore().collection("personas").document(codigoPersonal)
    }

    private func asegurarUid() async throws -> String {
        if let u = Auth.auth().currentUser { miUid = u.uid; return u.uid }
        let r = try await Auth.auth().signInAnonymously()
        miUid = r.user.uid
        return r.user.uid
    }

    private func escuchar() async {
        guard vinculado, escucha == nil else { return }
        do {
            let uid = try await asegurarUid()
            // Este dispositivo, en la lista de tus dispositivos.
            let nombre = "iPhone" + ((sesion?.miNombre.recortado.isEmpty ?? true) ? "" : " de \(sesion?.miNombre ?? "")")
            let esteDispositivo: [String: Any] = ["nombre": nombre, "plataforma": "ios", "visto": Date()]
            let campos: [String: Any] = ["dispositivos": [uid: esteDispositivo]]
            try await documento().setData(campos, merge: true)
        } catch {
            self.error = "No se pudo conectar con tu lista de espacios: \(error.localizedDescription)"
            return
        }
        escucha = documento().addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.error = "Tu lista de espacios no se pudo leer: \(error.localizedDescription)"
                    return
                }
                self.error = nil
                let datos = snapshot?.data() ?? [:]
                self.aplicarNube(SincroEspacios.leerEspacios(datos["espacios"] as? [String: Any] ?? [:]))
                var lista: [DispositivoPersonal] = []
                for (uid, valor) in datos["dispositivos"] as? [String: Any] ?? [:] {
                    let d = valor as? [String: Any] ?? [:]
                    lista.append(DispositivoPersonal(id: uid, nombre: d["nombre"] as? String ?? "Dispositivo",
                                                     plataforma: d["plataforma"] as? String ?? ""))
                }
                lista.sort { $0.nombre < $1.nombre }
                if lista != self.dispositivos { self.dispositivos = lista }
            }
        }
    }

    /// Lo que llega de tus otros dispositivos: se añade o se quita aquí.
    private func aplicarNube(_ remotos: [String: EspacioPersonal]) {
        guard let sesion else { return }
        let (anadir, quitar) = SincroEspacios.cambiosRemotos(remotos: remotos, locales: sesion.espacios)
        guard !anadir.isEmpty || !quitar.isEmpty else { return }
        // Primero lo que quedará, para que el cambio no se vuelva a publicar como propio.
        var quedan = Set(sesion.espacios.map(\.codigo))
        quedan.formUnion(anadir.map(\.codigo))
        quedan.subtract(quitar)
        guardarConocidos(quedan)
        for e in anadir { sesion.anadirDeOtroDispositivo(e.guardado) }
        for c in quitar {
            Task { await Avisos.compartido.quitarAvisos(deEspacio: c) }
            sesion.quitarDeOtroDispositivo(c)
        }
    }

    /// Cambios en los espacios de este dispositivo (entrar, crear, salir…): a la nube.
    func cambiosEnEsteDispositivo() {
        guard vinculado, let sesion else { return }
        let cambios = SincroEspacios.cambiosLocales(locales: sesion.espacios, conocidos: conocidos)
        guardarConocidos(Set(sesion.espacios.map(\.codigo)))
        guard !cambios.isEmpty else { return }
        publicar(cambios)
    }

    private func publicar(_ lista: [EspacioPersonal]) {
        guard vinculado, !lista.isEmpty else { return }
        var mapa: [String: Any] = [:]
        for e in lista {
            // Al salir solo se marca `fuera` (los demás datos se quedan como estaban).
            if e.fuera {
                let salida: [String: Any] = ["fuera": true, "cambiadoEn": e.cambiadoEn]
                mapa[e.codigo] = salida
            } else {
                mapa[e.codigo] = e.datos
            }
        }
        documento().setData(["espacios": mapa], merge: true) { [weak self] error in
            if let error {
                Task { @MainActor in self?.error = "No se pudo apuntar el cambio en tu lista: \(error.localizedDescription)" }
            }
        }
    }

    private func guardarConocidos(_ c: Set<String>) {
        conocidos = c
        UserDefaults.standard.set(Array(c).sorted(), forKey: Clave.conocidos)
    }

    // MARK: Vincular y desvincular

    /// Crea tu código personal con los espacios de este dispositivo.
    func crearCodigo() async {
        await vincular(con: SincroEspacios.generarCodigoPersonal())
    }

    /// Usa el código personal que ya tienes en otro dispositivo (la web u otro iPhone).
    func unirse(_ texto: String) async {
        let c = Sesion.normalizar(texto)
        guard SincroEspacios.codigoPersonalValido(c) else {
            error = "Ese no es un código personal: empieza por «YO-» (lo ves en Ajustes › Tus dispositivos)."
            return
        }
        await vincular(con: c)
    }

    private func vincular(con c: String) async {
        trabajando = true
        defer { trabajando = false }
        error = nil
        escucha?.remove()
        escucha = nil
        codigoPersonal = c
        UserDefaults.standard.set(c, forKey: Clave.codigo)
        // Al vincular, todos los espacios de aquí van a tu lista (y los de allí llegan aquí).
        if let sesion {
            publicar(sesion.espacios.map { EspacioPersonal($0) })
            guardarConocidos(Set(sesion.espacios.map(\.codigo)))
        }
        await escuchar()
    }

    /// Este dispositivo deja de sincronizar (sus espacios se quedan como están).
    func desvincular() {
        escucha?.remove()
        escucha = nil
        if vinculado, !miUid.isEmpty {
            documento().updateData([FieldPath(["dispositivos", miUid]): FieldValue.delete()]) { _ in }
        }
        codigoPersonal = ""
        dispositivos = []
        error = nil
        UserDefaults.standard.removeObject(forKey: Clave.codigo)
        guardarConocidos([])
    }
}

// MARK: Acceso de tus otros dispositivos al espacio abierto

extension Almacen {
    /// Da acceso al espacio abierto a tus otros dispositivos, como tú (mismo miId), si aún
    /// no lo tienen. Así entran aunque el espacio esté cerrado. Solo con los accesos ya
    /// leídos de la nube (para no repetir ni pisar nada).
    /// En una empresa solo lo hace un gestor (o el admin), como en las reglas: los demás
    /// dispositivos de un viajero piden permiso para entrar, como siempre.
    func darAccesoA(_ dispositivos: [DispositivoPersonal]) {
        let codigo = codigoActual
        guard !codigo.isEmpty, nubeConfirmada, !miIdActual.isEmpty, !espacioBorrado, soyGestor else { return }
        let base = Firestore.firestore().collection("parejas").document(codigo).collection(Coleccion.accesos.rawValue)
        for d in dispositivos where d.id != miUid && !accesos.contains(where: { $0.id == d.id }) {
            base.document(d.id).setData(["id": d.id, "miId": miIdActual, "nombre": d.nombre, "creadoEn": Date()]) { _ in }
        }
    }
}

// MARK: Ajustes › Tus dispositivos

struct SeccionDispositivos: View {
    @ObservedObject private var sincro = SincroEspacios.compartido
    @State private var codigoEscrito = ""
    @State private var confirmandoDesvincular = false
    @State private var copiado = false

    var body: some View {
        Section {
            if sincro.vinculado {
                HStack {
                    Text(sincro.codigoPersonal)
                        .font(.body.monospaced().bold())
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = sincro.codigoPersonal
                        copiado = true
                    } label: {
                        Image(systemName: copiado ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                }
                ForEach(sincro.dispositivos) { d in
                    HStack {
                        Image(systemName: d.plataforma == "web" ? "globe" : "iphone")
                            .foregroundStyle(Tema.tintaSuave)
                        Text(d.nombre)
                        Spacer()
                        if d.id == sincro.miUid {
                            Chip(texto: "Este")
                        }
                    }
                }
                Button(role: .destructive) {
                    confirmandoDesvincular = true
                } label: {
                    Label("Desvincular este iPhone", systemImage: "link.badge.plus")
                }
            } else {
                Button {
                    Task { await sincro.crearCodigo() }
                } label: {
                    Label("Crear mi código personal", systemImage: "person.badge.key")
                }
                .disabled(sincro.trabajando)
                HStack {
                    TextField("Ya tengo uno (YO-…)", text: $codigoEscrito)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    Button("Vincular") {
                        Task { await sincro.unirse(codigoEscrito) }
                    }
                    .disabled(codigoEscrito.recortado.isEmpty || sincro.trabajando)
                }
            }
            if sincro.trabajando {
                ProgressView()
            }
            if let error = sincro.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Tema.ambar)
            }
        } header: {
            Text("Tus dispositivos")
        } footer: {
            Text(sincro.vinculado
                 ? "Los espacios que añades o de los que sales en un dispositivo (este iPhone, la web…) aparecen o se van en los demás, y en cada uno eres la misma persona. El código es solo tuyo: no lo compartas, quien lo tenga ve todos tus espacios."
                 : "Para tener tus espacios en la web y en otro iPhone: crea tu código personal aquí y escríbelo allí (o al revés, si ya lo creaste en la web). Es solo tuyo, no es el código del espacio.")
        }
        .confirmationDialog("¿Desvincular este iPhone?", isPresented: $confirmandoDesvincular, titleVisibility: .visible) {
            Button("Desvincular", role: .destructive) { sincro.desvincular() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Los espacios de este iPhone se quedan, pero dejará de recibir los que añadas en tus otros dispositivos.")
        }
    }
}

/// Bienvenida: traer tus espacios de otro dispositivo con tu código personal.
struct SeccionTraerEspacios: View {
    @ObservedObject private var sincro = SincroEspacios.compartido
    @State private var codigoEscrito = ""

    var body: some View {
        Section {
            HStack {
                TextField("Tu código personal (YO-…)", text: $codigoEscrito)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                Button("Traer") {
                    Task { await sincro.unirse(codigoEscrito) }
                }
                .disabled(codigoEscrito.recortado.isEmpty || sincro.trabajando)
            }
            .listRowBackground(Tema.tarjeta)
            if sincro.vinculado && !sincro.trabajando && sincro.error == nil {
                Text("Vinculado: tus espacios aparecerán en un momento.")
                    .font(.caption)
                    .foregroundStyle(Tema.salvia)
            }
            if let error = sincro.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Tema.ambar)
            }
        } header: {
            Text("¿Ya usas Escapadas en otro dispositivo?")
        } footer: {
            Text("Escribe tu código personal (en la web o en el otro iPhone: Ajustes › Tus dispositivos) y aparecerán aquí todos tus espacios, siendo la misma persona.")
        }
    }
}
