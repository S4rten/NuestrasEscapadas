import Foundation
import FirebaseFirestore

// ============================================================================
// ALMACÉN: GESTORES (EMPRESA) Y ADMIN DEL ESPACIO (pantallas en AdminEspacio.swift)
// Parte de Almacen (Almacen.swift), separada solo para que se lea mejor:
// el código es el mismo que estaba allí.
// ============================================================================

extension Almacen {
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
}
