import Foundation
import FirebaseFirestore

// ============================================================================
// ALMACÉN: PEDIR PERMISO PARA ENTRAR (pantallas en PedirEntrada.swift)
// Parte de Almacen (Almacen.swift), separada solo para que se lea mejor:
// el código es el mismo que estaba allí.
// ============================================================================

extension Almacen {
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

    func escucharSolicitudes(en base: DocumentReference) {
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
}
