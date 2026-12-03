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
    /// Hoy (al principio del día). Cambia al pasar la medianoche o al volver a la app otro
    /// día (RaizView): así Próximas, el Plan y los avisos se ponen al día solos.
    private(set) var dia: Date = Date().inicioDelDia

    /// Si ya es otro día, lo apunta (y todo lo que depende de `dia` se vuelve a calcular).
    func comprobarDia(_ ahora: Date = Date()) {
        let nuevo = ahora.inicioDelDia
        if nuevo != dia { dia = nuevo }
    }
    /// Imágenes de billetes ya descargadas, por ID. Solo se bajan cuando se ven.
    private(set) var billetesDescargados: [String: Data] = [:]
    /// true si el espacio no admite iPhones nuevos (se cambia en Ajustes).
    private(set) var espacioCerrado = false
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
    private(set) var fotosDescargadas: [String: Data] = [:]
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

        escuchar(.escapadas, en: base, destino: \Almacen.escapadas)
        escuchar(.vuelos, en: base, destino: \Almacen.vuelos)
        escuchar(.trenes, en: base, destino: \Almacen.trenes)
        escuchar(.alojamientos, en: base, destino: \Almacen.alojamientos)
        escuchar(.gastos, en: base, destino: \Almacen.gastos)
        escuchar(.checklist, en: base, destino: \Almacen.checklist)
        escuchar(.actividades, en: base, destino: \Almacen.actividades)
        escuchar(.ideas, en: base, destino: \Almacen.ideas)
        escuchar(.retos, en: base, destino: \Almacen.retos)
        escuchar(.pagos, en: base, destino: \Almacen.pagos)
        escuchar(.fechasEspeciales, en: base, destino: \Almacen.fechasEspeciales)
        escuchar(.deseos, en: base, destino: \Almacen.deseos)
        escuchar(.accesos, en: base, destino: \Almacen.accesos)
        escuchar(.novedades, en: base, destino: \Almacen.novedades)
        escuchar(.billetes, en: base, destino: \Almacen.billetes)
        escuchar(.opciones, en: base, destino: \Almacen.opciones)
        escuchar(.huchas, en: base, destino: \Almacen.huchas)
        escuchar(.aportaciones, en: base, destino: \Almacen.aportaciones)
        escuchar(.entradas, en: base, destino: \Almacen.entradas)
        escuchar(.regalos, en: base, destino: \Almacen.regalos)
        escuchar(.coches, en: base, destino: \Almacen.coches)
        escuchar(.planes, en: base, destino: \Almacen.planes)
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
        escapadas = []
        vuelos = []
        trenes = []
        alojamientos = []
        gastos = []
        checklist = []
        actividades = []
        ideas = []
        retos = []
        pagos = []
        fechasEspeciales = []
        deseos = []
        accesos = []
        novedades = []
        billetes = []
        opciones = []
        huchas = []
        aportaciones = []
        entradas = []
        regalos = []
        coches = []
        planes = []
        solicitudes = []
        accesoDenegado = false
        billetesDescargados = [:]
        billetesEnDescarga = []
        espacioCerrado = false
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
        fotosSinDatos = []
        fotosEnDescarga = []
        miembros = []
        escapadasCargadas = false
        estado = .desconectado
    }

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
                        print("No se pudo leer un documento de \(coleccion.rawValue): \(error)")
                    }
                }
                self.leidos[coleccion] = leidosAhora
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
            Task { @MainActor in
                guard let self = self else { return }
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
        return miembros.first(where: { $0.id == id })?.nombre ?? "Tu pareja"
    }

    func nombreDePareja(miId: String) -> String {
        miembros.first(where: { $0.id != miId })?.nombre ?? "Tu pareja"
    }

    func hayPareja(miId: String) -> Bool {
        miembros.contains(where: { $0.id != miId })
    }

    // MARK: Consultas por escapada

    func escapada(_ id: String) -> Escapada? {
        escapadas.first(where: { $0.id == id })
    }

    func vuelosDe(_ id: String) -> [Vuelo] {
        vuelos.filter { $0.escapadaId == id }.sorted { $0.fechaHoraSalida < $1.fechaHoraSalida }
    }

    func trenesDe(_ id: String) -> [TrenViaje] {
        trenes.filter { $0.escapadaId == id }.sorted { $0.fechaHoraSalida < $1.fechaHoraSalida }
    }

    func alojamientosDe(_ id: String) -> [Alojamiento] {
        alojamientos.filter { $0.escapadaId == id }.sorted { $0.entrada < $1.entrada }
    }

    /// Entradas y tours: primero las que tienen día (por fecha y hora); al final, las de fecha abierta.
    func entradasDe(_ id: String) -> [Entrada] {
        entradas.filter { $0.escapadaId == id }.sorted { a, b in
            if a.conFecha != b.conFecha { return a.conFecha }
            return a.conFecha ? a.fecha < b.fecha : a.creadoEn < b.creadoEn
        }
    }

    func gastosDe(_ id: String) -> [Gasto] {
        gastos.filter { $0.escapadaId == id }.sorted { $0.fecha > $1.fecha }
    }

    func checklistDe(_ id: String) -> [ItemChecklist] {
        checklist.filter { $0.escapadaId == id }.sorted { $0.creadoEn < $1.creadoEn }
    }

    func actividadesDe(_ id: String) -> [Actividad] {
        actividades.filter { $0.escapadaId == id }.sorted { $0.creadaEn < $1.creadaEn }
    }

    func ideasDe(_ id: String) -> [Idea] {
        ideas.filter { $0.escapadaId == id }.sorted { $0.creadaEn < $1.creadaEn }
    }

    func retosDe(_ id: String) -> [Reto] {
        retos.filter { $0.escapadaId == id }.sorted { $0.creadoEn < $1.creadoEn }
    }

    func reto(_ id: String) -> Reto? {
        retos.first(where: { $0.id == id })
    }

    func pagosDe(_ id: String) -> [PagoPareja] {
        pagos.filter { $0.escapadaId == id }.sorted { $0.fecha > $1.fecha }
    }

    func opcionesDe(_ id: String) -> [Opcion] {
        opciones.filter { $0.escapadaId == id }.sorted { $0.creadoEn < $1.creadoEn }
    }

    func aportacionesDe(hucha id: String) -> [Aportacion] {
        aportaciones.filter { $0.huchaId == id }.sorted { $0.fecha > $1.fecha }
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

    /// Borra la escapada y todo lo que cuelga de ella. Va en tandas de 400 como mucho
    /// (Firestore no admite más de 500 cambios en una sola operación) y la escapada va en
    /// la última: si algo fallara a medias, la escapada sigue ahí y se puede volver a borrar.
    func borrarEscapada(_ escapada: Escapada) {
        guard !codigo.isEmpty else { return }
        let id = escapada.id
        var refs: [DocumentReference] = []
        for v in vuelos where v.escapadaId == id { refs.append(referencia(.vuelos, v.id)) }
        for t in trenes where t.escapadaId == id { refs.append(referencia(.trenes, t.id)) }
        for a in alojamientos where a.escapadaId == id { refs.append(referencia(.alojamientos, a.id)) }
        for g in gastos where g.escapadaId == id { refs.append(referencia(.gastos, g.id)) }
        for c in checklist where c.escapadaId == id { refs.append(referencia(.checklist, c.id)) }
        for a in actividades where a.escapadaId == id { refs.append(referencia(.actividades, a.id)) }
        for i in ideas where i.escapadaId == id { refs.append(referencia(.ideas, i.id)) }
        for r in retos where r.escapadaId == id {
            refs.append(referencia(.retos, r.id))
            refs.append(referencia(.fotos, r.id))
        }
        for p in pagos where p.escapadaId == id { refs.append(referencia(.pagos, p.id)) }
        for b in billetes where b.escapadaId == id {
            refs.append(referencia(.billetes, b.id))
            refs.append(referencia(.billetesDatos, b.id))
        }
        for o in opciones where o.escapadaId == id { refs.append(referencia(.opciones, o.id)) }
        for en in entradas where en.escapadaId == id { refs.append(referencia(.entradas, en.id)) }
        for r in regalos where r.escapadaId == id { refs.append(referencia(.regalos, r.id)) }
        for c in coches where c.escapadaId == id { refs.append(referencia(.coches, c.id)) }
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
        fotosDescargadas[actualizado.claveFoto] = datos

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
        fotosDescargadas[reto.claveFoto] = nil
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
        fotosDescargadas[reto.claveFoto] = nil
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
        switch coleccion {
        case .escapadas: return escapadas.contains { $0.id == id }
        case .vuelos: return vuelos.contains { $0.id == id }
        case .trenes: return trenes.contains { $0.id == id }
        case .alojamientos: return alojamientos.contains { $0.id == id }
        case .gastos: return gastos.contains { $0.id == id }
        case .checklist: return checklist.contains { $0.id == id }
        case .actividades: return actividades.contains { $0.id == id }
        case .ideas: return ideas.contains { $0.id == id }
        case .retos: return retos.contains { $0.id == id }
        case .pagos: return pagos.contains { $0.id == id }
        case .fechasEspeciales: return fechasEspeciales.contains { $0.id == id }
        case .deseos: return deseos.contains { $0.id == id }
        case .accesos: return accesos.contains { $0.id == id }
        case .novedades: return novedades.contains { $0.id == id }
        case .billetes: return billetes.contains { $0.id == id }
        case .opciones: return opciones.contains { $0.id == id }
        case .huchas: return huchas.contains { $0.id == id }
        case .aportaciones: return aportaciones.contains { $0.id == id }
        case .entradas: return entradas.contains { $0.id == id }
        case .regalos: return regalos.contains { $0.id == id }
        case .coches: return coches.contains { $0.id == id }
        case .planes: return planes.contains { $0.id == id }
        case .fotos, .billetesDatos: return false
        }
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

    /// Descarga la foto de un reto si aún no está en memoria.
    func cargarFoto(de reto: Reto) {
        guard !codigo.isEmpty, reto.completado else { return }
        let clave = reto.claveFoto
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
                    self.fotosDescargadas[clave] = datos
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
            fotosDescargadas[r.claveFoto] = nil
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
            fotosDescargadas[actual.claveFoto] = datos
            n += 1
        }
        return n
    }
}
