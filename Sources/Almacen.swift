import Foundation
import Observation
import FirebaseAuth
import FirebaseFirestore

// ============================================================================
// ALMACÉN: sincronización en tiempo real con Firestore.
// Cada vuelo, gasto, tarea, etc. es su PROPIO documento, así que si los dos
// editáis a la vez nadie pisa el trabajo del otro.
//
// Rendimiento:
//  · @Observable: cada pantalla se redibuja solo cuando cambia lo que usa
//    (por ejemplo, un gasto nuevo ya no redibuja el mapa del Plan ni las fotos).
//  · Cuando un cambio solo confirma que algo ya llegó a la nube (sin datos
//    nuevos), no se vuelve a leer ni a redibujar nada.
//  · Al cambiar un documento solo se vuelve a leer ese documento; los demás
//    se reutilizan tal cual.
//  · `vuelosDe`, `gastosDe`… agrupan cada colección por escapada una sola vez
//    por cada cambio de la nube (no en cada redibujado).
//  · Las fotos de los retos en memoria tienen tope (`topeFotosEnMemoria`).
// ============================================================================

enum EstadoNube: Equatable {
    case desconectado
    case conectando
    case enVivo
    case error(String)

    var texto: String {
        switch self {
        case .desconectado: return "Sin conectar"
        case .conectando: return "Conectando…"
        case .enVivo: return "Sincronizado"
        case .error(let mensaje): return mensaje
        }
    }

    var estaBien: Bool { self == .enVivo }
}

@MainActor
@Observable
final class Almacen {
    private(set) var escapadas: [Escapada] = []
    private(set) var vuelos: [Vuelo] = []
    private(set) var trenes: [TrenViaje] = []
    private(set) var alojamientos: [Alojamiento] = []
    private(set) var gastos: [Gasto] = []
    private(set) var checklist: [ItemChecklist] = []
    private(set) var actividades: [Actividad] = []
    private(set) var ideas: [Idea] = []
    private(set) var retos: [Reto] = []
    private(set) var pagos: [PagoPareja] = []
    private(set) var fechasEspeciales: [FechaEspecial] = []
    private(set) var deseos: [Deseo] = []
    private(set) var accesos: [Acceso] = []
    private(set) var novedades: [Novedad] = []
    private(set) var billetes: [Billete] = []
    private(set) var opciones: [Opcion] = []
    private(set) var huchas: [Hucha] = []
    private(set) var aportaciones: [Aportacion] = []
    private(set) var entradas: [Entrada] = []
    private(set) var regalos: [Regalo] = []
    /// Coches de alquiler (Reservas, CocheAlquiler.swift).
    private(set) var coches: [CocheAlquiler] = []
    /// Planes de un día (teatro, cine…), sin escapada (PlanesSueltos.swift).
    private(set) var planes: [PlanSuelto] = []
    /// Estado del visado de cada viajero en cada viaje (solo empresa, Empresa.swift).
    private(set) var visados: [Visado] = []
    /// Anticipos, reembolsos y devoluciones de cada viajero (solo empresa, GastosEmpresa.swift).
    private(set) var anticipos: [Anticipo] = []
    /// Política de gastos de la empresa (campos `dietaDiaria` y `hotelNoche`; 0 = sin límite).
    private(set) var dietaDiaria: Double = 0
    private(set) var hotelNoche: Double = 0
    /// Hoy (al principio del día). Cambia al pasar la medianoche o al volver a la app otro
    /// día (RaizView): así Próximas, el Plan y los avisos se ponen al día solos.
    private(set) var dia: Date = Date().inicioDelDia

    /// Si ya es otro día, lo apunta (y todo lo que depende de `dia` se vuelve a calcular).
    func comprobarDia(_ ahora: Date = Date()) {
        let nuevo = ahora.inicioDelDia
        if nuevo != dia { dia = nuevo }
    }

    /// Momento con el que se decide qué sorpresas de los planes de un día ya se han
    /// desvelado. Se adelanta (`marcarRevelacion`) justo cuando se desvela una.
    private(set) var revelacionPlanes: Date = Date()

    func marcarRevelacion(_ ahora: Date = Date()) {
        revelacionPlanes = ahora
    }

    /// El ID de la persona de este iPhone en el espacio ("" hasta conectarse).
    var miIdActual: String { miId }
    /// Imágenes de billetes ya descargadas, por ID. Solo se bajan cuando se ven.
    private(set) var billetesDescargados: [String: Data] = [:]
    /// true si el espacio no admite iPhones nuevos (se cambia en Ajustes).
    private(set) var espacioCerrado = false
    /// true si el espacio ya se cerró solo una vez al estar los dos (no se repite).
    private(set) var cierreAutomaticoHecho = false
    /// El documento del espacio ya ha llegado de la nube (no solo de la copia del iPhone).
    private(set) var espacioConfirmado = false
    /// Pareja o grupo de amigos (campo `tipo` del espacio; sin él, pareja).
    private(set) var tipoEspacio: TipoEspacio = .pareja
    /// Título y emoji del espacio (campos `titulo` y `emoji`; vacíos = los de su tipo).
    private(set) var tituloEspacio = ""
    private(set) var emojiEspacio = ""
    /// Más de dos personas (grupo de amigos o empresa): los gastos se reparten entre
    /// varias (GastosGrupo.swift), no se cierra solo y los selectores son desplegables.
    var esGrupo: Bool { tipoEspacio != .pareja }
    /// Espacio de empresa: gestores y viajeros, visados y sin lo lúdico (Empresa.swift).
    var esEmpresa: Bool { tipoEspacio == .empresa }
    /// UIDs (anónimos de Firebase) de los gestores de viajes de una empresa (campo `gestores`).
    private(set) var gestores: [String] = []
    /// En una empresa, este iPhone es gestor. Fuera de una empresa, todos mandan igual.
    /// El admin del espacio siempre manda como un gestor (también en las reglas).
    var soyGestor: Bool { !esEmpresa || gestores.contains(miUid) || soyAdmin }
    /// UID del iPhone admin del espacio (campo `admin`): quien lo creó, o a quien se lo pasó.
    /// Es el único que puede borrar el espacio entero (AdminEspacio.swift).
    private(set) var admin = ""
    /// Este iPhone es el admin del espacio.
    var soyAdmin: Bool { !miUid.isEmpty && admin == miUid }
    /// El admin ha borrado este espacio (lo ven los demás iPhones; AdminEspacio.swift).
    private(set) var espacioBorrado = false
    /// Este iPhone está borrando el espacio entero (así no se avisa a sí mismo).
    @ObservationIgnored private var borrandoEspacio = false
    /// El código del espacio conectado ahora ("" si ninguno).
    var codigoActual: String { codigo }
    /// Clave gratuita de AeroDataBox (RapidAPI) para traer horarios de vuelos.
    /// Va en el documento del espacio, así la usan los dos iPhones.
    private(set) var claveVuelos = ""
    /// Clave de Google Maps para el mapa del día del Plan (vacía = mapa de Apple).
    /// Va también en el documento del espacio, así la usan los dos iPhones.
    private(set) var claveMapas = ""
    /// UID anónimo de Firebase de este iPhone.
    private(set) var miUid = ""
    /// Peticiones de iPhones que quieren entrar con el espacio cerrado (PedirEntrada.swift).
    private(set) var solicitudes: [SolicitudEntrada] = []
    /// La petición de ESTE iPhone para entrar en un espacio cerrado (PedirEntrada.swift).
    private(set) var peticion: EstadoPeticion = .ninguna
    /// true si la nube no ha dejado entrar a este iPhone (espacio cerrado a iPhones nuevos).
    private(set) var accesoDenegado = false
    @ObservationIgnored private var escuchasPeticion: [ListenerRegistration] = []
    /// true mientras haya cambios guardados en este iPhone que aún no han llegado a la nube.
    /// (Se cambia siempre con `cambiarPendientes`, que también programa el aviso.)
    private(set) var cambiosPendientes = false
    /// Como `cambiosPendientes`, pero solo si llevan más de 3 s sin subir
    /// (así el aviso no parpadea con cada cambio normal hecho con conexión).
    private(set) var subidaRetrasada = false
    @ObservationIgnored private var tareaAvisoSubida: Task<Void, Never>? = nil

    // MARK: Salud de la nube (para no decir «Sincronizado» si no lo está)
    // «estado» solo dice si los datos han llegado, y pueden llegar de la copia guardada
    // en el iPhone aunque la nube no conteste (por ejemplo, si Google rechaza la app).

    /// true cuando la nube ha contestado a todas las colecciones (no solo la copia del iPhone).
    private(set) var nubeConfirmada = false
    /// true si hay internet y la nube lleva más de 1 min sin contestar.
    private(set) var nubeSinRespuesta = false
    /// true si hay internet y los cambios llevan más de 2 min sin subir.
    private(set) var subidaAtascada = false
    /// Desde cuándo hay cambios sin subir (nil si no hay ninguno).
    @ObservationIgnored private(set) var pendientesDesde: Date? = nil
    /// Desde cuándo la nube no contesta (nil si está al día).
    @ObservationIgnored private(set) var sinConfirmarDesde: Date? = nil
    @ObservationIgnored private var desdeCachePorColeccion: [String: Bool] = [:]
    @ObservationIgnored private var coleccionesEscuchadas = 0
    @ObservationIgnored private var conConexionDesde: Date? = nil
    @ObservationIgnored private var ultimaComprobacion: Date? = nil
    @ObservationIgnored private var tareaVigilancia: Task<Void, Never>? = nil

    /// Algo va mal con la nube aunque haya internet (aviso rojo).
    var nubeConProblemas: Bool { subidaAtascada || nubeSinRespuesta }

    /// Punto verde: conectado, la nube ha contestado y no hay cambios atascados.
    var nubeAlDia: Bool { estado == .enVivo && nubeConfirmada && !nubeConProblemas }

    /// Todas las colecciones han llegado al menos una vez (de la nube o de la copia del iPhone).
    var todoCargado: Bool {
        coleccionesEscuchadas > 0 && desdeCachePorColeccion.count >= coleccionesEscuchadas
    }

    /// Texto del estado para Ajustes y Diagnóstico.
    var textoEstadoNube: String {
        guard estado == .enVivo else { return estado.texto }
        if !MonitorConexion.compartido.hayConexion { return "Sin conexión: usando lo guardado en este iPhone" }
        if subidaAtascada { return "Los cambios no llegan a la nube" }
        if nubeSinRespuesta { return "La nube no responde" }
        if !nubeConfirmada { return "Esperando a la nube…" }
        return "Sincronizado"
    }

    private func cambiarPendientes(_ valor: Bool) {
        cambiosPendientes = valor
        pendientesDesde = valor ? Date() : nil
        if !valor && subidaAtascada { subidaAtascada = false }
        programarAvisoSubida()
    }

    /// La nube está al día si TODAS las colecciones han contestado desde el servidor.
    private func actualizarNubeConfirmada() {
        let confirmada = todoCargado && !desdeCachePorColeccion.values.contains(true)
        guard confirmada != nubeConfirmada else { return }
        nubeConfirmada = confirmada
        if confirmada {
            sinConfirmarDesde = nil
            if nubeSinRespuesta { nubeSinRespuesta = false }
        } else {
            sinConfirmarDesde = Date()
        }
    }

    /// Cada 15 s mira si, habiendo internet, la nube no contesta o los cambios no suben.
    private func vigilarNube() {
        tareaVigilancia?.cancel()
        ultimaComprobacion = nil
        tareaVigilancia = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled, let self = self else { return }
                self.comprobarNube()
            }
        }
    }

    private func comprobarNube() {
        let ahora = Date()
        // Si la app ha estado en segundo plano (el reloj ha saltado), se cuenta la conexión
        // desde ahora: al volver, la nube necesita unos segundos para ponerse al día.
        if let ultima = ultimaComprobacion, ahora.timeIntervalSince(ultima) > 40 {
            conConexionDesde = nil
        }
        ultimaComprobacion = ahora
        if MonitorConexion.compartido.hayConexion {
            if conConexionDesde == nil { conConexionDesde = ahora }
        } else {
            conConexionDesde = nil
        }
        /// true si lleva más de `segundos` así, contando solo el tiempo con internet.
        func llevaMasDe(_ segundos: TimeInterval, desde fecha: Date?) -> Bool {
            guard let fecha = fecha, let conexion = conConexionDesde else { return false }
            return ahora.timeIntervalSince(max(fecha, conexion)) > segundos
        }
        let atascada = cambiosPendientes && llevaMasDe(120, desde: pendientesDesde)
        let sinRespuesta = !nubeConfirmada && llevaMasDe(60, desde: sinConfirmarDesde)
        if atascada != subidaAtascada { subidaAtascada = atascada }
        if sinRespuesta != nubeSinRespuesta { nubeSinRespuesta = sinRespuesta }
    }

    private func programarAvisoSubida() {
        tareaAvisoSubida?.cancel()
        guard cambiosPendientes else {
            if subidaRetrasada { subidaRetrasada = false }
            return
        }
        tareaAvisoSubida = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self = self, self.cambiosPendientes else { return }
            self.subidaRetrasada = true
        }
    }
    /// Fotos de retos ya descargadas, por `Reto.claveFoto`. Solo se bajan cuando se ven.
    /// Como mucho `topeFotosEnMemoria` bytes: se sueltan primero las que hace más que no se ven.
    private(set) var fotosDescargadas: [String: Data] = [:]
    /// Unos 40 MB (las fotos de los retos pesan menos de 1 MB cada una).
    nonisolated static let topeFotosEnMemoria = 40 * 1024 * 1024
    /// Claves de `fotosDescargadas`, de la que hace más que no se ve a la última.
    @ObservationIgnored private var ordenFotos: [String] = []
    /// Cada colección agrupada por escapada (y ya ordenada). Se hace una sola vez
    /// por cada cambio que llega de la nube, no cada vez que se dibuja algo.
    @ObservationIgnored private var agrupados: [Coleccion: Any] = [:]
    /// Documentos de la nube que este iPhone no ha podido leer, por colección (por ejemplo,
    /// si los escribió una versión más nueva de la app). Salen en Ajustes › Diagnóstico.
    private(set) var documentosIlegibles: [Coleccion: Int] = [:]

    /// Solo se cambia si cambia la cifra (cada cambio redibuja Diagnóstico).
    private func anotarIlegibles(_ n: Int, en coleccion: Coleccion) {
        let antes = documentosIlegibles[coleccion] ?? 0
        guard n != antes else { return }
        documentosIlegibles[coleccion] = n > 0 ? n : nil
    }

    /// Total de documentos que no se han podido leer.
    var totalIlegibles: Int { documentosIlegibles.values.reduce(0, +) }

    /// «Ninguno» o, por ejemplo, «3 (gastos: 2, planes: 1)».
    nonisolated static func textoIlegibles(_ porColeccion: [Coleccion: Int]) -> String {
        let total = porColeccion.values.reduce(0, +)
        guard total > 0 else { return "Ninguno" }
        let partes = porColeccion.filter { $0.value > 0 }
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "\($0.key.rawValue): \($0.value)" }
        return "\(total) (" + partes.joined(separator: ", ") + ")"
    }
    /// Fotos de retos que ya no están en la nube (se borraron para liberar espacio,
    /// tras guardarlas en una copia): así no se quedan «cargando» para siempre.
    private(set) var fotosSinDatos: Set<String> = []
    private(set) var miembros: [Miembro] = []
    private(set) var estado: EstadoNube = .desconectado
    private(set) var escapadasCargadas = false

    // Control interno (no se ve en pantalla: no hace falta vigilarlo).
    @ObservationIgnored private var listeners: [ListenerRegistration] = []
    @ObservationIgnored private var codigo = ""
    @ObservationIgnored private var fotosEnDescarga: Set<String> = []
    @ObservationIgnored private var billetesEnDescarga: Set<String> = []
    @ObservationIgnored private var pendientesPorColeccion: [String: Bool] = [:]
    @ObservationIgnored private var miId = ""
    @ObservationIgnored private var novedadesLimpiadas = false
    /// Lo ya leído de cada colección, por ID de documento: al llegar un cambio solo se
    /// vuelven a leer los documentos que han cambiado (el resto se reutiliza).
    @ObservationIgnored private var leidos: [Coleccion: [String: Any]] = [:]

    // MARK: Seguridad (inicio de sesión anónimo)
    // Cada iPhone inicia sesión de forma anónima e invisible en Firebase. Las reglas
    // solo dejan leer y escribir a los iPhones que tienen un documento en "accesos".

    /// Devuelve el UID de este iPhone, iniciando sesión anónima si hace falta.
    private func usuarioAnonimo() async throws -> String {
        if let actual = Auth.auth().currentUser {
            miUid = actual.uid
            return actual.uid
        }
        let resultado = try await Auth.auth().signInAnonymously()
        miUid = resultado.user.uid
        return resultado.user.uid
    }

    private func claveAccesoConfirmado(_ codigo: String, _ uid: String) -> String {
        "escapadas_acceso_\(codigo)_\(uid)"
    }

    /// Registra este iPhone en "accesos". Si ya se confirmó otra vez, no espera a la red
    /// (así la app abre al momento aunque no haya conexión).
    private func asegurarAcceso(codigo: String, miId: String, nombre: String) async throws {
        let uid = try await usuarioAnonimo()
        let referencia = Firestore.firestore()
            .collection("parejas").document(codigo)
            .collection(Coleccion.accesos.rawValue).document(uid)
        let datos: [String: Any] = ["id": uid, "miId": miId, "nombre": nombre, "creadoEn": Date()]
        let clave = claveAccesoConfirmado(codigo, uid)
        if UserDefaults.standard.bool(forKey: clave) {
            // Con bloque de respuesta: así no espera a la red (sirve sin conexión).
            referencia.setData(["miId": miId, "nombre": nombre], merge: true) { _ in }
            return
        }
        try await referencia.setData(datos)
        UserDefaults.standard.set(true, forKey: clave)
    }

    /// Un espacio borrado deja solo la marca `borrado`, que cualquiera puede leer
    /// (sin ningún dato más). Si está, se avisa en lugar de «pide permiso para entrar».
    private func comprobarSiBorrado(_ codigo: String) async {
        let doc = try? await Firestore.firestore().collection("parejas").document(codigo)
            .getDocument(source: .server)
        guard self.codigo == codigo, (doc?.data()?["borrado"] as? Bool) == true else { return }
        accesoDenegado = false
        estado = .desconectado
        espacioBorrado = true
    }

    /// Mensaje claro cuando Firebase rechaza la entrada.
    static func mensajeAcceso(_ error: Error) -> String {
        let ns = error as NSError
        // 7 = permiso denegado (Firestore) · 17006 = método de acceso desactivado (Auth)
        if ns.domain == "FIRFirestoreErrorDomain" && ns.code == 7 {
            return "Este espacio está cerrado a iPhones nuevos. Pide permiso para entrar (aquí debajo) o que tu pareja lo abra en Ajustes › Seguridad."
        }
        if ns.domain == "FIRAuthErrorDomain" && ns.code == 17006 {
            return "Falta activar el inicio de sesión anónimo en la consola de Firebase (Authentication › Método de acceso › Anónimo)."
        }
        return "No se pudo entrar en el espacio: \(error.localizedDescription)"
    }

    // MARK: Cierre automático
    // Mientras el espacio está abierto, cualquiera con el código puede entrar. En cuanto
    // estáis los dos dentro se cierra solo, UNA vez (queda apuntado en el espacio con
    // «cierreAutomatico»): si luego lo abrís a propósito, ya no se vuelve a cerrar solo.
    // Con el espacio cerrado, un iPhone nuevo puede pedir permiso (PedirEntrada.swift).

    /// ¿Toca cerrarlo solo? Con 2 personas o más, abierto y sin haberlo hecho antes.
    /// Un grupo de amigos nunca se cierra solo: no se sabe cuántos vais a ser.
    nonisolated static func tocaCerrarSolo(personas: Int, cerrado: Bool, yaHecho: Bool, esGrupo: Bool = false) -> Bool {
        !esGrupo && personas >= 2 && !cerrado && !yaHecho
    }

    /// Sube el título, el emoji y el tipo del espacio (al crearlo o al cambiarlos en Ajustes).
    /// `comoCreador`: lo acaba de crear este iPhone, que pasa a ser su admin.
    func guardarDatosEspacio(titulo: String, emoji: String, tipo: TipoEspacio, comoCreador: Bool = false) {
        guard !codigo.isEmpty else { return }
        tituloEspacio = titulo.recortado
        emojiEspacio = emoji.recortado
        tipoEspacio = tipo
        var datos: [String: Any] = ["titulo": titulo.recortado, "emoji": emoji.recortado, "tipo": tipo.rawValue]
        // Quien crea el espacio es su admin (las reglas solo lo dejan si aún no hay ninguno).
        if comoCreador && admin.isEmpty && !miUid.isEmpty {
            datos["admin"] = miUid
            admin = miUid
        }
        // Quien crea una empresa es su primer gestor (las reglas solo lo dejan al crearla).
        if tipo == .empresa && gestores.isEmpty && !miUid.isEmpty {
            datos["gestores"] = [miUid]
            gestores = [miUid]
        }
        Firestore.firestore().collection("parejas").document(codigo)
            .setData(datos, merge: true) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "guardar los datos del espacio") }
                }
            }
    }

    /// Lo cierra si ya estáis los dos. Solo con el espacio ya leído de la nube (no de la
    /// copia del iPhone), para no decidir con datos viejos.
    func cerrarSiYaEstaisLosDos() {
        guard !codigo.isEmpty, espacioConfirmado, nubeConfirmada else { return }
        let personas = Set(miembros.map(\.id)).count
        guard Almacen.tocaCerrarSolo(personas: personas, cerrado: espacioCerrado, yaHecho: cierreAutomaticoHecho,
                                     esGrupo: esGrupo) else { return }
        cierreAutomaticoHecho = true
        espacioCerrado = true
        Firestore.firestore().collection("parejas").document(codigo)
            .setData(["cerrado": true, "cierreAutomatico": true], merge: true) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "cerrar el espacio") }
                }
            }
        anotarNovedad(icono: "🔒", texto: "cerró el espacio a iPhones nuevos: ya estáis los dos", escapadaId: "")
    }

    /// Cierra o abre el espacio a iPhones nuevos.
    func cambiarCierre(_ cerrado: Bool) {
        guard !codigo.isEmpty else { return }
        Firestore.firestore().collection("parejas").document(codigo)
            .setData(["cerrado": cerrado], merge: true) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "cambiar la seguridad") }
                }
            }
    }

    /// Guarda (o quita, si va vacía) la clave de horarios de vuelos para los dos iPhones.
    func guardarClaveVuelos(_ clave: String) {
        guard !codigo.isEmpty else { return }
        let limpia = clave.recortado
        claveVuelos = limpia
        Firestore.firestore().collection("parejas").document(codigo)
            .setData(["claveVuelos": limpia], merge: true) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "guardar la clave de horarios") }
                }
            }
    }

    /// Guarda (o quita, si va vacía) la clave de Google Maps para los dos iPhones.
    func guardarClaveMapas(_ clave: String) {
        guard !codigo.isEmpty else { return }
        let limpia = clave.recortado
        claveMapas = limpia
        Firestore.firestore().collection("parejas").document(codigo)
            .setData(["claveMapas": limpia], merge: true) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "guardar la clave de Google Maps") }
                }
            }
    }

    /// Quita el permiso a un iPhone (por ejemplo, uno antiguo o perdido).
    func revocarAcceso(_ acceso: Acceso) {
        guard acceso.id != miUid else { return }
        borrar(id: acceso.id, de: .accesos)
    }

    // MARK: Gestores (espacios de empresa)
    // Los gestores van en el campo `gestores` del espacio, con el UID anónimo de cada iPhone.
    // Las reglas de Firestore solo dejan cambiarlo a un gestor (y a quien crea la empresa).

    /// Una persona del espacio (por su ID de la app) es gestora: alguno de sus iPhones lo es.
    func esGestor(miId id: String) -> Bool {
        accesos.contains { $0.miId == id && gestores.contains($0.id) }
    }

    /// Nombra gestor a un iPhone o se lo quita. Siempre queda al menos uno.
    func cambiarGestor(uid: String, gestor: Bool) {
        guard !codigo.isEmpty, esEmpresa, soyGestor, !uid.isEmpty else { return }
        if !gestor && Almacen.quedariaSinGestores(gestores, quitando: uid) { return }
        let valor = gestor ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid])
        Firestore.firestore().collection("parejas").document(codigo)
            .updateData(["gestores": valor]) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "cambiar los gestores") }
                }
            }
    }

    /// Política de gastos de la empresa (0 = sin límite). Solo un gestor (también en las reglas).
    func guardarPolitica(dietaDiaria dieta: Double, hotelNoche hotel: Double) {
        guard !codigo.isEmpty, esEmpresa, soyGestor else { return }
        dietaDiaria = max(0, dieta)
        hotelNoche = max(0, hotel)
        Firestore.firestore().collection("parejas").document(codigo)
            .setData(["dietaDiaria": dietaDiaria, "hotelNoche": hotelNoche], merge: true) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "guardar la política de gastos") }
                }
            }
    }

    /// Quitar a `uid` dejaría la empresa sin nadie que gestione.
    nonisolated static func quedariaSinGestores(_ gestores: [String], quitando uid: String) -> Bool {
        gestores.filter { $0 != uid }.isEmpty
    }

    // MARK: Admin del espacio (pantallas en AdminEspacio.swift)
    // El campo `admin` lleva el UID del iPhone que creó el espacio. Puede pasárselo a otro
    // iPhone de dentro y es el único que puede borrar el espacio entero. Los espacios de
    // antes no tienen admin: lo reclama el iPhone que lleva más tiempo dentro.

    /// El iPhone que lleva más tiempo en el espacio (empate: el UID menor, para que todos digan el mismo).
    nonisolated static func iPhoneMasAntiguo(_ accesos: [Acceso]) -> String? {
        accesos.min { $0.creadoEn != $1.creadoEn ? $0.creadoEn < $1.creadoEn : $0.id < $1.id }?.id
    }

    /// ¿Falta admin? No hay ninguno, o su iPhone ya no está dentro (reinstaló la app o se le quitó).
    nonisolated static func faltaAdmin(admin: String, accesos: [Acceso]) -> Bool {
        admin.isEmpty || !accesos.contains { $0.id == admin }
    }

    /// Este iPhone puede hacerse admin: falta uno y es el que lleva más tiempo dentro
    /// (en una empresa, además, tiene que ser gestor). Solo con los datos ya de la nube.
    var puedoHacermeAdmin: Bool {
        guard !codigo.isEmpty, !miUid.isEmpty, espacioConfirmado, nubeConfirmada, soyGestor,
              Almacen.faltaAdmin(admin: admin, accesos: accesos) else { return false }
        return Almacen.iPhoneMasAntiguo(accesos) == miUid
    }

    func hacermeAdmin() {
        guard puedoHacermeAdmin else { return }
        admin = miUid
        Firestore.firestore().collection("parejas").document(codigo)
            .updateData(["admin": miUid]) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "hacerte admin") }
                }
            }
    }

    /// El admin pasa el rol a otro iPhone de dentro (en una empresa, también lo hace gestor).
    func pasarAdmin(a acceso: Acceso) {
        guard !codigo.isEmpty, soyAdmin, acceso.id != miUid,
              accesos.contains(where: { $0.id == acceso.id }) else { return }
        var campos: [String: Any] = ["admin": acceso.id]
        if esEmpresa { campos["gestores"] = FieldValue.arrayUnion([acceso.id]) }
        admin = acceso.id
        Firestore.firestore().collection("parejas").document(codigo)
            .updateData(campos) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "pasar el admin") }
                }
            }
        anotarNovedad(icono: "🗝️", texto: "pasó el admin del espacio a \(acceso.nombre.isEmpty ? "otro iPhone" : acceso.nombre)", escapadaId: "")
    }

    /// Todo lo que cuelga del espacio, menos los accesos (van al final, para poder seguir borrando).
    nonisolated static var coleccionesDelEspacio: [String] {
        Coleccion.allCases.filter { $0 != .accesos }.map(\.rawValue) + ["miembros", "solicitudes"]
    }

    /// Borra el espacio entero de la nube. Solo el admin y con conexión. Por orden:
    /// 1. marca el espacio como borrado (los demás iPhones lo ven y salen),
    /// 2. borra todo lo de cada colección (pidiéndolo a la nube, no solo lo cargado aquí),
    /// 3. quita los accesos de los demás iPhones,
    /// 4. deja el espacio vacío, solo con la marca (así nadie puede volver a entrar con
    ///    ese código ni «resucitarlo» un iPhone que estaba sin conexión),
    /// 5. y por último quita el acceso de este iPhone.
    /// Si algo falla a medias, se puede volver a intentar: retoma donde se quedó.
    func borrarEspacioEntero() async throws {
        guard !codigo.isEmpty, soyAdmin else { return }
        let uid = miUid
        let base = Firestore.firestore().collection("parejas").document(codigo)
        borrandoEspacio = true

        try await base.setData(["borrado": true], merge: true)

        var refs: [DocumentReference] = []
        for nombre in Almacen.coleccionesDelEspacio {
            let docs = try await base.collection(nombre).getDocuments(source: .server)
            refs.append(contentsOf: docs.documents.map(\.reference))
        }
        let otrosAccesos = try await base.collection(Coleccion.accesos.rawValue).getDocuments(source: .server)
        refs.append(contentsOf: otrosAccesos.documents.filter { $0.documentID != uid }.map(\.reference))

        for tanda in Almacen.tandas(refs, de: 400) {
            let lote = Firestore.firestore().batch()
            for ref in tanda { lote.deleteDocument(ref) }
            try await lote.commit()
        }

        try await base.setData(["borrado": true, "borradoEn": Date()])
        try await base.collection(Coleccion.accesos.rawValue).document(uid).delete()
    }

    // MARK: Pedir permiso para entrar (espacio cerrado; pantallas en PedirEntrada.swift)
    // Si el espacio está cerrado y este iPhone no está dentro (por ejemplo, tras reinstalar
    // la app), deja una petición en "solicitudes/{su UID}" con un número de 4 cifras.
    // En los iPhones de dentro sale «Un iPhone quiere entrar» con ese mismo número; al
    // dejarle entrar se crea su acceso y este iPhone entra solo.

    /// true si la nube ha dicho «permiso denegado» (el espacio está cerrado a iPhones nuevos).
    static func esAccesoDenegado(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "FIRFirestoreErrorDomain" && ns.code == 7
    }

    /// Envía la petición y espera la respuesta. Con `reconectar`, al dejarle entrar se conecta solo.
    func pedirEntrada(codigo: String, miId: String, nombre: String, reconectar: Bool) async {
        cancelarEscuchaPeticion()
        peticion = .enviando
        let uid: String
        do {
            uid = try await usuarioAnonimo()
        } catch {
            peticion = .error(Almacen.mensajeAcceso(error))
            return
        }
        let numero = String(format: "%04d", Int.random(in: 0...9999))
        let espacio = Firestore.firestore().collection("parejas").document(codigo)
        let solicitud = espacio.collection("solicitudes").document(uid)
        let datos: [String: Any] = [
            "id": uid, "miId": miId, "nombre": String(nombre.recortado.prefix(60)),
            "numero": numero, "creadaEn": Date(), "estado": "pendiente"
        ]
        do {
            try await solicitud.setData(datos)
        } catch {
            peticion = .error(Almacen.esAccesoDenegado(error)
                ? "La nube no deja enviar la petición: faltan las reglas nuevas (firestore.rules) en la consola de Firebase."
                : "No se pudo enviar la petición: \(error.localizedDescription)")
            return
        }
        peticion = .esperando(numero: numero)

        // Le dejan entrar = aparece su acceso (cada iPhone puede ver el suyo).
        let acceso = espacio.collection(Coleccion.accesos.rawValue).document(uid)
            .addSnapshotListener { [weak self] snapshot, _ in
                guard snapshot?.exists == true else { return }
                Task { @MainActor in
                    guard let self = self, case .esperando = self.peticion else { return }
                    self.cancelarEscuchaPeticion()
                    self.peticion = .admitida
                    solicitud.delete { _ in }          // la petición ya no hace falta
                    if reconectar {
                        await self.conectar(codigo: codigo, miId: miId, miNombre: nombre)
                    }
                }
            }
        // Se la rechazan = su petición pasa a "rechazada".
        let propia = solicitud.addSnapshotListener { [weak self] snapshot, _ in
            let estado = snapshot?.data()?["estado"] as? String
            Task { @MainActor in
                guard let self = self, estado == "rechazada", case .esperando = self.peticion else { return }
                self.cancelarEscuchaPeticion()
                self.peticion = .rechazada
            }
        }
        escuchasPeticion = [acceso, propia]
    }

    /// Deja de escuchar la respuesta a la petición.
    func cancelarEscuchaPeticion() {
        for l in escuchasPeticion { l.remove() }
        escuchasPeticion = []
    }

    /// Cancela la petición (la borra de la nube) y vuelve al principio.
    func cancelarPeticion(codigo: String) {
        cancelarEscuchaPeticion()
        if !miUid.isEmpty && !codigo.isEmpty {
            Firestore.firestore().collection("parejas").document(codigo)
                .collection("solicitudes").document(miUid).delete { _ in }
        }
        peticion = .ninguna
    }

    /// Las peticiones que esperan respuesta, la más reciente primero.
    var solicitudesPendientes: [SolicitudEntrada] {
        solicitudes.filter { $0.estado == "pendiente" }.sorted { $0.creadaEn > $1.creadaEn }
    }

    /// Deja entrar al iPhone que lo ha pedido: se le crea su acceso y se borra la petición.
    func aceptarSolicitud(_ s: SolicitudEntrada) {
        guard !codigo.isEmpty, !s.id.isEmpty else { return }
        let base = Firestore.firestore().collection("parejas").document(codigo)
        let datos: [String: Any] = ["id": s.id, "miId": s.miId, "nombre": s.nombre, "creadoEn": Date()]
        base.collection(Coleccion.accesos.rawValue).document(s.id).setData(datos) { [weak self] error in
            Task { @MainActor in
                guard let self = self else { return }
                if let error = error {
                    self.registrarFallo(error, "dejar entrar al iPhone nuevo")
                    return
                }
                base.collection("solicitudes").document(s.id).delete { _ in }
                self.anotarNovedad(icono: "📱", texto: "dejó entrar a un iPhone nuevo (\(s.nombre))", escapadaId: "")
            }
        }
    }

    /// No le deja entrar (en su iPhone sale que no le han dejado).
    func rechazarSolicitud(_ s: SolicitudEntrada) {
        guard !codigo.isEmpty, !s.id.isEmpty else { return }
        Firestore.firestore().collection("parejas").document(codigo)
            .collection("solicitudes").document(s.id)
            .updateData(["estado": "rechazada"]) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "rechazar la petición") }
                }
            }
    }

    private func escucharSolicitudes(en base: DocumentReference) {
        let registro = base.collection("solicitudes").addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self = self, error == nil, let documentos = snapshot?.documents else { return }
                var lista: [SolicitudEntrada] = []
                let limite = Date().addingTimeInterval(-2 * 24 * 3600)
                for documento in documentos {
                    guard let s = try? documento.data(as: SolicitudEntrada.self) else { continue }
                    // Las rechazadas hace más de 2 días se borran solas.
                    if s.estado != "pendiente" && s.creadaEn < limite {
                        documento.reference.delete { _ in }
                        continue
                    }
                    lista.append(s)
                }
                if lista != self.solicitudes { self.solicitudes = lista }
            }
        }
        listeners.append(registro)
    }

    // MARK: Conexión

    func conectar(codigo: String, miId: String, miNombre: String) async {
        if self.codigo == codigo && !listeners.isEmpty {
            registrarMiembro(id: miId, nombre: miNombre)
            return
        }
        desconectar()
        self.codigo = codigo
        self.miId = miId
        estado = .conectando

        do {
            try await asegurarAcceso(codigo: codigo, miId: miId, nombre: miNombre)
        } catch {
            if self.codigo == codigo {
                estado = .error(Almacen.mensajeAcceso(error))
                // Espacio cerrado: este iPhone puede pedir permiso para entrar (PedirEntrada.swift).
                accesoDenegado = Almacen.esAccesoDenegado(error)
            }
            // Puede que no sea que esté cerrado, sino que el admin lo haya borrado.
            if accesoDenegado { await comprobarSiBorrado(codigo) }
            return
        }
        // Ya dentro: si había una petición para entrar, ya no hace falta.
        cancelarEscuchaPeticion()
        if peticion != .ninguna { peticion = .ninguna }
        // Si mientras tanto se salió del espacio o se cambió de código, no seguir.
        guard self.codigo == codigo, listeners.isEmpty else { return }

        let base = Firestore.firestore().collection("parejas").document(codigo)
        registrarMiembro(id: miId, nombre: miNombre)
        escucharEspacio(base)

        for t in Almacen.tabla { t.escuchar(self, base) }
        escucharMiembros(en: base)
        // iPhones que piden entrar con el espacio cerrado (PedirEntrada.swift).
        escucharSolicitudes(en: base)

        // Desde ya se vigila que la nube conteste de verdad (no solo la copia del iPhone).
        sinConfirmarDesde = Date()
        vigilarNube()
    }

    func desconectar() {
        for l in listeners { l.remove() }
        listeners.removeAll()
        codigo = ""
        ultimoBorrado = nil
        for t in Almacen.tabla { t.vaciar(self) }
        documentosIlegibles = [:]
        solicitudes = []
        accesoDenegado = false
        billetesDescargados = [:]
        billetesEnDescarga = []
        espacioCerrado = false
        cierreAutomaticoHecho = false
        espacioConfirmado = false
        tipoEspacio = .pareja
        tituloEspacio = ""
        emojiEspacio = ""
        gestores = []
        admin = ""
        espacioBorrado = false
        borrandoEspacio = false
        dietaDiaria = 0
        hotelNoche = 0
        claveVuelos = ""
        claveMapas = ""
        novedadesLimpiadas = false
        pendientesPorColeccion = [:]
        leidos = [:]
        cambiarPendientes(false)
        tareaVigilancia?.cancel()
        tareaVigilancia = nil
        desdeCachePorColeccion = [:]
        coleccionesEscuchadas = 0
        conConexionDesde = nil
        sinConfirmarDesde = nil
        if nubeConfirmada { nubeConfirmada = false }
        if nubeSinRespuesta { nubeSinRespuesta = false }
        fotosDescargadas = [:]
        ordenFotos = []
        agrupados = [:]
        fotosSinDatos = []
        fotosEnDescarga = []
        miembros = []
        escapadasCargadas = false
        estado = .desconectado
    }

    // MARK: Tabla de colecciones
    // Cada colección con lista en el almacén va aquí UNA vez. De esta tabla salen: escuchar
    // la nube, vaciar al desconectar, `existe` y qué se borra con una escapada. Para una
    // colección nueva: su `case` en Coleccion, su lista arriba, una línea aquí y sus campos
    // en CopiaSeguridad (hay una prueba que avisa si se olvida algo).

    struct EntradaTabla {
        let coleccion: Coleccion
        let escuchar: @MainActor (Almacen, DocumentReference) -> Void
        let vaciar: @MainActor (Almacen) -> Void
        let contiene: @MainActor (Almacen, String) -> Bool
        /// IDs de lo que cuelga de una escapada (nil: no se borra con la escapada).
        let idsDeEscapada: (@MainActor (Almacen, String) -> [String])?
        /// Colección con la imagen aparte, con el mismo ID (fotos de retos, billetes).
        let datosAparte: Coleccion?
        /// Solo para las pruebas: pone la lista sin pasar por la nube. false si no es del tipo.
        let poner: @MainActor (Almacen, Any) -> Bool
        /// Lo que hace falta para volver a crear ese documento tal cual (para «Deshacer»).
        let copia: @MainActor (Almacen, String) -> (@MainActor (Almacen) -> Void)?
    }

    /// Solo para las pruebas: pone los datos de una colección como si hubieran llegado de la nube.
    @discardableResult
    func ponerParaPruebas(_ lista: Any, en coleccion: Coleccion) -> Bool {
        Almacen.tabla.first { $0.coleccion == coleccion }?.poner(self, lista) ?? false
    }

    private static func entrada<T: Codable & Identifiable>(
        _ coleccion: Coleccion,
        _ lista: ReferenceWritableKeyPath<Almacen, [T]>,
        escapada: KeyPath<T, String>? = nil,
        datosAparte: Coleccion? = nil
    ) -> EntradaTabla where T.ID == String {
        var deEscapada: (@MainActor (Almacen, String) -> [String])? = nil
        if let escapada {
            deEscapada = { a, id in a[keyPath: lista].filter { $0[keyPath: escapada] == id }.map(\.id) }
        }
        return EntradaTabla(
            coleccion: coleccion,
            escuchar: { a, base in a.escuchar(coleccion, en: base, destino: lista) },
            vaciar: { a in a[keyPath: lista] = [] },
            contiene: { a, id in a[keyPath: lista].contains { $0.id == id } },
            idsDeEscapada: deEscapada,
            datosAparte: datosAparte,
            poner: { a, valor in
                guard let nueva = valor as? [T] else { return false }
                a.agrupados[coleccion] = nil
                a[keyPath: lista] = nueva
                return true
            },
            copia: { a, id in
                guard let guardado = a[keyPath: lista].first(where: { $0.id == id }) else { return nil }
                return { almacen in almacen.guardar(guardado, en: coleccion, anotar: false) }
            }
        )
    }

    /// Todas las colecciones con lista, en el orden en que se escuchan.
    static var tabla: [EntradaTabla] { [
        entrada(.escapadas, \Almacen.escapadas),
        entrada(.vuelos, \Almacen.vuelos, escapada: \Vuelo.escapadaId),
        entrada(.trenes, \Almacen.trenes, escapada: \TrenViaje.escapadaId),
        entrada(.alojamientos, \Almacen.alojamientos, escapada: \Alojamiento.escapadaId),
        entrada(.gastos, \Almacen.gastos, escapada: \Gasto.escapadaId),
        entrada(.checklist, \Almacen.checklist, escapada: \ItemChecklist.escapadaId),
        entrada(.actividades, \Almacen.actividades, escapada: \Actividad.escapadaId),
        entrada(.ideas, \Almacen.ideas, escapada: \Idea.escapadaId),
        entrada(.retos, \Almacen.retos, escapada: \Reto.escapadaId, datosAparte: .fotos),
        entrada(.pagos, \Almacen.pagos, escapada: \PagoPareja.escapadaId),
        entrada(.fechasEspeciales, \Almacen.fechasEspeciales),
        entrada(.deseos, \Almacen.deseos),
        entrada(.accesos, \Almacen.accesos),
        entrada(.novedades, \Almacen.novedades),
        entrada(.billetes, \Almacen.billetes, escapada: \Billete.escapadaId, datosAparte: .billetesDatos),
        entrada(.opciones, \Almacen.opciones, escapada: \Opcion.escapadaId),
        entrada(.huchas, \Almacen.huchas),
        entrada(.aportaciones, \Almacen.aportaciones),
        entrada(.entradas, \Almacen.entradas, escapada: \Entrada.escapadaId),
        entrada(.regalos, \Almacen.regalos, escapada: \Regalo.escapadaId),
        entrada(.coches, \Almacen.coches, escapada: \CocheAlquiler.escapadaId),
        entrada(.planes, \Almacen.planes),
        entrada(.visados, \Almacen.visados, escapada: \Visado.escapadaId),
        entrada(.anticipos, \Almacen.anticipos, escapada: \Anticipo.escapadaId)
    ] }

    /// Colecciones que no tienen lista propia: son las imágenes, con el ID de su reto o billete.
    static let coleccionesDeImagenes: Set<Coleccion> = [.fotos, .billetesDatos]

    private func escuchar<T: Decodable>(
        _ coleccion: Coleccion,
        en base: DocumentReference,
        destino: ReferenceWritableKeyPath<Almacen, [T]>
    ) {
        // includeMetadataChanges: también avisa cuando un cambio hecho sin conexión llega a la nube.
        let registro = base.collection(coleccion.rawValue).addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self = self else { return }
                if let error = error {
                    self.estado = .error("Error de sincronización: \(error.localizedDescription)")
                    return
                }
                guard let snapshot = snapshot else { return }
                self.pendientesPorColeccion[coleccion.rawValue] = snapshot.metadata.hasPendingWrites
                let hayPendientes = self.pendientesPorColeccion.values.contains(true)
                if hayPendientes != self.cambiosPendientes { self.cambiarPendientes(hayPendientes) }
                // isFromCache: estos datos salen de la copia del iPhone (la nube aún no ha contestado).
                self.desdeCachePorColeccion[coleccion.rawValue] = snapshot.metadata.isFromCache
                self.actualizarNubeConfirmada()

                // Solo ha cambiado el estado de subida (ningún dato nuevo): no hay nada
                // que volver a leer ni que redibujar.
                let cambios = snapshot.documentChanges
                if cambios.isEmpty, self.leidos[coleccion] != nil {
                    self.marcarEnVivo(coleccion)
                    return
                }

                // Solo se leen los documentos que han cambiado; los demás se reutilizan.
                let cambiados = Set(cambios.map { $0.document.documentID })
                let anteriores = self.leidos[coleccion] ?? [:]
                var leidosAhora: [String: Any] = [:]
                var elementos: [T] = []
                var ilegibles = 0
                elementos.reserveCapacity(snapshot.documents.count)
                for documento in snapshot.documents {
                    let docId = documento.documentID
                    if !cambiados.contains(docId), let anterior = anteriores[docId] as? T {
                        elementos.append(anterior)
                        leidosAhora[docId] = anterior
                        continue
                    }
                    do {
                        let valor = try documento.data(as: T.self)
                        elementos.append(valor)
                        leidosAhora[docId] = valor
                    } catch {
                        ilegibles += 1
                        print("No se pudo leer un documento de \(coleccion.rawValue): \(error)")
                    }
                }
                self.anotarIlegibles(ilegibles, en: coleccion)
                self.leidos[coleccion] = leidosAhora
                self.agrupados[coleccion] = nil          // se vuelve a agrupar la próxima vez que se pida
                self[keyPath: destino] = elementos
                self.marcarEnVivo(coleccion)
                if coleccion == .novedades { self.limpiarNovedadesAntiguas() }
            }
        }
        listeners.append(registro)
        coleccionesEscuchadas += 1
    }

    /// Conectado y al día. Solo se cambia si hace falta (cada cambio redibuja lo que lo usa).
    private func marcarEnVivo(_ coleccion: Coleccion) {
        if estado != .enVivo { estado = .enVivo }
        if coleccion == .escapadas && !escapadasCargadas { escapadasCargadas = true }
    }

    /// Escucha el documento del propio espacio (de momento solo el candado "cerrado").
    private func escucharEspacio(_ base: DocumentReference) {
        let registro = base.addSnapshotListener { [weak self] snapshot, _ in
            let cerrado = (snapshot?.data()?["cerrado"] as? Bool) ?? false
            let clave = (snapshot?.data()?["claveVuelos"] as? String) ?? ""
            let mapas = (snapshot?.data()?["claveMapas"] as? String) ?? ""
            let automatico = (snapshot?.data()?["cierreAutomatico"] as? Bool) ?? false
            let tipo = TipoEspacio(rawValue: (snapshot?.data()?["tipo"] as? String) ?? "") ?? .pareja
            let titulo = (snapshot?.data()?["titulo"] as? String) ?? ""
            let emoji = (snapshot?.data()?["emoji"] as? String) ?? ""
            let gestores = (snapshot?.data()?["gestores"] as? [String]) ?? []
            let dieta = (snapshot?.data()?["dietaDiaria"] as? NSNumber)?.doubleValue ?? 0
            let hotel = (snapshot?.data()?["hotelNoche"] as? NSNumber)?.doubleValue ?? 0
            let admin = (snapshot?.data()?["admin"] as? String) ?? ""
            let borrado = (snapshot?.data()?["borrado"] as? Bool) ?? false
            let deLaNube = snapshot != nil && snapshot?.metadata.isFromCache == false
            Task { @MainActor in
                guard let self = self else { return }
                if deLaNube { self.espacioConfirmado = true }
                if self.admin != admin { self.admin = admin }
                // El admin lo ha borrado (si no es este iPhone el que lo está borrando).
                if borrado && !self.borrandoEspacio && !self.espacioBorrado { self.espacioBorrado = true }
                if self.gestores != gestores { self.gestores = gestores }
                if self.dietaDiaria != dieta { self.dietaDiaria = dieta }
                if self.hotelNoche != hotel { self.hotelNoche = hotel }
                if self.tipoEspacio != tipo { self.tipoEspacio = tipo }
                if self.tituloEspacio != titulo { self.tituloEspacio = titulo }
                if self.emojiEspacio != emoji { self.emojiEspacio = emoji }
                if self.cierreAutomaticoHecho != automatico { self.cierreAutomaticoHecho = automatico }
                if self.espacioCerrado != cerrado { self.espacioCerrado = cerrado }
                if self.claveVuelos != clave { self.claveVuelos = clave }
                if self.claveMapas != mapas { self.claveMapas = mapas }
            }
        }
        listeners.append(registro)
    }

    private func escucharMiembros(en base: DocumentReference) {
        let registro = base.collection("miembros").addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self = self else { return }
                if error != nil { return }
                guard let documentos = snapshot?.documents else { return }
                var lista: [Miembro] = []
                for documento in documentos {
                    let nombre = (documento.data()["nombre"] as? String) ?? "Sin nombre"
                    lista.append(Miembro(id: documento.documentID, nombre: nombre))
                }
                let ordenada = lista.sorted { $0.nombre.lowercased() < $1.nombre.lowercased() }
                if ordenada != self.miembros { self.miembros = ordenada }
            }
        }
        listeners.append(registro)
    }

    /// Consulta (sin conectarse) quién está ya en un espacio. Se usa al unirse con un código.
    /// Primero registra este iPhone en el espacio: sin eso, las reglas no dejan leer nada.
    func consultarMiembros(codigo: String, miId: String, nombre: String) async throws -> [Miembro] {
        try await asegurarAcceso(codigo: codigo, miId: miId, nombre: nombre)
        let instantanea = try await Firestore.firestore()
            .collection("parejas").document(codigo)
            .collection("miembros").getDocuments()
        var lista: [Miembro] = []
        for documento in instantanea.documents {
            let nombre = (documento.data()["nombre"] as? String) ?? "Sin nombre"
            lista.append(Miembro(id: documento.documentID, nombre: nombre))
        }
        return lista.sorted { $0.nombre.lowercased() < $1.nombre.lowercased() }
    }

    func registrarMiembro(id: String, nombre: String) {
        guard !codigo.isEmpty else { return }
        Firestore.firestore()
            .collection("parejas").document(codigo)
            .collection("miembros").document(id)
            .setData(["id": id, "nombre": nombre], merge: true) { [weak self] error in
                if let error = error {
                    Task { @MainActor in
                        self?.estado = .error("No se pudo registrar tu nombre: \(error.localizedDescription)")
                    }
                }
            }
    }

    // MARK: Personas

    func nombre(de id: String, miId: String) -> String {
        // También para uno mismo: el nombre que sale en Miembros (en vez de "Tú").
        if id == miId { return miembros.first(where: { $0.id == id })?.nombre ?? "Tú" }
        return miembros.first(where: { $0.id == id })?.nombre ?? (esGrupo ? "Alguien" : "Tu pareja")
    }

    /// El nombre de la otra persona. En un grupo, los de los demás («Ana, Luis y Marta»).
    func nombreDePareja(miId: String) -> String {
        let otros = miembros.filter { $0.id != miId }.map(\.nombre)
        if esGrupo && otros.count > 1 { return Almacen.listaDeNombres(otros) }
        return otros.first ?? (esGrupo ? "Los demás" : "Tu pareja")
    }

    /// «Ana», «Ana y Luis», «Ana, Luis y Marta».
    nonisolated static func listaDeNombres(_ nombres: [String]) -> String {
        guard nombres.count > 1 else { return nombres.first ?? "" }
        return nombres.dropLast().joined(separator: ", ") + " y " + (nombres.last ?? "")
    }

    func hayPareja(miId: String) -> Bool {
        miembros.contains(where: { $0.id != miId })
    }

    // MARK: Consultas por escapada

    func escapada(_ id: String) -> Escapada? {
        escapadas.first(where: { $0.id == id })
    }

    /// La lista de una colección agrupada por escapada (u otra clave) y ya ordenada.
    /// Se calcula la primera vez que se pide tras cada cambio de la nube y luego se reutiliza.
    /// `lista` se lee siempre (también si ya estaba agrupada): así cada pantalla se sigue
    /// redibujando cuando cambia esa colección.
    func agrupado<T>(_ coleccion: Coleccion, _ lista: [T], por clave: (T) -> String,
                     orden: (T, T) -> Bool) -> [String: [T]] {
        if let hecho = agrupados[coleccion] as? [String: [T]] { return hecho }
        let hecho = Almacen.agrupar(lista, por: clave, orden: orden)
        agrupados[coleccion] = hecho
        return hecho
    }

    /// Lo mismo que `filter` + `sorted` para cada clave, pero de una vez para todas.
    nonisolated static func agrupar<T>(_ lista: [T], por clave: (T) -> String,
                                       orden: (T, T) -> Bool) -> [String: [T]] {
        Dictionary(grouping: lista, by: clave).mapValues { $0.sorted(by: orden) }
    }

    func vuelosDe(_ id: String) -> [Vuelo] {
        agrupado(.vuelos, vuelos, por: { $0.escapadaId }, orden: { $0.fechaHoraSalida < $1.fechaHoraSalida })[id] ?? []
    }

    func trenesDe(_ id: String) -> [TrenViaje] {
        agrupado(.trenes, trenes, por: { $0.escapadaId }, orden: { $0.fechaHoraSalida < $1.fechaHoraSalida })[id] ?? []
    }

    func alojamientosDe(_ id: String) -> [Alojamiento] {
        agrupado(.alojamientos, alojamientos, por: { $0.escapadaId }, orden: { $0.entrada < $1.entrada })[id] ?? []
    }

    /// Entradas y tours: primero las que tienen día (por fecha y hora); al final, las de fecha abierta.
    func entradasDe(_ id: String) -> [Entrada] {
        agrupado(.entradas, entradas, por: { $0.escapadaId }, orden: { (a: Entrada, b: Entrada) -> Bool in
            if a.conFecha != b.conFecha { return a.conFecha }
            return a.conFecha ? a.fecha < b.fecha : a.creadoEn < b.creadoEn
        })[id] ?? []
    }

    func gastosDe(_ id: String) -> [Gasto] {
        agrupado(.gastos, gastos, por: { $0.escapadaId }, orden: { $0.fecha > $1.fecha })[id] ?? []
    }

    func checklistDe(_ id: String) -> [ItemChecklist] {
        agrupado(.checklist, checklist, por: { $0.escapadaId }, orden: { $0.creadoEn < $1.creadoEn })[id] ?? []
    }

    func actividadesDe(_ id: String) -> [Actividad] {
        agrupado(.actividades, actividades, por: { $0.escapadaId }, orden: { $0.creadaEn < $1.creadaEn })[id] ?? []
    }

    func ideasDe(_ id: String) -> [Idea] {
        agrupado(.ideas, ideas, por: { $0.escapadaId }, orden: { $0.creadaEn < $1.creadaEn })[id] ?? []
    }

    func retosDe(_ id: String) -> [Reto] {
        agrupado(.retos, retos, por: { $0.escapadaId }, orden: { $0.creadoEn < $1.creadoEn })[id] ?? []
    }

    func reto(_ id: String) -> Reto? {
        retos.first(where: { $0.id == id })
    }

    func pagosDe(_ id: String) -> [PagoPareja] {
        agrupado(.pagos, pagos, por: { $0.escapadaId }, orden: { $0.fecha > $1.fecha })[id] ?? []
    }

    func opcionesDe(_ id: String) -> [Opcion] {
        agrupado(.opciones, opciones, por: { $0.escapadaId }, orden: { $0.creadoEn < $1.creadoEn })[id] ?? []
    }

    func aportacionesDe(hucha id: String) -> [Aportacion] {
        agrupado(.aportaciones, aportaciones, por: { $0.huchaId }, orden: { $0.fecha > $1.fecha })[id] ?? []
    }

    func ahorrado(en hucha: Hucha) -> Double {
        aportaciones.filter { $0.huchaId == hucha.id }.reduce(0) { $0 + $1.importe }
    }

    /// Borra la hucha y todas sus aportaciones.
    func borrarHucha(_ hucha: Hucha) {
        guard !codigo.isEmpty else { return }
        let lote = Firestore.firestore().batch()
        for a in aportaciones where a.huchaId == hucha.id { lote.deleteDocument(referencia(.aportaciones, a.id)) }
        lote.deleteDocument(referencia(.huchas, hucha.id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "borrar la hucha") }
            }
        }
    }

    /// Marca una opción como la elegida de su tipo (y quita la marca a las demás de ese tipo).
    func elegirOpcion(_ opcion: Opcion, elegida: Bool) {
        guard !codigo.isEmpty else { return }
        let lote = Firestore.firestore().batch()
        if elegida {
            for o in opciones where o.escapadaId == opcion.escapadaId && o.tipo == opcion.tipo && o.id != opcion.id && o.elegida {
                lote.updateData(["elegida": false], forDocument: referencia(.opciones, o.id))
            }
            anotarNovedad(icono: "✅", texto: "eligió la opción \(opcion.titulo)", escapadaId: opcion.escapadaId)
        }
        lote.updateData(["elegida": elegida], forDocument: referencia(.opciones, opcion.id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "elegir la opción") }
            }
        }
    }

    /// Fechas especiales ordenadas por la próxima vez que tocan.
    var fechasEspecialesOrdenadas: [FechaEspecial] {
        fechasEspeciales.sorted { ($0.diasHasta() ?? Int.max) < ($1.diasHasta() ?? Int.max) }
    }

    func totalGastado(_ id: String) -> Double {
        gastosDe(id).reduce(0) { $0 + $1.importe }
    }

    /// Primera salida (vuelo o tren) del día de inicio, para la cuenta atrás.
    func primeraSalida(de escapada: Escapada) -> Date? {
        let inicio = escapada.fechaInicio.inicioDelDia
        let fin = inicio.sumando(dias: 1)
        let fechas = vuelosDe(escapada.id).map { $0.fechaHoraSalida } + trenesDe(escapada.id).map { $0.fechaHoraSalida }
        return fechas.filter { $0 >= inicio && $0 < fin }.min()
    }

    // MARK: Escritura

    private func referencia(_ coleccion: Coleccion, _ id: String) -> DocumentReference {
        Firestore.firestore()
            .collection("parejas").document(codigo)
            .collection(coleccion.rawValue).document(id)
    }

    private func registrarFallo(_ error: Error, _ accion: String) {
        estado = .error("No se pudo \(accion): \(error.localizedDescription)")
    }

    /// Crea o reemplaza un documento completo (solo para elementos nuevos o formularios completos).
    /// Si es nuevo, se apunta en "Actividad reciente" (salvo `anotar: false`).
    func guardar<T: Encodable & Identifiable>(_ valor: T, en coleccion: Coleccion, anotar: Bool = true) where T.ID == String {
        guard !codigo.isEmpty else { return }
        if anotar && !existe(valor.id, en: coleccion), let n = Almacen.describir(valor) {
            anotarNovedad(icono: n.icono, texto: n.texto, escapadaId: n.escapadaId)
        }
        do {
            try referencia(coleccion, valor.id).setData(from: valor, merge: false) { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "guardar") }
                }
            }
        } catch {
            registrarFallo(error, "guardar")
        }
    }

    /// Cambia solo algunos campos de un documento (no pisa el resto).
    func actualizar(_ id: String, en coleccion: Coleccion, campos: [String: Any]) {
        guard !codigo.isEmpty else { return }
        referencia(coleccion, id).updateData(campos) { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "actualizar") }
            }
        }
    }

    /// Crea el documento si no existe o cambia solo esos campos si ya existe.
    func guardarCampos(_ id: String, en coleccion: Coleccion, campos: [String: Any]) {
        guard !codigo.isEmpty else { return }
        referencia(coleccion, id).setData(campos, merge: true) { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "guardar") }
            }
        }
    }

    /// Guarda el voto de una persona (1 = 👍, -1 = 👎, nil = quitar el voto) sin tocar el del otro.
    func votar(_ id: String, en coleccion: Coleccion, miId: String, valor: Int?) {
        guard !codigo.isEmpty else { return }
        let campo = FieldPath(["votos", miId])
        let nuevo: Any = valor.map { $0 as Any } ?? FieldValue.delete()
        referencia(coleccion, id).updateData([campo: nuevo]) { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "votar") }
            }
        }
    }

    func borrar(id: String, de coleccion: Coleccion) {
        guard !codigo.isEmpty else { return }
        referencia(coleccion, id).delete { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "borrar") }
            }
        }
    }

    // MARK: Deshacer al borrar
    // Se borra al momento (en los dos iPhones), pero este iPhone se queda unos segundos con
    // una copia: «Deshacer» lo vuelve a crear tal cual, con el mismo ID.

    /// Lo último que se ha borrado con «Deshacer» (el aviso de abajo de la pantalla).
    struct Borrado: Identifiable {
        let id = UUID()
        let texto: String                                   // «Plan borrado»
        let recrear: [@MainActor (Almacen) -> Void]
    }

    private(set) var ultimoBorrado: Borrado? = nil

    /// Segundos que se puede deshacer.
    nonisolated static let segundosDeshacer: Double = 6

    /// Borra uno o varios documentos y deja deshacerlo unos segundos. `texto` es lo que
    /// sale en el aviso («Gasto borrado»). Lo que ya no está en la app se borra sin más.
    func borrarConDeshacer(_ ids: [String], de coleccion: Coleccion, texto: String) {
        guard !codigo.isEmpty, !ids.isEmpty else { return }
        let entradaTabla = Almacen.tabla.first { $0.coleccion == coleccion }
        let copias = ids.compactMap { entradaTabla?.copia(self, $0) }
        for id in ids { borrar(id: id, de: coleccion) }
        ultimoBorrado = copias.isEmpty ? nil : Borrado(texto: texto, recrear: copias)
    }

    func borrarConDeshacer(id: String, de coleccion: Coleccion, texto: String) {
        borrarConDeshacer([id], de: coleccion, texto: texto)
    }

    /// Vuelve a crear lo último que se borró.
    func deshacerBorrado() {
        guard let b = ultimoBorrado else { return }
        ultimoBorrado = nil
        for recrear in b.recrear { recrear(self) }
    }

    /// Ya no se puede deshacer (se acabó el tiempo o se cerró el aviso).
    func olvidarBorrado(_ id: UUID) {
        if ultimoBorrado?.id == id { ultimoBorrado = nil }
    }

    /// Borra la escapada y todo lo que cuelga de ella. Va en tandas de 400 como mucho
    /// (Firestore no admite más de 500 cambios en una sola operación) y la escapada va en
    /// la última: si algo fallara a medias, la escapada sigue ahí y se puede volver a borrar.
    func borrarEscapada(_ escapada: Escapada) {
        guard !codigo.isEmpty else { return }
        let id = escapada.id
        var refs: [DocumentReference] = []
        // Lo que cuelga de la escapada, según la tabla de colecciones (con su imagen aparte, si la tiene).
        for t in Almacen.tabla {
            guard let deEscapada = t.idsDeEscapada else { continue }
            for docId in deEscapada(self, id) {
                refs.append(referencia(t.coleccion, docId))
                if let aparte = t.datosAparte { refs.append(referencia(aparte, docId)) }
            }
        }
        refs.append(referencia(.escapadas, id))

        // Todas las tandas se mandan ya (sin conexión también se ven borradas al momento).
        for tanda in Almacen.tandas(refs, de: 400) {
            let lote = Firestore.firestore().batch()
            for ref in tanda { lote.deleteDocument(ref) }
            lote.commit { [weak self] error in
                if let error = error {
                    Task { @MainActor in self?.registrarFallo(error, "borrar la escapada") }
                }
            }
        }
    }

    /// Parte una lista en trozos de `tamano` como mucho, sin cambiar el orden.
    nonisolated static func tandas<T>(_ lista: [T], de tamano: Int) -> [[T]] {
        guard tamano > 0, !lista.isEmpty else { return lista.isEmpty ? [] : [lista] }
        return stride(from: 0, to: lista.count, by: tamano).map { inicio in
            Array(lista[inicio..<min(inicio + tamano, lista.count)])
        }
    }

    // MARK: Fotos de los retos
    // La foto (JPEG comprimido, < 1 MB) va en "fotos/{idDelReto}" para que la lista de retos
    // se sincronice rápido y cada foto se descargue solo cuando alguien la mira.

    /// Sube la foto y marca el reto como completado, todo en una sola operación.
    func guardarFoto(_ datos: Data, para reto: Reto, miId: String) {
        guard !codigo.isEmpty else { return }
        let ahora = Date()
        var actualizado = reto
        actualizado.fotoEn = ahora
        ponerFoto(datos, clave: actualizado.claveFoto)

        let lote = Firestore.firestore().batch()
        lote.setData([
            "id": reto.id,
            "escapadaId": reto.escapadaId,
            "datos": datos
        ], forDocument: referencia(.fotos, reto.id))
        lote.updateData([
            "completado": true,
            "completadoPorId": miId,
            "fotoEn": ahora
        ], forDocument: referencia(.retos, reto.id))
        if !reto.completado {
            anotarNovedad(icono: "📸", texto: "completó el reto «\(reto.texto)»", escapadaId: reto.escapadaId)
        }
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "subir la foto") }
            }
        }
    }

    /// Quita la foto y deja el reto pendiente otra vez.
    func quitarFoto(de reto: Reto) {
        guard !codigo.isEmpty else { return }
        ponerFoto(nil, clave: reto.claveFoto)
        let lote = Firestore.firestore().batch()
        lote.deleteDocument(referencia(.fotos, reto.id))
        lote.updateData([
            "completado": false,
            "completadoPorId": "",
            "fotoEn": FieldValue.delete()
        ], forDocument: referencia(.retos, reto.id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "quitar la foto") }
            }
        }
    }

    /// Borra el reto y su foto.
    func borrarReto(_ reto: Reto) {
        guard !codigo.isEmpty else { return }
        ponerFoto(nil, clave: reto.claveFoto)
        let lote = Firestore.firestore().batch()
        lote.deleteDocument(referencia(.retos, reto.id))
        lote.deleteDocument(referencia(.fotos, reto.id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "borrar el reto") }
            }
        }
    }

    // MARK: Billetes de las reservas (misma idea que las fotos de los retos)

    func billetesDe(reserva reservaId: String) -> [Billete] {
        billetes.filter { $0.reservaId == reservaId }.sorted { $0.creadoEn < $1.creadoEn }
    }

    func guardarBillete(_ datos: Data, reservaId: String, escapadaId: String, titulo: String, miId: String) {
        guard !codigo.isEmpty else { return }
        var billete = Billete()
        billete.escapadaId = escapadaId
        billete.reservaId = reservaId
        billete.titulo = titulo
        billete.creadoPorId = miId
        billete.creadoEn = Date()
        billetesDescargados[billete.id] = datos

        let lote = Firestore.firestore().batch()
        do {
            try lote.setData(from: billete, forDocument: referencia(.billetes, billete.id))
        } catch {
            registrarFallo(error, "guardar el billete")
            return
        }
        lote.setData([
            "id": billete.id,
            "escapadaId": escapadaId,
            "datos": datos
        ], forDocument: referencia(.billetesDatos, billete.id))
        anotarNovedad(icono: "🎫", texto: "añadió un billete: \(titulo)", escapadaId: escapadaId)
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "subir el billete") }
            }
        }
    }

    func borrarBillete(_ billete: Billete) {
        guard !codigo.isEmpty else { return }
        billetesDescargados[billete.id] = nil
        let lote = Firestore.firestore().batch()
        lote.deleteDocument(referencia(.billetes, billete.id))
        lote.deleteDocument(referencia(.billetesDatos, billete.id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "borrar el billete") }
            }
        }
    }

    /// Borra un vuelo, tren o alojamiento junto con sus billetes.
    func borrarReserva(id: String, de coleccion: Coleccion) {
        guard !codigo.isEmpty else { return }
        let lote = Firestore.firestore().batch()
        for b in billetes where b.reservaId == id {
            billetesDescargados[b.id] = nil
            lote.deleteDocument(referencia(.billetes, b.id))
            lote.deleteDocument(referencia(.billetesDatos, b.id))
        }
        // El precio de la reserva (su gasto enlazado) se va con ella.
        for g in gastos where g.reservaId == id {
            lote.deleteDocument(referencia(.gastos, g.id))
        }
        lote.deleteDocument(referencia(coleccion, id))
        lote.commit { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "borrar la reserva") }
            }
        }
    }

    /// Descarga la imagen de un billete si aún no está en memoria
    /// (Firestore la deja guardada en el iPhone para verla sin conexión).
    func cargarBillete(_ billete: Billete) {
        guard !codigo.isEmpty else { return }
        let clave = billete.id
        guard billetesDescargados[clave] == nil, !billetesEnDescarga.contains(clave) else { return }
        billetesEnDescarga.insert(clave)
        referencia(.billetesDatos, billete.id).getDocument { [weak self] snapshot, _ in
            let datos = snapshot?.data()?["datos"] as? Data
            Task { @MainActor in
                guard let self = self else { return }
                self.billetesEnDescarga.remove(clave)
                if let datos = datos {
                    self.billetesDescargados[clave] = datos
                }
            }
        }
    }

    /// Descarga los datos de un documento de imagen (para la copia de seguridad).
    func descargarDatos(_ coleccion: Coleccion, id: String) async -> Data? {
        guard !codigo.isEmpty else { return nil }
        let snapshot = try? await referencia(coleccion, id).getDocument()
        return snapshot?.data()?["datos"] as? Data
    }

    /// Sube una imagen tal cual (para restaurar una copia de seguridad).
    func subirDatos(_ datos: Data, a coleccion: Coleccion, id: String, escapadaId: String) {
        guard !codigo.isEmpty else { return }
        referencia(coleccion, id).setData(["id": id, "escapadaId": escapadaId, "datos": datos]) { [weak self] error in
            if let error = error {
                Task { @MainActor in self?.registrarFallo(error, "restaurar una imagen") }
            }
        }
    }

    // MARK: Actividad reciente

    /// ¿Existe ya un documento con ese ID? (para saber si un guardado es nuevo)
    func existe(_ id: String, en coleccion: Coleccion) -> Bool {
        // Las imágenes (fotos, billetesDatos) no están en la tabla: no se guardan en memoria.
        Almacen.tabla.first { $0.coleccion == coleccion }?.contiene(self, id) ?? false
    }

    /// Texto de la novedad para cada tipo de elemento nuevo.
    static func describir(_ valor: Any) -> (icono: String, texto: String, escapadaId: String)? {
        switch valor {
        case let e as Escapada:
            return ("🗺️", "creó la escapada «\(e.titulo)»", e.id)
        case let v as Vuelo:
            return ("✈️", "añadió un vuelo \(v.origen) → \(v.destino)", v.escapadaId)
        case let t as TrenViaje:
            return ("🚂", "añadió un tren \(t.estacionOrigen) → \(t.estacionDestino)", t.escapadaId)
        case let a as Alojamiento:
            return ("🛏️", "añadió el alojamiento \(a.nombre.isEmpty ? "reservado" : a.nombre)", a.escapadaId)
        case let en as Entrada:
            return ("🎟️", "añadió una entrada: \(en.nombreVisible)", en.escapadaId)
        case let c as CocheAlquiler:
            return ("🚗", "añadió un coche de alquiler\(c.empresa.isEmpty ? "" : ": \(c.empresa)")", c.escapadaId)
        case let g as Gasto:
            return ("💶", "añadió un gasto: \(g.concepto) (\(g.importe.formatoDivisa()))", g.escapadaId)
        case let c as ItemChecklist:
            return ("🧳", "añadió a la lista: \(c.texto)", c.escapadaId)
        case let a as Actividad:
            return ("📍", "añadió un plan: \(a.nombreSitio)", a.escapadaId)
        case let i as Idea:
            return ("💡", "propuso una idea: \(i.texto)", i.escapadaId)
        case let r as Regalo:
            return ("🎁", "apuntó \(r.esEncargo ? "un encargo" : "un regalo") para \(r.paraQuien)", r.escapadaId)
        case let r as Reto:
            return ("📸", "añadió un reto: \(r.texto)", r.escapadaId)
        case let p as PagoPareja:
            return ("🤝", "registró un pago de \(p.importe.formatoDivisa())", p.escapadaId)
        case let f as FechaEspecial:
            return ("💝", "añadió la fecha especial \(f.emoji) \(f.titulo)", "")
        case let d as Deseo:
            return ("⭐️", "añadió a la wishlist: \(d.titulo)", "")
        case let p as PlanSuelto:
            return (p.emoji, "apuntó un plan: \(p.titulo) (\(p.textoCuando))", "")
        case let o as Opcion:
            let precio = o.precio > 0 ? " (\(o.precio.formatoDivisa()))" : ""
            return ("⚖️", "propuso una opción: \(o.titulo)\(precio)", o.escapadaId)
        case let h as Hucha:
            return ("🐷", "creó la hucha \(h.emoji) \(h.titulo)", "")
        case let a as Aportacion:
            if a.importe >= 0 {
                return ("🐷", "metió \(a.importe.formatoDivisa()) en la hucha", "")
            }
            return ("🐷", "sacó \((-a.importe).formatoDivisa()) de la hucha", "")
        default:
            return nil
        }
    }

    func anotarNovedad(icono: String, texto: String, escapadaId: String) {
        guard !codigo.isEmpty, !miId.isEmpty else { return }
        var n = Novedad()
        n.autorId = miId
        n.icono = icono
        n.texto = texto
        n.escapadaId = escapadaId
        n.fecha = Date()
        try? referencia(.novedades, n.id).setData(from: n)
    }

    /// Las novedades de hace más de 7 días se borran solas (una vez por sesión).
    private func limpiarNovedadesAntiguas() {
        guard !novedadesLimpiadas, !codigo.isEmpty else { return }
        novedadesLimpiadas = true
        let limite = Date().sumando(dias: -Almacen.diasNovedades)
        let viejas = novedades.filter { $0.fecha < limite }.prefix(400)
        guard !viejas.isEmpty else { return }
        let lote = Firestore.firestore().batch()
        for n in viejas { lote.deleteDocument(referencia(.novedades, n.id)) }
        lote.commit()
    }

    /// Guarda (o quita, con nil) una foto de reto en memoria. Si se pasa del tope, suelta
    /// las que hace más que no se ven (nunca la que se acaba de poner).
    private func ponerFoto(_ datos: Data?, clave: String) {
        ordenFotos.removeAll { $0 == clave }
        guard let datos else {
            fotosDescargadas[clave] = nil
            return
        }
        ordenFotos.append(clave)
        var nuevas = fotosDescargadas
        nuevas[clave] = datos
        let sobran = Almacen.fotosQueSobran(orden: ordenFotos, tamanos: nuevas.mapValues { $0.count },
                                            tope: Almacen.topeFotosEnMemoria)
        for c in sobran { nuevas[c] = nil }
        ordenFotos.removeAll { sobran.contains($0) }
        fotosDescargadas = nuevas                 // un solo cambio (un solo redibujado)
    }

    /// Las claves que hay que soltar (de la más antigua en adelante) para no pasar de `tope`.
    /// La última de `orden` (la recién puesta) no se suelta nunca.
    nonisolated static func fotosQueSobran(orden: [String], tamanos: [String: Int], tope: Int) -> [String] {
        var total = orden.reduce(0) { $0 + (tamanos[$1] ?? 0) }
        var fuera: [String] = []
        for clave in orden.dropLast() {
            guard total > tope else { break }
            total -= tamanos[clave] ?? 0
            fuera.append(clave)
        }
        return fuera
    }

    /// Descarga la foto de un reto si aún no está en memoria.
    func cargarFoto(de reto: Reto) {
        guard !codigo.isEmpty, reto.completado else { return }
        let clave = reto.claveFoto
        // Ya está: se apunta como recién vista (así no se suelta mientras está en pantalla).
        if fotosDescargadas[clave] != nil, ordenFotos.last != clave {
            ordenFotos.removeAll { $0 == clave }
            ordenFotos.append(clave)
        }
        guard fotosDescargadas[clave] == nil, !fotosEnDescarga.contains(clave), !fotosSinDatos.contains(clave) else { return }
        fotosEnDescarga.insert(clave)
        referencia(.fotos, reto.id).getDocument { [weak self] snapshot, error in
            let datos = snapshot?.data()?["datos"] as? Data
            // Solo cuenta como «no está» si la nube contestó (sin conexión puede volver vacío).
            let noEsta = error == nil && snapshot?.exists == false
            Task { @MainActor in
                guard let self = self else { return }
                self.fotosEnDescarga.remove(clave)
                if let datos = datos {
                    self.ponerFoto(datos, clave: clave)
                } else if noEsta {
                    self.fotosSinDatos.insert(clave)
                }
            }
        }
    }
}

// ============================================================================
// LIBERAR ESPACIO: borrar de la nube las fotos y billetes de viajes viejos
// (solo después de guardarlos en una copia en Archivos) y recuperarlos luego.
// ============================================================================

extension Almacen {
    /// Viajes que terminaron hace más de un año.
    func escapadasDeHaceMasDeUnAno(_ ahora: Date = Date()) -> [Escapada] {
        let limite = ahora.sumando(dias: -365)
        return escapadas.filter { $0.fechaFin < limite }.sorted { $0.fechaFin < $1.fechaFin }
    }

    /// Fotos de retos (hechos) y billetes de esos viajes: lo que se puede liberar.
    func imagenesLiberables(_ ahora: Date = Date()) -> (retos: [Reto], billetes: [Billete]) {
        let ids = Set(escapadasDeHaceMasDeUnAno(ahora).map { $0.id })
        let r = retos.filter { $0.completado && ids.contains($0.escapadaId) && !fotosSinDatos.contains($0.claveFoto) }
        let b = billetes.filter { ids.contains($0.escapadaId) }
        return (r, b)
    }

    /// Borra de la nube SOLO las imágenes que están dentro de `copia` (la que ya se guardó en Archivos).
    /// Los retos siguen como hechos (sin foto en la nube); los billetes se borran enteros.
    /// Devuelve cuántas imágenes se han borrado.
    func liberarEspacio(retos aBorrar: [Reto], billetes billetesABorrar: [Billete], copia: CopiaSeguridad) async -> Int {
        guard !codigo.isEmpty else { return 0 }
        var documentos: [DocumentReference] = []
        var retosBorrados: [Reto] = []
        var billetesBorrados: [Billete] = []
        for r in aBorrar where copia.fotos[r.id] != nil {
            documentos.append(referencia(.fotos, r.id))
            retosBorrados.append(r)
        }
        for b in billetesABorrar where copia.imagenesBilletes[b.id] != nil {
            documentos.append(referencia(.billetes, b.id))
            documentos.append(referencia(.billetesDatos, b.id))
            billetesBorrados.append(b)
        }
        // Firestore admite 500 operaciones por lote: se va de 400 en 400.
        var inicio = 0
        while inicio < documentos.count {
            let lote = Firestore.firestore().batch()
            for documento in documentos[inicio..<min(inicio + 400, documentos.count)] {
                lote.deleteDocument(documento)
            }
            do {
                try await lote.commit()
            } catch {
                registrarFallo(error, "liberar espacio")
                return 0
            }
            inicio += 400
        }
        for r in retosBorrados {
            ponerFoto(nil, clave: r.claveFoto)
            fotosSinDatos.insert(r.claveFoto)
        }
        for b in billetesBorrados { billetesDescargados[b.id] = nil }
        return retosBorrados.count + billetesBorrados.count
    }

    /// Al restaurar una copia: vuelve a subir las fotos de retos que siguen en la app como hechos
    /// (con la misma foto que en la copia) pero ya no están en la nube. Devuelve cuántas.
    func recuperarFotosQueFaltan(_ c: CopiaSeguridad) async -> Int {
        guard !codigo.isEmpty else { return 0 }
        var n = 0
        for copiado in c.retos {
            guard let datos = c.fotos[copiado.id],
                  let actual = retos.first(where: { $0.id == copiado.id }),
                  actual.completado,
                  actual.claveFoto == copiado.claveFoto,      // la misma foto (no una cambiada después)
                  fotosDescargadas[actual.claveFoto] == nil else { continue }
            guard let snapshot = try? await referencia(.fotos, actual.id).getDocument(source: .server),
                  !snapshot.exists else { continue }
            subirDatos(datos, a: .fotos, id: actual.id, escapadaId: actual.escapadaId)
            fotosSinDatos.remove(actual.claveFoto)
            ponerFoto(datos, clave: actual.claveFoto)
            n += 1
        }
        return n
    }
}
